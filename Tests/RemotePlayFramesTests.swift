import CoreVideo
import Foundation

@main
struct RemotePlayFramesTests {
    static func sample(text: Bool) -> RemotePlaySample {
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 256, 64, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        let pixels = buffer!
        CVPixelBufferLockBaseAddress(pixels, [])
        let bytes = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<64 {
            for x in 0..<256 {
                let p = bytes.advanced(by: y * CVPixelBufferGetBytesPerRow(pixels) + x * 4)
                let value: UInt8 = text && (24..<36).contains(y) && x % 8 < 3 ? 140 : 20
                p[0] = value; p[1] = value; p[2] = value; p[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return RemotePlaySample(pixels: pixels)!
    }

    static func main() {
        let blank = sample(text: false), text = sample(text: true)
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
