import AVFoundation
import AudioToolbox
import Combine

@MainActor
final class SubtitleVoice {
    private let engine = AVAudioEngine()
    private let line = LinePlayer()
    private let processes: [VoiceBackend: VoiceProcess]
    @Published private(set) var startup: VoiceStartup?
    private lazy var synthesis: DialogueAudioSynthesis = {
        let synthesis = DialogueAudioSynthesis(processes: processes)
        synthesis.onStartup = { [weak self] in self?.startup = $0 }
        synthesis.onLiveGeneration = { [weak self] backend in
            guard let self, backend == .silero else { return }
            self.sileroTurn = true
            self.cancelWarningExpiry()
            if self.memoryPressure == .warning { self.processes[.silero]?.releaseOnIdle = false }
        }
        synthesis.onIdle = { [weak self] in
            guard let self, self.memoryPressure != .normal else { return }
            for worker in self.processes.values where worker.releaseOnIdle { worker.unloadIfIdle() }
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
    private var outputObserver: AnyCancellable?
    private(set) var memoryPressure: VoiceMemoryPressure = .normal
    private var teraGameSession = false
    private var sileroTurn = false
    private var warningExpiry: Task<Void, Never>?
    private var scheduledSeconds = 0.0
    private var pauseFilter: SileroPauseFilter?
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
        let removed = Double(pauseFilter?.removedSamples ?? 0) / Double(SileroPauseFilter.sampleRate)
        let duration = synthesis.recordedDuration.map { $0 - removed } ?? estimate
        let total = synthesisFinished ? scheduledSeconds : max(scheduledSeconds, duration)
        return max(0, total - (line.isPlaying ? line.playedSeconds : 0))
    }
    var availableSpeakers: [SubtitleSpeaker] {
        VoiceBackend.allCases.flatMap { processes[$0]?.availableSpeakers ?? [] }
    }

    func usesInstalledPack(_ backend: VoiceBackend) -> Bool {
        processes[backend]?.usesInstalledPack == true
    }

    func setTeraGameSession(_ enabled: Bool) {
        guard teraGameSession != enabled else { return }
        teraGameSession = enabled
        updateTeraRetention()
    }

    private func updateTeraRetention() {
        guard let tera = processes[.terattsv2] else { return }
        let shortGrace = teraGameSession && memoryPressure == .warning
        tera.releaseOnIdle = memoryPressure != .normal && !shortGrace
        tera.setIdleLifetime(shortGrace ? 30 : 60)
        if tera.releaseOnIdle { tera.unloadIfIdle() }
    }

    func prewarm(_ backend: VoiceBackend, extendIdleLifetime: Bool = false) {
        guard memoryPressure == .normal ||
              (backend == .terattsv2 && teraGameSession && memoryPressure == .warning) else { return }
        processes[backend]?.prewarm(extendIdleLifetime: extendIdleLifetime)
    }

    func isWorkerReady(_ backend: VoiceBackend) -> Bool { processes[backend]?.isReady == true }
    func isWorkerWarming(_ backend: VoiceBackend) -> Bool { processes[backend]?.isWarming == true }

    func preventLiveGeneration() { synthesis.preventLiveGeneration() }

    var canPrepareNext: Bool { isSpeaking && scheduledSeconds > 0 && synthesis.canPrepareNext }
    var nextDuration: TimeInterval? { synthesis.nextDuration }
    func prepareNext(_ request: DialogueAudioRequest, in directory: URL) {
        synthesis.prepareNext(request, in: directory)
    }
    func cancelNext() { synthesis.cancelNext() }

    func releaseIdleSpeechWorkers() {
        endWarningGrace()
        releaseIdleWorkers()
    }

    // A warning between two lines used to reload both Silero language
    // models for every live request. Keep only the speaking worker through
    // a short dialogue gap. Cache hits and preparation never extend it.
    private func cancelWarningExpiry() {
        warningExpiry?.cancel()
        warningExpiry = nil
    }

    private func endWarningGrace() {
        cancelWarningExpiry()
        guard memoryPressure == .warning, let worker = processes[.silero] else { return }
        worker.releaseOnIdle = true
        worker.unloadIfIdle()
    }

    private func finishSileroTurn() {
        guard sileroTurn else { return }
        sileroTurn = false
        guard memoryPressure == .warning else { return }
        warningExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.endWarningGrace()
        }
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
        if level != .warning { cancelWarningExpiry() }
        for process in processes.values { process.releaseOnIdle = level != .normal }
        updateTeraRetention()
        if level == .warning, sileroTurn || warningExpiry != nil {
            processes[.silero]?.releaseOnIdle = false
        }
        synthesis.setMemoryPressure(level)
        guard level != .normal else { return }
        for process in processes.values where process.releaseOnIdle {
            if process.isGenerating { process.trimFreeMemory() }
            else { process.unloadIfIdle() }
        }
    }

    func confirmCriticalPressure() {
        guard memoryPressure == .critical else { return }
        // Tera releases the worker on the terminal packet. Let an in-flight
        // game line finish while critical pressure blocks new synthesis.
        if !teraGameSession || synthesis.activeBackend != .terattsv2 {
            synthesis.cancelLiveIfMemoryPressureIsCritical()
        }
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
        engine.attach(gain)
        engine.attach(limiter)
        line.outputDelay = { [weak self] in self?.engine.outputNode.presentationLatency ?? 0 }
        // The engine stops itself when the output device changes. Continue the line on the new one.
        outputObserver = NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.resumeOutput() } }
        pressureObserver = VoicePressureObserver(changed: { [weak self] in self?.handleMemoryPressure($0) },
            criticalAfterCleanup: { [weak self] in self?.confirmCriticalPressure() })
    }

    func setVolume(_ settings: VoiceSettings) {
        line.isMuted = settings.playbackVolume(background: background) == 0
        gain.globalGain = settings.gainDecibels(background: background) + Float(activeTuning.gain)
    }

    func setBackground(_ enabled: Bool, settings: VoiceSettings) {
        background = enabled
        gain.bands[2].bypass = !enabled
        setVolume(settings)
    }

    func updatePlaybackSpeed(_ speed: Double) {
        guard isSpeaking else { return }
        line.rate = Float(speed * naturalPlaybackRate)
    }

    func setReplyWaiting(_ waiting: Bool) {
        pauseFilter?.replyWaiting = waiting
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
              shortenSileroPauses: compactPauses,
              cacheDirectory: cacheDirectory, onSkipped: onSkipped, onFirstBuffer: onFirstBuffer, completion: completion)
    }

    func speak(_ request: DialogueAudioRequest, settings: VoiceSettings, speed: Double, tuning: VoiceTuning,
               background: Bool = false, shortenSileroPauses: Bool = false,
               cacheDirectory: URL? = nil, onSkipped: (() -> Void)? = nil,
               onFirstBuffer: ((_ receivedAt: TimeInterval, _ scheduledAt: TimeInterval) -> Void)? = nil,
               completion: @escaping (BilingualText?) -> Void) {
        let playback = startPlayback(speaker: request.speaker, settings: settings, speed: speed, tuning: tuning,
                                     background: background, failure: DialogueAudioSynthesis.synthesisError(request.speaker.backend),
                                     onFirstBuffer: onFirstBuffer, completion: completion)
        pauseFilter = shortenSileroPauses && request.speaker.backend == .silero ? SileroPauseFilter() : nil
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
        line.pitchCents = activeTuning.pitchCents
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
            // The player needs speech ahead of its position, however short the recording's chunks are.
            return self.phraseID == id && (self.buffersInFlight < 3 || self.line.queuedSeconds < 0.3)
        }, { [weak self] event in
            guard let self, self.phraseID == id else { return }
            @MainActor func schedule(_ data: Data, rate: Double, receivedAt: TimeInterval, quietEnd: Bool = false) {
                let first = self.scheduledSeconds == 0
                guard let buffer = Self.decodePCM(data, sampleRate: rate) else {
                    self.fail(failure)
                    return
                }
                self.play(buffer, id: id, quietEnd: quietEnd)
                if first, self.phraseID == id {
                    onFirstBuffer?(receivedAt, ProcessInfo.processInfo.systemUptime)
                }
            }
            switch event {
            case .audio(let data, let sampleRate):
                let receivedAt = ProcessInfo.processInfo.systemUptime
                // Older recordings at a different rate use the ordinary decoder.
                if sampleRate != Double(SileroPauseFilter.sampleRate), self.scheduledSeconds == 0 {
                    self.pauseFilter = nil
                }
                guard let filter = self.pauseFilter else {
                    schedule(data, rate: sampleRate, receivedAt: receivedAt)
                    return
                }
                guard sampleRate == Double(SileroPauseFilter.sampleRate), data.count.isMultiple(of: 2) else {
                    self.fail(failure)
                    return
                }
                let pcm = filter.process(data)
                if !pcm.isEmpty { schedule(pcm, rate: sampleRate, receivedAt: receivedAt) }
            case .finished:
                if let tail = self.pauseFilter?.finish(), !tail.isEmpty {
                    schedule(tail, rate: Double(SileroPauseFilter.sampleRate), receivedAt: ProcessInfo.processInfo.systemUptime,
                             quietEnd: self.pauseFilter?.trimmedEnd == true)
                    guard self.phraseID == id else { return }
                }
                guard self.scheduledSeconds > 0 else {
                    self.fail(failure)
                    return
                }
                self.synthesisFinished = true
                self.line.endLine()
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
        pauseFilter = nil
        completion = nil
        sileroTurn = false
        endWarningGrace()
        synthesis.endLive()
        activeBackend = nil
        activeTuning = VoiceTuning()
        line.stop()
        engine.stop()
        if releaseIdle { releaseIdleWorkers(includingAbandoned: true) }
    }

    private var canJoinReply: Bool {
        !background && pauseFilter?.replyWaiting == true &&
            synthesis.nextSampleRate == Double(SileroPauseFilter.sampleRate)
    }

    private func play(_ buffer: AVAudioPCMBuffer, id: UUID, quietEnd: Bool) {
        do {
            let playable = try prepare(buffer)
            let join = quietEnd && canJoinReply
            let first = scheduledSeconds == 0
            try line.schedule(playable, completion: join ? .rendered : .playedBack) { [weak self] in
                guard let self, self.phraseID == id else { return }
                self.buffersInFlight -= 1
                self.synthesis.pump()
                self.finishIfPlayed(renderedEnd: join)
            }
            scheduledSeconds += Double(playable.frameLength) / playable.format.sampleRate
            buffersInFlight += 1
            if first { watchOutput(id) }
        } catch {
            fail(BilingualText("Audio playback failed. \(error.localizedDescription)",
                               "Не удалось воспроизвести голос. \(error.localizedDescription)"))
        }
    }

    /// A disconnected output can accept the engine and never ask it for sound.
    private func watchOutput(_ id: UUID) {
        let cycles = line.renderCycles
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.phraseID == id, self.line.renderCycles == cycles else { return }
            self.fail(BilingualText("The audio output is not responding.", "Аудиовыход не отвечает."))
        }
    }

    private func resumeOutput() {
        guard isSpeaking, scheduledSeconds > 0, !engine.isRunning else { return }
        do { try engine.start() } catch {
            fail(BilingualText("Audio playback failed. \(error.localizedDescription)",
                               "Не удалось воспроизвести голос. \(error.localizedDescription)"))
        }
    }

    private func finishIfPlayed(renderedEnd: Bool = false) {
        // The last quiet buffer follows every word on the same player.
        // Once rendered, downstream effects and the output device can drain
        // while we enqueue a prepared reply. Keep the engine running.
        guard synthesisFinished, buffersInFlight == 0 || (renderedEnd && canJoinReply) else { return }
        let callback = completion
        phraseID = nil
        pauseFilter = nil
        completion = nil
        activeBackend = nil
        activeTuning = VoiceTuning()
        line.stop()
        finishSileroTurn()
        synthesis.endLive(keepNext: true)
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
            if let old = line.node { engine.detach(old) }
            let source = try line.prepare(format)
            engine.attach(source)
            engine.connect(source, to: gain, format: format)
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
