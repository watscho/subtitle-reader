import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// Which frames of a 30 fps picture are read, without Vision.
@main
struct CaptionSamplerTests {
    private static let size = CGSize(width: 1010, height: 120)

    /// A dark or bright scene that scrolls with time, and optional captions on top.
    private static func frame(_ captions: [String], shift: Int = 0, bright: Bool = false) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        let pixels = buffer!
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let c = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                          bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        c.setFillColor(CGColor(gray: bright ? 0.7 : 0.15, alpha: 1))
        c.fill(CGRect(origin: .zero, size: size))
        for i in 0..<14 {
            c.setFillColor(CGColor(gray: i % 2 == 0 ? 0.35 : 0.9, alpha: 1))
            c.fill(CGRect(x: (i * 97 + shift * 13) % 1010, y: i * 31 % 90, width: 60, height: 28))
        }
        for (row, text) in captions.reversed().enumerated() {
            let font = CTFontCreateWithName("AvenirNext-Medium" as CFString, 27, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
            c.setShadow(offset: .zero, blur: 5, color: CGColor(gray: 0, alpha: 1))
            c.textPosition = CGPoint(x: (size.width - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: 20 + 50 * CGFloat(row))
            CTLineDraw(line, c)
        }
        return pixels
    }

    private static func reads(interval: TimeInterval = 0.125, confirmation: TimeInterval = 0.06, frames: Int,
                              _ picture: (Int) -> CVPixelBuffer) -> [Int] {
        var sampler = CaptionSampler(interval: interval, confirmation: confirmation)
        return (0..<frames).filter { sampler.shouldRead(picture($0), at: 100 + Double($0) / 30) }
    }

    /// Bright vertical strokes over the whole picture.
    private static func strokes(width: Int) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, width, 16, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        CVPixelBufferLockBaseAddress(buffer!, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer!, []) }
        let base = CVPixelBufferGetBaseAddress(buffer!)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<16 {
            for x in 0..<width * 4 { base[y * CVPixelBufferGetBytesPerRow(buffer!) + x] = x / 4 % 16 < 3 ? 255 : 0 }
        }
        return buffer!
    }

    static func main() {
        // The player can select an area of any width. 1476 pixels closed the reader in a live session.
        for width in Array(64...260) + [1476] {
            precondition(CaptionOutline(strokes(width: width)) != nil, "No outline for \(width) pixels")
        }

        // Without captions a still or moving scene is read 8 times a second, as before.
        let still = reads(frames: 300) { _ in frame([]) }, moving = reads(frames: 300) { frame([], shift: $0) }
        precondition((78...82).contains(still.count) && (78...82).contains(moving.count), "\(still.count) and \(moving.count) reads in 10 s")

        // Each caption is read on its first frame at any phase, and again two frames later.
        for start in 30..<38 {
            for (old, new) in [([], ["Все сложно."]), (["Кто она?"], ["Чего?"]), (["Забирай, больше тут нет."], ["Забирай, больше тут нет.", "Все!"])] {
                let found = reads(frames: 60) { frame($0 < start ? old : new, shift: $0) }
                // Two reads never come closer than the confirmation interval.
                let first = found.first { $0 >= start }!
                precondition(first - start <= 1 && found.contains(first + 2), "\(new) shown at \(start), read at \(found)")
            }
        }

        // A second caption right after the first is not lost.
        let quick = reads(frames: 60) { frame($0 < 30 ? [] : $0 < 33 ? ["Ну все, ну все!"] : ["Угомонись."], shift: $0) }
        precondition(quick.contains { (30..<33).contains($0) } && quick.contains { (33..<35).contains($0) })

        // A leaving caption and the same caption over a changing scene cause no extra reads.
        let same = reads(frames: 300) { frame($0 > 200 ? [] : ["Слушай, у меня дела."], shift: $0) }
        precondition(same.count <= 84, "\(same.count) reads of one caption in 10 s")

        // Flashing pictures cannot raise the load without limit.
        let flashing = reads(frames: 300) { frame($0 % 2 == 0 ? ["Все через одно место."] : ["Выкладывай деньги, быстро!"], shift: $0) }
        precondition(flashing.count <= 175, "\(flashing.count) reads in 10 s")

        // The frame that turned out to be the last one is still due after the picture stops.
        var sampler = CaptionSampler(interval: 0.125, confirmation: 0.06)
        precondition(sampler.shouldRead(frame([]), at: 1) && sampler.stillPictureDeadline == nil)
        precondition(!sampler.shouldRead(frame(["Да."]), at: 1.033))
        let skipped = sampler.stillPictureDeadline!
        precondition(skipped > 1.033 && skipped < 1.2)
        sampler.readStillPicture(at: skipped)
        precondition(sampler.stillPictureDeadline == nil)
        precondition(sampler.shouldRead(frame(["Ты врешь, Джейсон."]), at: 2))
        let second = sampler.stillPictureDeadline!
        precondition(abs(second - 2.06) < 0.001, "A new caption on a still picture needs its second reading")
        sampler.readStillPicture(at: second)
        precondition(sampler.stillPictureDeadline == nil)
        print("PASS captions are read on their first frame, confirmed soon after, with a bounded load")
    }
}
