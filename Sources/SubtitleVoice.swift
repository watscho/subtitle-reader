import AVFoundation
import AudioToolbox
import Combine

@MainActor
final class SubtitleVoice {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private let processes: [VoiceBackend: VoiceProcess]
    @Published private(set) var startup: VoiceStartup?
    private lazy var synthesis: DialogueAudioSynthesis = {
        let synthesis = DialogueAudioSynthesis(processes: processes)
        synthesis.onStartup = { [weak self] in self?.startup = $0 }
        synthesis.onIdle = { [weak self] in
            guard let self, self.memoryPressure != .normal else { return }
            self.releaseIdleWorkers()
        }
        return synthesis
    }()
    private let gain = AVAudioUnitEQ(numberOfBands: 3)
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0,
        componentFlagsMask: 0
    ))

    private var audioFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var phraseID: UUID?
    private(set) var activeBackend: VoiceBackend?
    private(set) var activeTuning = VoiceTuning()
    private var naturalPlaybackRate = 1.0
    private var background = false
    private var pressureObserver: VoicePressureObserver?
    private var memoryPressure: VoiceMemoryPressure = .normal
    private var scheduledSeconds = 0.0
    private var buffersInFlight = 0
    private var synthesisFinished = false
    private var completion: ((BilingualText?) -> Void)?

    var isSpeaking: Bool { phraseID != nil }
    var isSpeakingInBackground: Bool { isSpeaking && background }
    var isSynthesizing: Bool { synthesis.activeBackend != nil }
    var playbackSource: DialogueAudioSynthesis.PlaybackSource? { synthesis.playbackSource }
    var onCachedAudio: ((DialogueAudioRequest, URL) -> Void)? {
        get { synthesis.onCachedAudio }
        set { synthesis.onCachedAudio = newValue }
    }

    func isSpeaking(using backend: VoiceBackend) -> Bool { activeBackend == backend }

    func remainingNormalSeconds(estimate: Double) -> Double {
        let total = synthesisFinished ? scheduledSeconds : max(scheduledSeconds, synthesis.recordedDuration ?? estimate)
        guard player.isPlaying, let renderTime = player.lastRenderTime,
              let position = player.playerTime(forNodeTime: renderTime), position.sampleRate > 0 else {
            return total
        }
        let played = max(0, Double(position.sampleTime) / position.sampleRate)
        return max(0, total - played)
    }
    var availableSpeakers: [SubtitleSpeaker] {
        VoiceBackend.allCases.flatMap { processes[$0]?.availableSpeakers ?? [] }
    }

    func usesInstalledPack(_ backend: VoiceBackend) -> Bool {
        processes[backend]?.usesInstalledPack == true
    }

    func prewarm(_ backend: VoiceBackend, extendIdleLifetime: Bool = false) {
        guard memoryPressure == .normal else { return }
        processes[backend]?.prewarm(extendIdleLifetime: extendIdleLifetime)
    }

    func isWorkerReady(_ backend: VoiceBackend) -> Bool { processes[backend]?.isReady == true }
    func isWorkerWarming(_ backend: VoiceBackend) -> Bool { processes[backend]?.isWarming == true }

    func preventLiveGeneration() { synthesis.preventLiveGeneration() }

    func releaseIdleSpeechWorkers() {
        releaseIdleWorkers()
    }

    private func releaseIdleWorkers(includingAbandoned: Bool = false) {
        for (backend, process) in processes {
            // Soft-cancelled Silero can still be computing after the owner has gone.
            if includingAbandoned, synthesis.activeBackend != backend { process.unload() }
            else { process.unloadIfIdle() }
        }
    }

    func handleMemoryPressure(_ level: VoiceMemoryPressure) {
        memoryPressure = level
        for process in processes.values { process.releaseOnIdle = level != .normal }
        synthesis.setMemoryPressure(level)
        guard level != .normal else { return }
        for process in processes.values {
            if process.isGenerating { process.trimFreeMemory() }
            else { process.unloadIfIdle() }
        }
    }

    func confirmCriticalPressure() {
        guard memoryPressure == .critical else { return }
        synthesis.cancelLiveIfMemoryPressureIsCritical()
        releaseIdleWorkers(includingAbandoned: true)
    }

    init(processes: [VoiceBackend: VoiceProcess]? = nil) {
        self.processes = processes ?? Dictionary(uniqueKeysWithValues: VoiceBackend.allCases.map { ($0, VoiceProcess($0)) })
        // Gentle presence EQ used in the approved low male Fish samples.
        for (band, frequency, bandwidth, level) in [(0, Float(310), Float(1.53), Float(-0.9)),
                                                     (1, Float(2300), Float(1.61), Float(1.35))] {
            let filter = gain.bands[band]
            filter.filterType = .parametric
            filter.frequency = frequency
            filter.bandwidth = bandwidth
            filter.gain = level
            filter.bypass = true
        }
        let distance = gain.bands[2]
        distance.filterType = .lowPass
        distance.frequency = 3_200
        distance.bypass = true
        engine.attach(player)
        engine.attach(pitch)
        engine.attach(gain)
        engine.attach(limiter)
        pressureObserver = VoicePressureObserver(changed: { [weak self] in self?.handleMemoryPressure($0) },
            criticalAfterCleanup: { [weak self] in self?.confirmCriticalPressure() })
    }

    func setVolume(_ settings: VoiceSettings) {
        player.volume = settings.playbackVolume(background: background) == 0 ? 0 : 1
        gain.globalGain = settings.gainDecibels(background: background) + Float(activeTuning.gain)
    }

    func setBackground(_ enabled: Bool, settings: VoiceSettings) {
        background = enabled
        gain.bands[2].bypass = !enabled
        setVolume(settings)
    }

    func updatePlaybackSpeed(_ speed: Double) {
        guard isSpeaking else { return }
        pitch.rate = Float(speed * naturalPlaybackRate)
    }

    func speak(_ text: String, speaker: SubtitleSpeaker, settings: VoiceSettings, speed: Double,
               tuning: VoiceTuning = VoiceTuning(),
               previousDialogue: String? = nil, compactPauses: Bool = false, background: Bool = false,
               cacheDirectory: URL? = nil, catalogueText: String? = nil,
               onSkipped: (() -> Void)? = nil,
               onFirstBuffer: ((_ receivedAt: TimeInterval, _ scheduledAt: TimeInterval) -> Void)? = nil,
               completion: @escaping (BilingualText?) -> Void) {
        let request = DialogueAudioRequest(text: text, speaker: speaker,
                                           previousDialogue: previousDialogue, compactPauses: compactPauses,
                                           tuning: tuning.isValid ? tuning : VoiceTuning(), catalogueText: catalogueText)
        speak(request, settings: settings, speed: speed, tuning: tuning, background: background,
              cacheDirectory: cacheDirectory, onSkipped: onSkipped, onFirstBuffer: onFirstBuffer, completion: completion)
    }

    func speak(_ request: DialogueAudioRequest, settings: VoiceSettings, speed: Double, tuning: VoiceTuning,
               background: Bool = false, cacheDirectory: URL? = nil, onSkipped: (() -> Void)? = nil,
               onFirstBuffer: ((_ receivedAt: TimeInterval, _ scheduledAt: TimeInterval) -> Void)? = nil,
               completion: @escaping (BilingualText?) -> Void) {
        let playback = startPlayback(speaker: request.speaker, settings: settings, speed: speed, tuning: tuning,
                                     background: background, failure: DialogueAudioSynthesis.synthesisError(request.speaker.backend),
                                     onFirstBuffer: onFirstBuffer, completion: completion)
        let expected = phraseID
        synthesis.speak(request, in: cacheDirectory, capacity: playback.capacity, skipped: { [weak self] in
            guard let self, self.phraseID == expected else { return }
            self.stop()
            if let onSkipped { onSkipped() }
            else { completion(BilingualText("Skipped to free memory for the game.", "Реплика пропущена для освобождения памяти.")) }
        }, receive: playback.receive)
    }

    func playCachedAudio(at url: URL, speaker: SubtitleSpeaker, settings: VoiceSettings, speed: Double,
                         tuning: VoiceTuning, background: Bool = false,
                         onFirstBuffer: ((TimeInterval, TimeInterval) -> Void)? = nil,
                         completion: @escaping (BilingualText?) -> Void) {
        let error = BilingualText("The saved audio could not be played.", "Не удалось воспроизвести сохранённую озвучку.")
        let playback = startPlayback(speaker: speaker, settings: settings, speed: speed, tuning: tuning,
                                     background: background, failure: error, onFirstBuffer: onFirstBuffer, completion: completion)
        synthesis.playCachedAudio(at: url, capacity: playback.capacity, receive: playback.receive)
    }

    private func startPlayback(speaker: SubtitleSpeaker, settings: VoiceSettings, speed: Double, tuning: VoiceTuning,
                               background: Bool, failure: BilingualText,
                               onFirstBuffer: ((TimeInterval, TimeInterval) -> Void)?,
                               completion: @escaping (BilingualText?) -> Void)
        -> (capacity: () -> Bool, receive: DialogueAudioSynthesis.Receive) {
        if isSpeaking { stop() }
        activeTuning = tuning.isValid ? tuning : VoiceTuning()
        pitch.pitch = activeTuning.pitchCents
        setBackground(background, settings: settings)
        scheduledSeconds = 0
        buffersInFlight = 0
        synthesisFinished = false
        let id = UUID()
        phraseID = id
        activeBackend = speaker.backend
        for band in gain.bands.prefix(2) {
            band.bypass = speaker != .fishMaleRU && speaker != .fishMaleEN
        }
        naturalPlaybackRate = speaker.naturalPlaybackRate
        self.completion = completion
        updatePlaybackSpeed(speed)
        return ({ [weak self] in
            guard let self else { return false }
            return self.phraseID == id && self.buffersInFlight < 3
        }, { [weak self] event in
            guard let self, self.phraseID == id else { return }
            switch event {
            case .audio(let data, let sampleRate):
                let firstPCM = self.scheduledSeconds == 0 ? ProcessInfo.processInfo.systemUptime : nil
                guard let buffer = Self.decodePCM(data, sampleRate: sampleRate) else {
                    self.fail(failure)
                    return
                }
                self.play(buffer, id: id)
                if let firstPCM, self.phraseID == id {
                    onFirstBuffer?(firstPCM, ProcessInfo.processInfo.systemUptime)
                }
            case .finished:
                guard self.scheduledSeconds > 0 else {
                    self.fail(failure)
                    return
                }
                self.synthesisFinished = true
                self.finishIfPlayed()
            case .failed:
                self.fail(failure)
            }
        })
    }

    func naturalCacheKey(for request: DialogueAudioRequest) async throws -> String {
        try await synthesis.naturalCacheKey(for: request)
    }

    func existingCachedKeys(for requests: [DialogueAudioRequest], in directory: URL,
                            among candidateKeys: Set<String>? = nil) async throws -> [(DialogueAudioRequest, String)] {
        try await synthesis.existingCachedKeys(for: requests, in: directory, among: candidateKeys)
    }

    func renderCachedAudio(_ request: DialogueAudioRequest, to url: URL) async throws {
        try await synthesis.renderCachedAudio(request, to: url)
    }

    func prepareAudio(_ requests: [DialogueAudioRequest], in directory: URL,
                      progress: @escaping (Int, Int) -> Void, completion: @escaping (BilingualText?) -> Void) {
        synthesis.prepare(requests, in: directory, progress: progress, completion: completion)
    }

    func cancelAudioPreparation() { synthesis.cancelPreparation() }

    private static func decodePCM(_ data: Data, sampleRate: Double) -> AVAudioPCMBuffer? {
        let sampleSize = MemoryLayout<Int16>.stride
        let frameCount = data.count / sampleSize
        guard frameCount > 0, data.count.isMultiple(of: sampleSize), (8_000...96_000).contains(sampleRate),
              let capacity = AVAudioFrameCount(exactly: frameCount),
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate,
                                         channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
              let samples = buffer.int16ChannelData?.pointee else { return nil }
        buffer.frameLength = capacity
        let destination = UnsafeMutableRawBufferPointer(start: samples, count: data.count)
        _ = data.copyBytes(to: destination)
        return buffer
    }

    func stop(releaseIdle: Bool = false) {
        phraseID = nil
        completion = nil
        synthesis.endLive()
        activeBackend = nil
        activeTuning = VoiceTuning()
        player.stop()
        engine.stop()
        if releaseIdle { releaseIdleWorkers(includingAbandoned: true) }
    }

    private func play(_ buffer: AVAudioPCMBuffer, id: UUID) {
        do {
            let playable = try prepare(buffer)
            scheduledSeconds += Double(playable.frameLength) / playable.format.sampleRate
            buffersInFlight += 1
            player.scheduleBuffer(playable, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.phraseID == id else { return }
                    self.buffersInFlight -= 1
                    self.synthesis.pump()
                    self.finishIfPlayed()
                }
            }
            if !player.isPlaying {
                // A disconnected output can fail to start an I/O cycle. Surface
                // the error through the normal completion path on newer systems.
                #if compiler(>=6.4)
                if #available(macOS 27, *) { try player.playAudio() }
                else { player.play() }
                #else
                player.play()
                #endif
            }
        } catch {
            fail(BilingualText("Audio playback failed. \(error.localizedDescription)",
                               "Не удалось воспроизвести голос. \(error.localizedDescription)"))
        }
    }

    private func finishIfPlayed() {
        guard synthesisFinished, buffersInFlight == 0 else { return }
        let callback = completion
        phraseID = nil
        completion = nil
        activeBackend = nil
        activeTuning = VoiceTuning()
        player.stop()
        synthesis.endLive()
        callback?(nil)
    }

    private func prepare(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if buffer.format != audioFormat {
            let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate,
                                       channels: buffer.format.channelCount)
            guard let format else { throw CocoaError(.fileReadCorruptFile) }
            let conversion = buffer.format == format ? nil : AVAudioConverter(from: buffer.format, to: format)
            if buffer.format != format, conversion == nil { throw CocoaError(.fileReadCorruptFile) }
            engine.stop()
            engine.connect(player, to: pitch, format: format)
            engine.connect(pitch, to: gain, format: format)
            engine.connect(gain, to: limiter, format: format)
            engine.connect(limiter, to: engine.mainMixerNode, format: format)
            audioFormat = buffer.format
            converter = conversion
        }
        if !engine.isRunning { try engine.start() }
        guard let converter else { return buffer }
        guard let converted = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                               frameCapacity: buffer.frameLength) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try converter.convert(to: converted, from: buffer)
        return converted
    }

    private func fail(_ message: BilingualText) {
        let callback = completion
        stop()
        callback?(message)
    }
}
