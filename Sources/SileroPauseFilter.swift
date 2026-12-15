import Foundation

/// One automatic game line, after cache I/O. Silero produces mono 24 kHz Int16.
/// Classify 5 ms windows across packets and keep both edges of an internal gap.
final class SileroPauseFilter {
    static let sampleRate = 24_000
    private static let windowSize = sampleRate / 200
    private static let longGap = 32 * windowSize    // 160 ms
    private static let minimumTail = 16 * windowSize // 80 ms
    private static let retainedTail = 6 * windowSize // 30 ms, including the fade
    var replyWaiting = false
    private var window: [Int16] = []
    private var gap: [Int16] = []
    private var speechPeak = 0
    private(set) var removedSamples = 0
    private(set) var trimmedEnd = false

    func process(_ data: Data) -> Data {
        var result = Data(capacity: data.count)
        data.withUnsafeBytes { bytes in
            for offset in stride(from: 0, to: bytes.count, by: 2) {
                window.append(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                if window.count == Self.windowSize { consume(into: &result) }
            }
        }
        return result
    }

    func finish() -> Data {
        var result = Data()
        if !window.isEmpty { consume(into: &result) }
        // Only end-of-stream distinguishes trailing silence from a pause.
        // Keep the release of the final word even at the fastest game rate.
        if gap.count >= Self.minimumTail {
            trimmedEnd = true
            let cut = gap.count - Self.retainedTail
            removedSamples += cut
            gap.removeLast(cut)
            for i in 0..<Self.windowSize {
                let index = gap.count - 1 - i
                gap[index] = Int16(Int(gap[index]) * i / Self.windowSize)
            }
        }
        gap.withUnsafeBytes { result.append(contentsOf: $0) }
        gap.removeAll()
        return result
    }

    private func consume(into result: inout Data) {
        defer { window.removeAll(keepingCapacity: true) }
        let peak = window.reduce(0) { max($0, abs(Int($1))) }
        // Require an established voice. A single sample above 1% of its
        // peak (at most 144/32768) protects the entire window.
        if speechPeak >= 1024, peak <= min(144, speechPeak / 100) {
            // Bound storage even if the worker delivers seconds of silence.
            let overflow = gap.count + window.count - Self.longGap
            if overflow > 0 {
                let middle = Self.longGap / 2
                gap.removeSubrange(middle..<(middle + overflow))
                removedSamples += overflow
            }
            gap.append(contentsOf: window)
            return
        }
        speechPeak = max(speechPeak, peak)
        if gap.count == Self.longGap {
            // Join the two quiet edges with a 5 ms crossfade to avoid a click.
            let length = Self.windowSize
            let edge = (replyWaiting ? 9 : 12) * length // 45 or 60 ms per word
            let right = gap.count - edge - length
            for i in 0..<length {
                let a = Int(gap[edge + i]), b = Int(gap[right + i])
                gap[edge + i] = Int16((a * (length - i) + b * i) / length)
            }
            let cut = (edge + length)..<(gap.count - edge)
            removedSamples += cut.count
            gap.removeSubrange(cut)
        }
        if !gap.isEmpty {
            gap.withUnsafeBytes { result.append(contentsOf: $0) }
            gap.removeAll(keepingCapacity: true)
        }
        window.withUnsafeBytes { result.append(contentsOf: $0) }
    }
}
