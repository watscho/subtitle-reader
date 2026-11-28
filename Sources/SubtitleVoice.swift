import AVFoundation
import AudioToolbox

@MainActor
final class SubtitleVoice {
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
    private var scheduledSeconds = 0.0
    private var completion: ((BilingualText?) -> Void)?

    var isSpeaking: Bool { phraseID != nil }

    func remainingNormalSeconds(estimate: Double) -> Double {
        let total = scheduledSeconds > 0 ? scheduledSeconds : estimate
        guard player.isPlaying, let renderTime = player.lastRenderTime,
              let position = player.playerTime(forNodeTime: renderTime), position.sampleRate > 0 else {
            return total
        }
        let played = max(0, Double(position.sampleTime) / position.sampleRate)
        return max(0, total - played)
    }
    var availableSpeakers: [SubtitleSpeaker] {
        silero.availableSpeakers
    }

    func prewarm(_ speaker: SubtitleSpeaker) {
        silero.prewarm(speaker)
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
        pitch.rate = Float(speed)
    }

    func speak(_ text: String, speaker: SubtitleSpeaker, settings: VoiceSettings, speed: Double,
               completion: @escaping (BilingualText?) -> Void) {
        setVolume(settings)
        scheduledSeconds = 0
        let id = UUID()
        phraseID = id
        self.completion = completion
        updatePlaybackSpeed(speed)
        silero.request(id: id, text: text, speaker: speaker) { [weak self] data in
            guard let self, self.phraseID == id else { return }
            guard let data, let buffer = Self.decodeSilero(data) else {
                self.fail(BilingualText("Silero could not read the subtitle. Try again.",
                                        "Silero не смог озвучить субтитры. Попробуй ещё раз."))
                return
            }
            self.play(buffer, id: id)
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
        silero.cancel()
        player.stop()
        engine.stop()
    }

    private func play(_ buffer: AVAudioPCMBuffer, id: UUID) {
        do {
            let playable = try prepare(buffer)
            scheduledSeconds = Double(playable.frameLength) / playable.format.sampleRate
            player.scheduleBuffer(playable, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.phraseID == id else { return }
                    let callback = self.completion
                    self.phraseID = nil
                    self.completion = nil
                    self.player.stop()
                    callback?(nil)
                }
            }
            player.play()
        } catch {
            fail(BilingualText("Audio playback failed. \(error.localizedDescription)",
                               "Не удалось воспроизвести голос. \(error.localizedDescription)"))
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

    private func fail(_ message: BilingualText) {
        let callback = completion
        stop()
        callback?(message)
    }
}
