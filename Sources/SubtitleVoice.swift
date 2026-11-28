import AVFoundation
import AudioToolbox

@MainActor
final class SubtitleVoice {
    private let synthesizer = AVSpeechSynthesizer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private let silero = SileroProcess()
    private let gain = AVAudioUnitEQ(numberOfBands: 0)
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
    private var queuedBuffers = 0
    private var synthesisSpeed = 1.0
    private var scheduledSeconds = 0.0
    private var synthesisFinished = false
    private var completion: ((String?) -> Void)?

    var isSpeaking: Bool { phraseID != nil }

    func remainingNormalSeconds(estimate: Double) -> Double {
        let scheduled = scheduledSeconds * synthesisSpeed
        let total = synthesisFinished ? scheduled : max(scheduled, estimate)
        guard player.isPlaying, let renderTime = player.lastRenderTime,
              let position = player.playerTime(forNodeTime: renderTime), position.sampleRate > 0 else {
            return total
        }
        let played = max(0, Double(position.sampleTime) / position.sampleRate) * synthesisSpeed
        return max(0, total - played)
    }
    var availableSpeakers: [SubtitleSpeaker] {
        silero.isInstalled ? SubtitleSpeaker.allCases : [.milena]
    }

    func prewarm(_ speaker: SubtitleSpeaker) {
        if speaker != .milena { silero.prewarm() }
    }

    init() {
        engine.attach(player)
        engine.attach(pitch)
        engine.attach(gain)
        engine.attach(limiter)
    }

    func setVolume(_ settings: VoiceSettings) {
        player.volume = settings.volume == 0 ? 0 : 1
        gain.globalGain = settings.gainDecibels
    }

    func updatePlaybackSpeed(_ speed: Double) {
        guard isSpeaking else { return }
        pitch.rate = Float(speed / synthesisSpeed)
    }

    func speak(_ text: String, speaker: SubtitleSpeaker, settings: VoiceSettings, speed: Double,
               completion: @escaping (String?) -> Void) {
        setVolume(settings)
        synthesisSpeed = speaker == .milena ? settings.speed : 1
        scheduledSeconds = 0

        let id = UUID()
        phraseID = id
        self.completion = completion
        updatePlaybackSpeed(speed)
        if speaker != .milena {
            silero.request(id: id, text: text, speaker: speaker) { [weak self] data in
                guard let self, self.phraseID == id else { return }
                guard let data, let buffer = Self.decodeSilero(data) else {
                    self.fail("Silero не ответил. Попробуй еще раз или выбери Милену.")
                    return
                }
                self.receive(buffer, for: id)
                guard self.phraseID == id else { return }
                self.synthesisFinished = true
                self.finishIfReady()
            }
            return
        }

        let voice = AVSpeechSynthesisVoice.speechVoices().first {
            $0.name == "Milena" && $0.language.hasPrefix("ru")
        } ?? AVSpeechSynthesisVoice(language: "ru-RU")
        guard let voice else {
            fail("Русский голос недоступен. Добавь его в настройках Универсального доступа macOS.")
            return
        }

        let phrase = AVSpeechUtterance(string: text)
        phrase.voice = voice
        phrase.rate = min(AVSpeechUtteranceMaximumSpeechRate,
                          max(AVSpeechUtteranceMinimumSpeechRate,
                              AVSpeechUtteranceDefaultSpeechRate * Float(synthesisSpeed)))
        synthesizer.write(phrase) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            DispatchQueue.main.async { self?.receive(pcm, for: id) }
        }
    }

    private static func decodeSilero(_ data: Data) -> AVAudioPCMBuffer? {
        let sampleSize = MemoryLayout<Int16>.stride
        let frameCount = data.count / sampleSize
        guard frameCount > 0, data.count.isMultiple(of: sampleSize),
              let capacity = AVAudioFrameCount(exactly: frameCount),
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000,
                                         channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
              let samples = buffer.int16ChannelData?.pointee else { return nil }
        buffer.frameLength = capacity
        let destination = UnsafeMutableRawBufferPointer(start: samples, count: data.count)
        _ = data.copyBytes(to: destination)
        return buffer
    }

    func stop() {
        phraseID = nil
        completion = nil
        queuedBuffers = 0
        synthesisFinished = false
        silero.cancel()
        synthesizer.stopSpeaking(at: .immediate)
        player.stop()
        engine.stop()
    }

    private func receive(_ buffer: AVAudioPCMBuffer, for id: UUID) {
        guard phraseID == id else { return }
        if buffer.frameLength == 0 {
            synthesisFinished = true
            finishIfReady()
            return
        }

        do {
            let playable = try prepare(buffer)
            scheduledSeconds += Double(playable.frameLength) / playable.format.sampleRate
            queuedBuffers += 1
            player.scheduleBuffer(playable, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.phraseID == id else { return }
                    self.queuedBuffers -= 1
                    self.finishIfReady()
                }
            }
            if !player.isPlaying { player.play() }
        } catch {
            fail("Не удалось воспроизвести голос. \(error.localizedDescription)")
        }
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

    private func fail(_ message: String) {
        let callback = completion
        stop()
        callback?(message)
    }

    private func finishIfReady() {
        guard synthesisFinished, queuedBuffers == 0 else { return }
        let callback = completion
        phraseID = nil
        completion = nil
        synthesisFinished = false
        player.stop()
        callback?(nil)
    }
}
