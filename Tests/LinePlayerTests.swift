import AVFoundation

/// The voice output without a sound device: an offline engine asks for 512 frames at a time.
@main
@MainActor
struct LinePlayerTests {
    private static let rate = 24_000.0
    private static let block = 512
    private static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!

    @MainActor private final class Output {
        let engine = AVAudioEngine()
        let player = LinePlayer()
        private let buffer: AVAudioPCMBuffer

        init() throws {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: AVAudioFrameCount(block))
            let node = try player.prepare(format)
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            try engine.start()
            buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block))!
        }

        /// Completions arrive on the main queue, so let it run after each block.
        func render(_ seconds: Double) async throws -> [Float] {
            var result: [Float] = []
            for _ in 0..<Int((seconds * rate / Double(block)).rounded(.up)) {
                let status = try engine.renderOffline(AVAudioFrameCount(block), to: buffer)
                precondition(status == .success)
                result += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: block)
                await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
            }
            return result
        }
    }

    /// A voiced tone that starts and ends at full level.
    private static func speech(_ seconds: Double, from start: Int = 0) -> AVAudioPCMBuffer {
        let count = Int(seconds * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        buffer.frameLength = AVAudioFrameCount(count)
        for i in 0..<count {
            let t = Double(start + i) / rate
            buffer.floatChannelData![0][i] = Float(0.3 * sin(2 * .pi * 180 * t) + 0.1 * sin(2 * .pi * 540 * t + 1))
        }
        return buffer
    }

    private static func heard(_ sound: [Float]) -> (from: Double, to: Double)? {
        guard let first = sound.firstIndex(where: { abs($0) > 0.03 }), let last = sound.lastIndex(where: { abs($0) > 0.03 }) else { return nil }
        return (Double(first) / rate, Double(last) / rate)
    }

    static func main() async throws {
        // A line after a pause is heard at once at every speed, lasts as long as it should and reports its end after its last sound.
        for speed in [1.0, 1.1, 1.3, 1.75] {
            let output = try Output()
            output.player.rate = Float(speed)
            _ = try await output.render(0.5)
            var ended = false
            try output.player.schedule(speech(1), completion: .rendered) { ended = true }
            output.player.endLine()
            precondition(output.player.isPlaying)
            var sound: [Float] = [], endedAt: Double?
            while sound.count < Int(1.5 * rate) {
                sound += try await output.render(Double(block) / rate)
                if ended, endedAt == nil { endedAt = Double(sound.count) / rate }
            }
            let range = heard(sound)!
            print(String(format: "speed %.2f: heard from %.1f to %.1f ms, end reported at %.1f ms", speed, range.from * 1000, range.to * 1000, (endedAt ?? -1) * 1000))
            precondition(range.from < 0.02, "The line started late")
            precondition(abs(range.to - 1 / speed) < 0.05, "The line lasted \(range.to) s")
            precondition(abs(endedAt! - 1 / speed) < 0.05, "The end was reported at \(endedAt!) s")
        }

        // The same line in short chunks sounds the same as in one piece.
        let whole = try Output(), parts = try Output()
        try whole.player.schedule(speech(1.2), completion: .rendered) {}
        whole.player.endLine()
        var finished: [Int] = []
        let chunk = Int(0.05 * rate)
        for i in 0..<24 { try parts.player.schedule(speech(0.05, from: i * chunk), completion: .rendered) { finished.append(i) } }
        parts.player.endLine()
        precondition(abs(parts.player.queuedSeconds - 1.2) < 0.001)
        let a = try await whole.render(1.4), b = try await parts.render(1.4)
        precondition(zip(a, b).allSatisfy { abs($0 - $1) < 0.0001 }, "Chunks changed the sound")
        precondition(finished == Array(0..<24), "\(finished)")

        // Late speech pauses the line instead of losing or repeating a part of it.
        let late = try Output()
        try late.player.schedule(speech(0.4), completion: .rendered) {}
        let before = try await late.render(0.6)
        precondition(late.player.isPlaying && late.player.playedSeconds < 0.4)
        try late.player.schedule(speech(0.8, from: Int(0.4 * rate)), completion: .rendered) {}
        late.player.endLine()
        let after = try await late.render(1.2)
        let paused = before.lastIndex { $0 != 0 }! + 1
        precondition(paused.isMultiple(of: block) && paused < Int(0.4 * rate))
        let joined = Array(before[..<paused]) + after
        precondition(zip(a, joined).allSatisfy { abs($0 - $1) < 0.0001 }, "The pause changed the sound")

        // An interrupted line never reports its end, also not in place of the next one.
        let next = try Output()
        var old = 0, new = 0
        try next.player.schedule(speech(1), completion: .rendered) { old += 1 }
        next.player.endLine()
        _ = try await next.render(0.3)
        next.player.stop()
        precondition(!next.player.isPlaying)
        try next.player.schedule(speech(0.5), completion: .rendered) { new += 1 }
        next.player.endLine()
        precondition(next.player.playedSeconds == 0)
        let second = try await next.render(0.4)
        precondition(old == 0 && new == 0 && heard(second)!.from < 0.02)
        _ = try await next.render(0.3)
        precondition(old == 0 && new == 1)

        // At zero volume the line is silent but takes its time.
        let mute = try Output()
        var muted = false
        mute.player.isMuted = true
        try mute.player.schedule(speech(0.5), completion: .playedBack) { muted = true }
        mute.player.endLine()
        let quiet = try await mute.render(0.3)
        precondition(quiet.allSatisfy { $0 == 0 } && !muted)
        _ = try await mute.render(0.4)
        try await Task.sleep(for: .milliseconds(20))
        precondition(muted)
        print("PASS lines start at once, keep their sound in chunks, wait for late speech and report their own end")
    }
}
