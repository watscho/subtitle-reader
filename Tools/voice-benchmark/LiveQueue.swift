// JSON-lines adapter for the production game queue. The caller supplies real arrivals and PCM progress.
import Foundation

private struct Event: Decodable {
    let now, base, remaining: Double
    let idle, visible, adaptive, reset: Bool
    let cues: [Cue]
    struct Cue: Decodable { let text, role: String; let at: Double }
}
private struct Response: Encodable { let text: String?; let waiting: Int; let speed: Double }
@main
enum LiveQueue {
    static func main() throws {
        var queue = SubtitleQueue(mode: .game), pace = SubtitlePace(), lastTick = 0.0
        var playingBackground = false
        let background: (SubtitleLine) -> Bool = { $0.speakerLabel == "background" }
        let cast: (SubtitleLine) -> Bool = { $0.speakerLabel != "background" }
        while let raw = readLine() {
            let e = try JSONDecoder().decode(Event.self, from: Data(raw.utf8))
            if e.reset { queue = SubtitleQueue(mode: .game); pace = SubtitlePace(); lastTick = e.now; playingBackground = false }
            queue.observeDialogue(e.visible, at: e.now, backgroundRole: background)
            for cue in e.cues {
                var line = SubtitleLine(text: cue.text)!
                line.speakerLabel = cue.role
                queue.append(line, at: e.now, observedAt: cue.at)
            }
            if e.adaptive && !e.idle && e.now - lastTick >= 0.1 {
                pace.advance(remainingSeconds: e.remaining, queue: queue, base: e.base, elapsed: e.now-lastTick,
                             at: e.now, backgroundRole: playingBackground ? nil : background)
                lastTick = e.now
            }
            let next = e.idle ? queue.next(at: e.now, baseSpeed: e.base, backgroundRole: background, priorityReply: cast) : nil
            if let next { playingBackground = background(next.subtitle) }
            if e.idle && next == nil { pace = SubtitlePace() }
            let response = Response(text: next?.subtitle.text, waiting: queue.count, speed: e.adaptive ? pace.speed(base: e.base) : e.base)
            var out = try JSONEncoder().encode(response)
            out.append(10)
            try FileHandle.standardOutput.write(contentsOf: out)
        }
    }
}
