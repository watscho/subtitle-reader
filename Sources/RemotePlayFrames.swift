import CoreVideo
import Foundation

/// A sparse description keeps recent subtitle crops independent from ScreenCaptureKit's three-buffer pool.
struct RemotePlaySample {
    let edgeCount: Int
    let edgeStrength: Double
    let blocking: Double
    let signature: [UInt8]

    init?(pixels: CVPixelBuffer) {
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        guard w >= 24, h >= 8, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        var outline = [UInt8](repeating: 0, count: 32 * 12)
        var n = 0, strength = 0, seams = 0, inner = 0
        let minX = w / 8, span = w - 2 * minX
        // At each JPEG/H.264 block boundary sample the adjacent interior edges as a control.
        let step = max(8, (span / 160 / 8) * 8)
        for y in stride(from: 0, to: h, by: max(1, h / 60)) {
            let row = bytes.advanced(by: y * rowBytes)
            for x in stride(from: max(8, minX / 8 * 8), to: w - minX - 4, by: step) {
                func luma(_ at: Int) -> Int {
                    let p = row.advanced(by: at * 4)
                    return (Int(p[0]) + 6 * Int(p[1]) + 3 * Int(p[2])) / 10
                }
                let a = luma(x - 1), b = luma(x), c = luma(x + 1), d = luma(x + 2)
                seams += abs(b - a)
                inner += abs(d - c)
                let contrast = max(a, b, c, d) - min(a, b, c, d)
                guard contrast >= 24, max(a, b, c, d) >= 100 else { continue }
                n += 1
                strength += contrast
                let cell = min(11, y * 12 / h) * 32 + max(0, min(31, (x - minX) * 32 / span))
                outline[cell] = min(15, outline[cell] + 1)
            }
        }
        edgeCount = n
        edgeStrength = n == 0 ? 0 : Double(strength) / Double(n)
        blocking = Double(seams + 1) / Double(inner + 1)
        signature = outline
    }

    var hasTextEdges: Bool {
        guard edgeCount >= 12 else { return false }
        // At least three separated columns of strokes in the same horizontal band.
        return (0..<12).contains { row in
            signature[row * 32..<(row + 1) * 32].filter { $0 > 0 }.count >= 3
        }
    }

    func resembles(_ other: Self) -> Bool {
        var common = 0, union = 0
        for (lhs, rhs) in zip(signature, other.signature) {
            common += Int(min(lhs, rhs))
            union += Int(max(lhs, rhs))
        }
        return union > 0 && Double(common) / Double(union) >= 0.55
    }
}

/// Compare fine, bright strokes over the entire crop, including a new row
/// outside the old text bounds. Keep no references to the capture buffer.
private struct CaptionStrokes {
    private let contrast: [UInt8]

    init?(_ pixels: CVPixelBuffer) {
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        guard width >= 8, height >= 8, width <= 1_048_576 / height,
              CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        var luma = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = bytes.advanced(by: y * stride)
            for x in 0..<width {
                let p = row.advanced(by: 4 * x)
                luma[y * width + x] = UInt8((Int(p[0]) + 6 * Int(p[1]) + 3 * Int(p[2])) / 10)
            }
        }
        var edges = [UInt8](repeating: 0, count: luma.count)
        var strong = 0
        for y in 0..<height {
            let above = max(0, y - 2) * width, below = min(height - 1, y + 2) * width
            let row = y * width
            for x in 0..<width {
                let low = min(luma[above + x], luma[below + x],
                              luma[row + max(0, x - 2)], luma[row + min(width - 1, x + 2)])
                let value = luma[row + x]
                if value > low {
                    edges[row + x] = value - low
                    if value - low >= 105 { strong += 1 }
                }
            }
        }
        guard strong >= 64 else { return nil }
        contrast = edges
    }

    func matches(_ other: Self) -> Bool {
        guard contrast.count == other.contrast.count else { return false }
        // Allow compression noise but reject even a small new or missing mark.
        for i in contrast.indices {
            let a = contrast[i], b = other.contrast[i]
            if (a >= 105 && b < 55) || (b >= 105 && a < 55) { return false }
        }
        return true
    }
}

struct RemotePlayFrames {
    static let historyWindow: TimeInterval = 0.65

    struct Entry {
        let at: TimeInterval
        let sample: RemotePlaySample
        var reading: SubtitleRecognition?
    }
    private(set) var recent: [Entry] = []
    private(set) var degraded = false
    private var size = CGSize.zero
    private var stable: (reading: SubtitleRecognition, strokes: CaptionStrokes, at: TimeInterval)?
    private var reuses = 0

    mutating func begin(sample: RemotePlaySample, at time: TimeInterval, size: CGSize) -> Bool {
        guard time.isFinite else { return false }
        if let latest = recent.last, time <= latest.at && self.size == size { return false }
        if self.size != size || recent.last.map({ time - $0.at > Self.historyWindow }) == true {
            self = Self()
        }
        self.size = size
        recent.append(Entry(at: time, sample: sample))
        if recent.count > 3 { recent.removeFirst() }
        let weak = recent.suffix(2).map {
            $0.sample.hasTextEdges && ($0.sample.blocking > 1.18 || $0.sample.edgeStrength < 61)
        }
        if weak.count == 2, weak.allSatisfy({ $0 }) { degraded = true }
        if weak.allSatisfy({ !$0 }) { degraded = false }
        return true
    }

    mutating func reuseStableReading(in pixels: CVPixelBuffer) -> SubtitleRecognition? {
        guard let stable, let frame = recent.last, reuses < 2, frame.at - stable.at <= 0.26,
              frame.at > stable.at, let strokes = CaptionStrokes(pixels), stable.strokes.matches(strokes) else { return nil }
        reuses += 1
        recent[recent.count - 1].reading = stable.reading
        return stable.reading
    }

    mutating func finish(_ reading: SubtitleRecognition?, signedPixels: CVPixelBuffer? = nil) {
        guard !recent.isEmpty else { return }
        recent[recent.count - 1].reading = reading
        stable = nil
        reuses = 0
        // The gate needs a third independent reading when the language changes.
        // A reused result must never be what confirms a new label or line.
        guard let signedPixels, let reading, recent.count == 3, recent.allSatisfy({ entry in
            guard let match = entry.reading else { return false }
            return match.isReliable && match.highlightedObjective == nil && match.line.text == reading.line.text
        }), let strokes = CaptionStrokes(signedPixels) else { return }
        stable = (reading, strokes, recent[recent.count - 1].at)
    }

    func select(raw: SubtitleRecognition?, filtered: SubtitleRecognition?, detectSpeakers: Bool,
                rule: SpeakerRule) -> SubtitleRecognition? {
        guard let filtered else { return raw }
        guard let raw else { return filtered }
        if raw.line.text == filtered.line.text { return filtered.confidence > raw.confidence ? filtered : raw }
        guard let a = raw.bounds, let b = filtered.bounds else { return raw }
        let overlap = a.intersection(b)
        guard !overlap.isNull, overlap.width * overlap.height >= min(a.width * a.height, b.width * b.height) * 0.65 else {
            return raw
        }
        let rawRows = raw.line.text.split(whereSeparator: \.isNewline)
        let filteredRows = filtered.line.text.split(whereSeparator: \.isNewline)
        // A transformed crop can clip a leading name or the wrapped tail.
        guard filteredRows.count >= rawRows.count else { return raw }
        if detectSpeakers {
            func speaker(_ row: Substring) -> String? {
                if let exact = CharacterDialogue.parse(String(row), speakerRule: rule)?.speakerLabel {
                    return exact.lowercased()
                }
                // The gate can recover a lowercase label from a previous frame.
                let capitalized = row.prefix(1).uppercased() + row.dropFirst()
                return CharacterDialogue.parse(capitalized, speakerRule: rule)?.speakerLabel?.lowercased()
            }
            for (before, after) in zip(rawRows, filteredRows) {
                let name = speaker(before)
                if (name != nil || rawRows.count > 1), name != speaker(after) { return raw }
            }
        }
        func score(_ r: SubtitleRecognition) -> Float {
            var score = r.score
            if detectSpeakers, r.line.text.split(whereSeparator: \.isNewline).contains(where: {
                CharacterDialogue.parse(String($0), speakerRule: rule) != nil
            }) { score += 0.15 }
            if r.highlightedObjective != nil { score += 0.08 }
            if let current = recent.last, let prior = recent.dropLast().last, current.sample.resembles(prior.sample),
               prior.reading?.line.text == r.line.text { score += 0.1 }
            return score
        }
        return score(filtered) > score(raw) + 0.03 ? filtered : raw
    }
}
