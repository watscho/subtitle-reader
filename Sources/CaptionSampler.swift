import CoreVideo
import Foundation

/// Thin bright strokes of a subtitle crop, one bit per pixel. Two consecutive maps show a caption
/// appearing without reading it. Comparing whole pictures would react to every moving background.
struct CaptionOutline {
    private static let contrast: Int16 = 60, brightness: Int16 = 170
    private let words, rows: Int
    private let bits: [UInt64]

    init?(_ pixels: CVPixelBuffer) {
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        guard width >= 64, height >= 16, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        // A tall selection is compared on every second or third row, so the cost stays near 0.1 ms.
        let step = max(1, height / 160), rows = height / step, words = (width + 63) / 64
        var map = [UInt64](repeating: 0, count: words * rows)
        var luma = [Int16](repeating: 0, count: width)
        map.withUnsafeMutableBufferPointer { map in
            luma.withUnsafeMutableBufferPointer { luma in
                for y in 0..<rows {
                    let row = base + y * step * stride
                    for x in 0..<width {
                        luma[x] = Int16((29 * Int32(row[4 * x]) + 150 * Int32(row[4 * x + 1]) + 77 * Int32(row[4 * x + 2])) >> 8)
                    }
                    for word in 0..<words {
                        var value: UInt64 = 0
                        // The last word can lie entirely within the right margin.
                        let first = max(8, word * 64), end = min(width - 8, word * 64 + 64)
                        for x in first..<max(first, end) {
                            // Two distances cover ordinary and high-resolution captures.
                            let level = luma[x], floor = level - Self.contrast
                            let thin = (luma[x - 4] <= floor && luma[x + 4] <= floor) || (luma[x - 8] <= floor && luma[x + 8] <= floor)
                            if level >= Self.brightness && thin { value |= 1 << UInt64(x & 63) }
                        }
                        map[y * words + word] = value
                    }
                }
            }
        }
        self.words = words
        self.rows = rows
        bits = map
    }

    /// At least 80 pixels of one text row gained new strokes.
    func showsNewText(since old: Self) -> Bool {
        guard old.words == words, old.rows == rows else { return false }
        let columns = words * 4, bands = (rows + 7) / 8
        var gained = [Int](repeating: 0, count: columns * bands)
        for y in 0..<rows {
            for word in 0..<words {
                let i = y * words + word
                guard bits[i] != 0 else { continue }
                // Compression can move a stroke by a pixel.
                var near = old.bits[i] | old.bits[i] << 1 | old.bits[i] >> 1
                if y > 0 { near |= old.bits[i - words] }
                if y + 1 < rows { near |= old.bits[i + words] }
                var fresh = bits[i] & ~near
                for part in 0..<4 where fresh != 0 {
                    gained[(y / 8) * columns + word * 4 + part] += (fresh & 0xFFFF).nonzeroBitCount
                    fresh >>= 16
                }
            }
        }
        return (0..<bands).contains { band in
            let text = band..<min(bands, band + 3)
            return (0..<columns).lazy.filter { column in text.reduce(0) { $0 + gained[$1 * columns + column] } >= 12 }.count >= 5
        }
    }
}

/// Chooses the frames of a 30 Hz stream that are worth reading: the first one with a new caption, another
/// soon after it to confirm the words, and otherwise one per interval.
struct CaptionSampler {
    private static let extraReadsPerSecond = 4.0
    private let interval, confirmation: TimeInterval
    private var outline: CaptionOutline?
    private var nextRead = -TimeInterval.infinity
    private var lastRead = -TimeInterval.infinity
    private var confirming = false
    private var awaitsConfirmation = false
    private var unread = false
    private var credit = extraReadsPerSecond
    private var creditedAt: TimeInterval?

    init(interval: TimeInterval, confirmation: TimeInterval) {
        self.interval = interval
        self.confirmation = confirmation
    }

    mutating func reset() { self = Self(interval: interval, confirmation: confirmation) }

    mutating func shouldRead(_ pixels: CVPixelBuffer, at time: TimeInterval) -> Bool {
        let next = CaptionOutline(pixels)
        let appeared = next.flatMap { next in outline.map(next.showsNewText(since:)) } == true
        outline = next
        if appeared, spendCredit(at: time) {
            confirming = true
            nextRead = min(nextRead, max(time, lastRead + confirmation))
        }
        // Frames arrive about 33 ms apart. Take the nearest one instead of always waiting for the following.
        unread = time < nextRead - 0.01
        guard !unread else { return false }
        nextRead = confirming ? time + confirmation : max(nextRead + interval, time + interval * 0.7)
        awaitsConfirmation = confirming
        confirming = false
        lastRead = time
        return true
    }

    /// A still picture sends no more frames. The last one is read again at this moment if it was skipped
    /// or if its caption was read only once.
    var stillPictureDeadline: TimeInterval? { unread || awaitsConfirmation ? nextRead : nil }

    mutating func readStillPicture(at time: TimeInterval) {
        awaitsConfirmation = unread && confirming
        nextRead = time + (awaitsConfirmation ? confirmation : interval)
        unread = false
        confirming = false
        lastRead = time
    }

    /// Camera cuts and flashing lights look like new text too. Past this rate only the regular reads remain.
    private mutating func spendCredit(at time: TimeInterval) -> Bool {
        credit = min(Self.extraReadsPerSecond, credit + (time - (creditedAt ?? time)) * Self.extraReadsPerSecond)
        creditedAt = time
        guard credit >= 1 else { return false }
        credit -= 1
        return true
    }
}
