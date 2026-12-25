import AppKit
import AVFoundation
import CoreText

/// One caption of the latency test and the moment it is due on screen.
struct Cue {
    enum Kind: String, CaseIterable {
        case ordinary, wrapped, brief, fade, fast
    }
    let kind: Kind
    let role: String
    let label: String?
    let text: String
    let at, until: Double
    /// Set for recorded footage, where a scene decides the voice instead of a role.
    var voice: String?

    var caption: String { label.map { $0 + ": " + text } ?? text }
    var fadeSeconds: Double { kind == .fade ? 0.15 : 0 }
}

/// A 60 fps game-like video with captions, moving lights and camera cuts. Real H.264 compression matters
/// here: a new caption is often soft on its first frame, and neighbouring frames share the same artifacts.
enum CaptionClip {
    static let width = 1728, height = 972, fps = 60
    static let bitRate = 6_000_000
    /// Top-left origin, the same place and size as in the earlier Remote Play measurements.
    static let subtitles = CGRect(x: 359, y: 790, width: 1010, height: 120)
    static let indexBits = 16
    private static let mark = 24
    private static let shotSeconds = 9.5

    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func context(_ width: Int, _ height: Int, data: UnsafeMutableRawPointer? = nil, stride: Int = 0) -> CGContext {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    }

    /// Bottom-left origin. Each strip is wide enough to scroll for one whole shot.
    private static func layers(shot: Int) -> [(image: CGImage, speed: Double)] {
        var random = Random(state: UInt64(shot) &* 7919 &+ 17)
        func strip(_ speed: Double, _ draw: (CGContext, CGFloat) -> Void) -> (CGImage, Double) {
            let span = Int(speed * shotSeconds) + width + 8
            let c = context(span, height)
            draw(c, CGFloat(span))
            if speed > 0 {
                c.setBlendMode(.sourceAtop)
                c.draw(texture, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
            }
            return (c.makeImage()!, speed)
        }
        let dusk = Bool.random(using: &random)
        // Fine texture spends the encoder's bits, as a detailed game picture does.
        let grain = context(256, 256)
        for y in stride(from: 0, to: 256, by: 2) {
            for x in stride(from: 0, to: 256, by: 2) {
                grain.setFillColor(CGColor(gray: Bool.random(using: &random) ? 1 : 0, alpha: .random(in: 0...0.22, using: &random)))
                grain.fill(CGRect(x: x, y: y, width: 2, height: 2))
            }
        }
        let texture = grain.makeImage()!
        let sky = strip(0) { c, span in
            let colors = dusk ? [CGColor(red: 0.30, green: 0.16, blue: 0.20, alpha: 1), CGColor(red: 0.85, green: 0.45, blue: 0.25, alpha: 1)]
                : [CGColor(red: 0.03, green: 0.04, blue: 0.09, alpha: 1), CGColor(red: 0.12, green: 0.14, blue: 0.26, alpha: 1)]
            let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 1])!
            c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: CGFloat(height)), options: [])
        }
        let buildings = [(35.0, 0.16, 430.0), (110.0, 0.10, 300.0)].map { speed, shade, base in
            strip(speed) { c, span in
                var x: CGFloat = 0
                while x < span {
                    let w = CGFloat.random(in: 90...230, using: &random), h = CGFloat.random(in: base...(base + 330), using: &random)
                    c.setFillColor(CGColor(gray: shade + .random(in: -0.03...0.05, using: &random), alpha: 1))
                    c.fill(CGRect(x: x, y: 0, width: w, height: h))
                    for wx in stride(from: x + 12, to: x + w - 16, by: 26) {
                        for wy in stride(from: 40, to: h - 24, by: 34) where Int.random(in: 0..<3, using: &random) == 0 {
                            c.setFillColor(CGColor(red: 1, green: .random(in: 0.7...1, using: &random), blue: .random(in: 0.4...0.9, using: &random),
                                                   alpha: .random(in: 0.35...1, using: &random)))
                            c.fill(CGRect(x: wx, y: wy, width: 11, height: 16))
                        }
                    }
                    x += w + .random(in: 8...70, using: &random)
                }
            }
        }
        // The road runs behind the captions, so lane marks and reflections move through the selected region.
        let road = strip(480) { c, span in
            c.setFillColor(CGColor(gray: 0.13, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: span, height: 262))
            for x in stride(from: CGFloat(0), to: span, by: 190) {
                c.setFillColor(CGColor(gray: 0.78, alpha: 1))
                c.fill(CGRect(x: x, y: 96, width: 92, height: 7))
            }
            for _ in 0..<Int(span / 28) {
                let x = CGFloat.random(in: 0...span, using: &random), y = CGFloat.random(in: 6...240, using: &random)
                c.setFillColor(CGColor(red: .random(in: 0.5...1, using: &random), green: .random(in: 0.3...0.9, using: &random),
                                       blue: .random(in: 0.2...0.9, using: &random), alpha: .random(in: 0.15...0.7, using: &random)))
                c.fillEllipse(in: CGRect(x: x, y: y, width: .random(in: 4...70, using: &random), height: .random(in: 2...9, using: &random)))
            }
        }
        return [sky] + buildings + [road]
    }

    /// GTA VI shows a name and its line in the same thin white type on a translucent plate
    /// during play, and larger unsigned lines with a soft shadow in cutscenes.
    private static func draw(_ cue: Cue) -> CGImage {
        let c = context(Int(subtitles.width), Int(subtitles.height))
        let signed = cue.label != nil, size: CGFloat = signed ? 23 : 27, leading: CGFloat = signed ? 32 : 50
        let font = CTFontCreateWithName("AvenirNext-Medium" as CFString, size, nil)
        func line(_ text: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.96, alpha: 1)]))
        }
        var rows = [String]()
        for word in cue.caption.split(separator: " ") {
            let next = rows.last.map { $0 + " " + word } ?? String(word)
            if rows.isEmpty || CTLineGetTypographicBounds(line(next), nil, nil, nil) > 620 { rows.append(String(word)) }
            else { rows[rows.count - 1] = next }
        }
        let lines = rows.map(line), widths = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }
        if signed {
            let width = widths.max()! + 32
            c.setFillColor(CGColor(gray: 0.06, alpha: 0.62))
            c.fill(CGRect(x: (subtitles.width - width) / 2, y: 6, width: width, height: 10 + leading * CGFloat(rows.count)))
        } else {
            c.setShadow(offset: CGSize(width: 0, height: -1), blur: 5, color: CGColor(gray: 0, alpha: 1))
        }
        for (i, row) in lines.enumerated() {
            c.textPosition = CGPoint(x: (subtitles.width - widths[i]) / 2, y: 19 + leading * CGFloat(rows.count - 1 - i))
            CTLineDraw(row, c)
        }
        return c.makeImage()!
    }

    static func write(_ cues: [Cue], seconds: Double, to url: URL) throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitRate, AVVideoAllowFrameReorderingKey: false,
                                              AVVideoMaxKeyFrameIntervalKey: 600, AVVideoExpectedSourceFrameRateKey: fps,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel] as [String: Any]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let images = cues.map(draw)
        var shot = -1, scenery: [(image: CGImage, speed: Double)] = []
        for frame in 0..<Int(seconds * Double(fps)) {
            try autoreleasepool {
                let now = Double(frame) / Double(fps)
                if Int(now / shotSeconds) != shot {
                    shot = Int(now / shotSeconds)
                    scenery = layers(shot: shot)
                }
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                    usleep(500)
                }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
                guard let buffer else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(buffer, [])
                let c = context(width, height, data: CVPixelBufferGetBaseAddress(buffer), stride: CVPixelBufferGetBytesPerRow(buffer))
                c.interpolationQuality = .low
                for layer in scenery {
                    let x = -layer.speed * (now - Double(shot) * shotSeconds)
                    c.draw(layer.image, in: CGRect(x: x, y: 0, width: Double(layer.image.width), height: Double(height)))
                }
                for (cue, image) in zip(cues, images) where now >= cue.at - 0.001 && now < cue.until - 0.001 {
                    c.setAlpha(cue.fadeSeconds == 0 ? 1 : min(1, (now - cue.at + 1 / Double(fps)) / cue.fadeSeconds))
                    c.draw(image, in: CGRect(x: subtitles.minX, y: CGFloat(height) - subtitles.maxY, width: subtitles.width, height: subtitles.height))
                    c.setAlpha(1)
                }
                // Number every frame in the top corner, outside the selected region.
                for bit in 0..<indexBits {
                    c.setFillColor(CGColor(gray: frame & (1 << bit) != 0 ? 1 : 0, alpha: 1))
                    c.fill(CGRect(x: bit * mark, y: height - mark, width: mark, height: mark))
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))) else {
                    throw writer.error ?? CocoaError(.fileWriteUnknown)
                }
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    /// The number drawn on a captured frame.
    static func index(in pixels: CVPixelBuffer) -> Int? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(pixels), scale = Double(CVPixelBufferGetWidth(pixels)) / Double(width)
        return (0..<indexBits).reduce(0) { index, bit in
            let x = Int((Double(bit) + 0.5) * Double(mark) * scale), y = Int(0.5 * Double(mark) * scale)
            return base[y * row + 4 * x + 1] > 128 ? index | 1 << bit : index
        }
    }
}

/// Decodes ahead of the display on its own thread.
final class ClipReader: @unchecked Sendable {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let ready = NSCondition()
    private var frames: [(index: Int, pixels: CVPixelBuffer)] = []
    private var finished = false

    init(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        Thread { [self] in
            while let sample = output.copyNextSampleBuffer() {
                guard let pixels = sample.imageBuffer else { continue }
                let index = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * Double(CaptionClip.fps)).rounded())
                ready.lock()
                while frames.count >= 24, !finished { ready.wait() }
                frames.append((index, pixels))
                ready.unlock()
            }
            ready.lock(); finished = true; ready.unlock()
        }.start()
    }

    /// The newest decoded frame that is due, or nil while the previous one is still current.
    func frame(dueAt index: Int) -> (index: Int, pixels: CVPixelBuffer)? {
        ready.lock()
        defer { ready.signal(); ready.unlock() }
        var due: (index: Int, pixels: CVPixelBuffer)?
        while let next = frames.first, next.index <= index { due = next; frames.removeFirst() }
        return due
    }

    func stop() { ready.lock(); finished = true; frames.removeAll(); ready.signal(); ready.unlock() }
}
