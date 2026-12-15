import Foundation
@testable import ReaderCore

@main
struct SileroPauseTests {
    static func main() {
        func tone(_ level: Int16, _ milliseconds: Int) -> [Int16] {
            Array(repeating: level, count: milliseconds * 24)
        }
        func play(_ samples: [Int16], packet: Int = 8192, replyWaiting: Bool = false) -> [Int16] {
            let filter = SileroPauseFilter()
            filter.replyWaiting = replyWaiting
            var output = Data()
            for start in stride(from: 0, to: samples.count, by: packet) {
                let chunk = samples[start..<min(start + packet, samples.count)]
                let data = chunk.withUnsafeBytes { Data($0) }
                output.append(filter.process(data))
            }
            output.append(filter.finish())
            precondition(output.count == (samples.count - filter.removedSamples) * 2)
            return output.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        }

        let first = tone(17_000, 315)
        let next = tone(-12_000, 125)
        let gap = tone(0, 330)
        let quietEnd = tone(0, 180)
        let input = first + gap + next + quietEnd
        let expected = first + tone(0, 125) + next + tone(0, 30)
        let waiting = first + tone(0, 95) + next + tone(0, 30)
        for size in [1, 119, 120, 817, 8192, input.count] {
            precondition(play(input, packet: size) == expected, "A packet boundary changed pause trimming")
            precondition(play(input, packet: size, replyWaiting: true) == waiting)
        }
        let handoff = SileroPauseFilter()
        var joined = handoff.process((first + gap).withUnsafeBytes { Data($0) })
        handoff.replyWaiting = true
        joined.append(handoff.process((next + gap).withUnsafeBytes { Data($0) }))
        handoff.replyWaiting = false
        joined.append(handoff.process(first.withUnsafeBytes { Data($0) }))
        joined.append(handoff.finish())
        let alternating = first + tone(0, 95) + next + tone(0, 125) + first
        precondition(joined == alternating.withUnsafeBytes { Data($0) })
        precondition(play(first + tone(0, 155) + next) == first + tone(0, 155) + next)
        precondition(play(first + tone(0, 160) + next) == first + tone(0, 125) + next)
        precondition(play(first + tone(0, 75)) == first + tone(0, 75))
        precondition(play(first + tone(0, 80)) == first + tone(0, 30))
        precondition(play(first + tone(0, 115) + next) == first + tone(0, 115) + next)
        let consonant = tone(-175, 45)
        precondition(play(first + consonant + quietEnd) == first + consonant + tone(0, 30))
        for (samples, trimmed) in [(first + quietEnd, true), (first + tone(0, 75), false),
                                   (first + quietEnd + [Int16.min], false), (quietEnd, false)] {
            let filter = SileroPauseFilter()
            _ = filter.process(samples.withUnsafeBytes { Data($0) })
            precondition(!filter.trimmedEnd)
            _ = filter.finish()
            precondition(filter.trimmedEnd == trimmed)
        }
        let faded = play(first + tone(100, 120))
        precondition(faded.count == first.count + 30 * 24)
        precondition(faded[first.count] == 100 && faded.last == 0)
        precondition(play(first + tone(0, 120) + next) == first + tone(0, 120) + next)
        precondition(play(gap + first) == gap + first)
        precondition(play(gap) == gap)
        let quietSpeech = tone(350, 240) + tone(-155, 190)
        precondition(play(first + quietSpeech + next) == first + quietSpeech + next)
        precondition(play(first + quietSpeech + next, replyWaiting: true) == first + quietSpeech + next)
        let lowVoice = tone(2000, 60) + tone(45, 200) + tone(-2000, 20)
        precondition(play(lowVoice) == lowVoice)
        let interrupted = first + tone(0, 100) + [Int16.min] + tone(0, 100) + next
        precondition(play(interrupted) == interrupted)
        let partial = first + gap + [Int16.min, 1200, 33]
        precondition(play(partial) == first + tone(0, 125) + [Int16.min, 1200, 33])
        let edges = play(first + tone(80, 500) + tone(-80, 500) + next)
        precondition(edges.count == first.count + 125 * 24 + next.count)
        precondition(edges[first.count] == 80 && edges[edges.count - next.count - 1] == -80)
        precondition(zip(edges.dropFirst(first.count), edges.dropFirst(first.count + 1))
            .prefix(125 * 24 - 1).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
        print("PASS Silero gaps, edge samples, split packets, quiet speech and partial frames")
    }
}
