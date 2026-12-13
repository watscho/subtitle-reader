// Compile alongside AppLanguage.swift, SubtitleLine.swift and SubtitleQueue.swift.
import Foundation

struct Run: Decodable {
    let backend: String
    let lines: [Cue]
}
struct Cue: Decodable {
    let scene, text, role: String
    let at, wall: Double
    let chunks: [[Double]]
}
struct Playing {
    let cue: Cue
    let item: SubtitleQueue.Item
    let start: Double
    var chunk = 0
    var supplied = 0.0
    var heard = 0.0
}
struct Result: Encodable {
    let backend, scene, policy: String
    let offered, spoken, castOffered, castSpoken, maxWaiting: Int
    let maxAudibleDelay, drainedAt: Double
}

func replay(_ backend: String, _ cues: [Cue], _ priority: Bool, _ mode: ReadingMode) -> Result {
    let byText = Dictionary(uniqueKeysWithValues: cues.map { ($0.text, $0) })
    let base: Double
    switch backend {
    case "qwen", "qwen-design": base = 1.25
    case "voxcpm2": base = 1.15
    case "fish-s2-pro": base = 1
    default: base = 1.12
    }
    let adaptive = ["silero", "kokoro", "macos"].contains(backend)
    var queue = SubtitleQueue(mode: mode)
    let bg: ((SubtitleLine) -> Bool)? = priority ? { $0.speakerLabel == "background" } : nil
    let cast: ((SubtitleLine) -> Bool)? = priority ? { $0.speakerLabel != "background" } : nil
    var pace = SubtitlePace(), current: Playing?
    var next = 0, spoken = 0, castSpoken = 0, maxWaiting = 0, tick = 0
    var delays = [Double]()
    let step = 0.01
    while next < cues.count || queue.hasPending || current != nil {
        let now = Double(tick) * step
        precondition(now < 1800, "replay did not drain")
        if var p = current {
            let elapsed = now - p.start
            // Consume only audio that was available during the preceding tick.
            p.heard = min(p.supplied, p.heard + step * (adaptive ? pace.speed(base: base) : base))
            while p.chunk < p.cue.chunks.count, p.cue.chunks[p.chunk][0] <= elapsed {
                if p.chunk == 0 { delays.append(now - p.cue.at) }
                p.supplied += p.cue.chunks[p.chunk][1]
                p.chunk += 1
            }
            if p.chunk == p.cue.chunks.count && p.heard >= p.supplied && elapsed >= p.cue.wall {
                queue.didFinish(p.item)
                current = nil
            } else {
                current = p
                if adaptive && tick % 10 == 0 {
                    let expected = elapsed >= p.cue.wall ? p.supplied : max(p.supplied, p.item.estimatedSeconds)
                    let currentIsBackground = bg?(p.item.subtitle) == true
                    pace.advance(remainingSeconds: max(0, expected - p.heard), queue: queue, base: base,
                                 elapsed: 0.1, at: now, backgroundRole: currentIsBackground ? nil : bg)
                }
            }
        }
        while next < cues.count && cues[next].at <= now {
            let cue = cues[next]
            var line = SubtitleLine(text: cue.text)!
            line.speakerLabel = cue.role
            queue.append(line, at: now, observedAt: cue.at)
            next += 1
        }
        // The last subtitle leaves the screen after two seconds.
        queue.observeDialogue(now < cues.last!.at + 2, at: now, backgroundRole: bg)
        if current == nil {
            if let item = queue.next(at: now, baseSpeed: base, backgroundRole: bg, priorityReply: cast) {
                let cue = byText[item.subtitle.text]!
                current = Playing(cue: cue, item: item, start: now)
                spoken += 1
                if cue.role != "background" { castSpoken += 1 }
            } else { pace = SubtitlePace() }
        }
        maxWaiting = max(maxWaiting, queue.count)
        tick += 1
    }
    return Result(backend: backend, scene: cues[0].scene, policy: mode == .movie ? "fifo" : (priority ? "priority" : "no-priority"),
                  offered: cues.count, spoken: spoken, castOffered: cues.filter { $0.role != "background" }.count,
                  castSpoken: castSpoken, maxWaiting: maxWaiting, maxAudibleDelay: delays.max() ?? 0,
                  drainedAt: Double(tick - 1) * step)
}

@main
enum Replay {
    static func main() throws {
        var results = [Result]()
        for path in CommandLine.arguments.dropFirst() {
            let run = try JSONDecoder().decode(Run.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            for scene in ["station", "junction", "market"] {
                let cues = run.lines.filter { $0.scene == scene }
                precondition(cues.count == ["station": 5, "junction": 8, "market": 10][scene])
                for (priority, mode) in [(true, ReadingMode.game), (false, .game), (false, .movie)] {
                    let result = replay(run.backend, cues, priority, mode)
                    precondition(mode != .movie || result.spoken == result.offered)
                    results.append(result)
                }
            }
        }
        print(String(decoding: try JSONEncoder().encode(results), as: UTF8.self))
    }
}
