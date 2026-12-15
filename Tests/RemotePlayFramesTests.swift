import CoreVideo
import Foundation

@main
struct RemotePlayFramesTests {
    static func crop(text: Bool, extraRow: Bool = false) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 256, 64, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        let pixels = buffer!
        CVPixelBufferLockBaseAddress(pixels, [])
        let bytes = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<64 {
            for x in 0..<256 {
                let p = bytes.advanced(by: y * CVPixelBufferGetBytesPerRow(pixels) + x * 4)
                let mark = extraRow && (49..<55).contains(y) && (8..<11).contains(x)
                let value: UInt8 = mark || (text && (24..<36).contains(y) && x % 8 < 3) ? 140 : 20
                p[0] = value; p[1] = value; p[2] = value; p[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return pixels
    }

    static func checkStableCaption() {
        let image = crop(text: true)
        let reading = SubtitleRecognition(line: SubtitleLine(text: "Jason: Wait!")!, confidence: 1)
        var history = RemotePlayFrames()
        func begin(_ time: Double) {
            precondition(history.begin(sample: RemotePlaySample(pixels: image)!, at: time,
                                       size: CGSize(width: 256, height: 64)))
        }
        begin(0)
        history.finish(reading, signedPixels: image)
        begin(0.125)
        precondition(history.reuseStableReading(in: image) == nil, "Confirmation requires independent readings")
        history.finish(reading, signedPixels: image)
        begin(0.25)
        precondition(history.reuseStableReading(in: image) == nil, "Language changes require three fresh readings")
        history.finish(reading, signedPixels: image)
        let stable = history
        begin(0.375)
        precondition(history.reuseStableReading(in: image)?.line == reading.line)
        begin(0.5)
        precondition(history.reuseStableReading(in: image)?.line == reading.line)
        begin(0.625)
        precondition(history.reuseStableReading(in: image) == nil, "Recheck even a stationary caption")
        for changed in [crop(text: false), crop(text: true, extraRow: true)] {
            history = stable
            begin(0.375)
            precondition(history.reuseStableReading(in: changed) == nil)
        }
        for time in [0.52, 1.0] {
            history = stable
            begin(time)
            precondition(history.reuseStableReading(in: image) == nil)
        }
        for unsafe in [SubtitleRecognition(line: reading.line, confidence: 0.5),
                       SubtitleRecognition(line: reading.line, confidence: 1, highlightedObjective: "Go!"),
                       SubtitleRecognition(line: SubtitleLine(text: "Mandy: Wait!")!, confidence: 1)] {
            history = stable
            begin(0.375)
            history.finish(unsafe, signedPixels: image)
            begin(0.5)
            precondition(history.reuseStableReading(in: image) == nil)
        }
    }

    static func main() {
        // A 128 ms primary read of a one-frame caption missed the ordinary
        // 125 ms retry budget during the long gameplay replay.
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.128, interval: 0.125, pendingAge: nil))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.128, interval: 0.125, pendingAge: 0.125))
        // A complete one-frame line disappeared during a 274 ms read.
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.274, interval: 0.125, pendingAge: nil))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.274, interval: 0.125, pendingAge: 0.25))
        // A slow first pass must not lose the only crop of a complete line.
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.34, interval: 0.125, pendingAge: nil))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.34, interval: 0.125, pendingAge: 0.375))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.50, interval: 0.125, pendingAge: 0.5))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.55, interval: 0.125, pendingAge: nil))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.34, interval: 0.125, pendingAge: 0.55))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.60, interval: 0.125, pendingAge: nil))
        precondition(SubtitleCapture.canFinishConfirmation(elapsed: 0.34, interval: 0.125, pendingAge: 0.675))
        precondition(!SubtitleCapture.canFinishConfirmation(elapsed: 0.72, interval: 0.125, pendingAge: nil))
        precondition(!SubtitleCapture.canFinishConfirmation(elapsed: 0.34, interval: 0.125, pendingAge: 0.75))
        precondition(!SubtitleCapture.canFinishConfirmation(elapsed: 0.50, interval: 0.125,
                                                           pendingAge: 0.25, previousCost: 0.34))
        precondition(!SubtitleCapture.canFinishConfirmation(elapsed: 0.44, interval: 0.125,
                                                           pendingAge: 0.55, previousCost: 0.20))
        checkStableCaption()
        let blank = RemotePlaySample(pixels: crop(text: false))!, text = RemotePlaySample(pixels: crop(text: true))!
        precondition(!blank.hasTextEdges && text.hasTextEdges)
        precondition(text.resembles(text) && !text.resembles(blank))
        var state = RemotePlayFrames()
        let size = CGSize(width: 256, height: 64)
        precondition(state.begin(sample: text, at: 0, size: size))
        precondition(!state.begin(sample: text, at: 0, size: size))
        precondition(!state.begin(sample: text, at: -0.1, size: size))
        precondition(!state.degraded)
        precondition(state.begin(sample: text, at: 0.2, size: size) && state.degraded)
        let box = CGRect(x: 0.25, y: 0.4, width: 0.5, height: 0.12)
        let raw = SubtitleRecognition(line: SubtitleLine(text: "Джейсон: Беги!")!, confidence: 0.5, bounds: box)
        let other = SubtitleRecognition(line: SubtitleLine(text: "Лусия: Осторожно!")!, confidence: 1,
                                       bounds: box.offsetBy(dx: 0, dy: 0.3))
        let changedSpeaker = SubtitleRecognition(line: other.line, confidence: 1, bounds: box)
        precondition(state.select(raw: raw, filtered: changedSpeaker, detectSpeakers: true, rule: .init())?.line == raw.line)
        precondition(state.select(raw: raw, filtered: nil, detectSpeakers: true, rule: .init())?.confidence == raw.confidence)
        state.finish(raw)
        precondition(state.select(raw: raw, filtered: other, detectSpeakers: true, rule: .init())?.line == raw.line)
        precondition(state.begin(sample: blank, at: 0.4, size: size))
        state.finish(nil)
        precondition(state.begin(sample: blank, at: 0.6, size: size))
        precondition(state.recent.count == 3 && !state.degraded)
        precondition(state.begin(sample: text, at: 1.6, size: size) && state.recent.count == 1)
        precondition(state.begin(sample: text, at: 1.8, size: CGSize(width: 192, height: 64)) && state.recent.count == 1)
        var gate = SubtitleGate()
        for fragment in ["Отправля", "Отправл"] {
            precondition(gate.readFrame(fragment, confidence: 1, detectSpeakers: true, remotePlay: true).subtitles.isEmpty)
        }
        precondition(gate.readFrame("Давай", detectSpeakers: true, remotePlay: true).subtitles.isEmpty)
        precondition(gate.readFrame("Давай", detectSpeakers: true, remotePlay: true).subtitles.first?.text == "Давай")
        print("Remote Play frame history and short-word confirmation passed")
    }
}
