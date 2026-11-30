import Foundation

@main
struct ReadingModeTests {
    static let first = SubtitleLine(text: "Садись.")!
    static let middle = SubtitleLine(text: "Есть что?")!
    static let latest = SubtitleLine(text: "Да побыстрее!")!
    static let objective = SubtitleLine(text: "Доберитесь до квартиры Чарльза.", isObjective: true)!

    static func main() {
        var game = SubtitleQueue(mode: .game)
        game.append(first, at: 0)
        let current = game.next(at: 0)!
        game.append(middle, at: 1)
        game.append(latest, at: 3)
        var justBefore = game
        precondition(justBefore.next(at: 3.99)?.subtitle == middle)
        game.didFinish(current)
        precondition(game.lastCompleted == first && game.next(at: 4)?.subtitle == middle)
        precondition(game.next(at: 5)?.subtitle == latest)
        precondition(!game.hasPending && game.pendingSeconds == 0)

        var silence = SubtitleQueue(mode: .game)
        silence.append(first, at: 0)
        silence.didFinish(silence.next(at: 0)!)
        silence.append(middle, at: 1)
        silence.append(objective, at: 1)
        silence.append(latest, at: 1.2)
        silence.observeDialogue(false, at: 2)
        silence.observeDialogue(false, at: 3)
        var briefGap = silence
        briefGap.observeDialogue(true, at: 3.99)
        precondition(briefGap.next(at: 3.99)?.subtitle == middle)
        var stalledCapture = silence
        stalledCapture.observeDialogue(nil, at: 3.5)
        precondition(stalledCapture.next(at: 6)?.subtitle == middle)
        precondition(stalledCapture.next(at: 6)?.subtitle == objective)
        precondition(stalledCapture.next(at: 6)?.subtitle == latest)
        precondition(silence.requestReplay())
        silence.expireSilentDialogue(at: 4)
        precondition(silence.count == 2 && silence.next(at: 4)?.isReplay == true)
        precondition(silence.next(at: 4)?.subtitle == objective)
        precondition(silence.next(at: 6)?.subtitle == latest)
        precondition(!silence.hasPending && silence.pendingSeconds == 0)

        var resumed = SubtitleQueue(mode: .game)
        resumed.append(middle, at: 0)
        resumed.observeDialogue(false, at: 1)
        resumed.observeDialogue(true, at: 3)
        resumed.append(latest, at: 3.2)
        precondition(resumed.count == 2 && resumed.next(at: 3.2)?.subtitle == middle)

        var movie = SubtitleQueue(mode: .movie)
        for line in [first, middle, latest] { movie.append(line, at: 0) }
        movie.observeDialogue(false, at: 1)
        var switched = movie
        switched.mode = .game
        precondition(switched.next(at: 3)?.subtitle == latest && !switched.hasPending, "Keep the closing line after silence")
        for line in [first, middle, latest] { precondition(movie.next(at: 10)?.subtitle == line) }

        let suite = "ReadingModeTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(ReadingMode.load(from: defaults) == .movie)
        ReadingMode.game.save(to: defaults)
        precondition(ReadingMode.load(from: defaults) == .game)

        for mode in [ReadingMode.game, .movie] {
            var pending = SubtitleQueue(mode: mode)
            pending.append(latest, at: 0)
            var pace = SubtitlePace()
            for _ in 0..<10 { pace.advance(remainingSeconds: 8, queue: pending, base: 1.1, elapsed: 0.1) }
            precondition(pace.speed(base: 1.1) >= 1.5)
        }
        for (count, kept) in [(4, 3), (8, 4)] {
            var busy = SubtitleQueue(mode: .game)
            let lines = (1...count).map { SubtitleLine(text: "Да, \($0).")! }
            for line in lines { busy.append(line, at: 0) }
            var heard: [SubtitleLine] = []
            while let item = busy.next(at: 5) { heard.append(item.subtitle) }
            precondition(heard == Array(lines.suffix(kept)), "Keep a recent sequence without trimming it twice")
        }
        var lengthy = SubtitleQueue(mode: .game)
        for number in 1...4 {
            lengthy.append(SubtitleLine(text: String(repeating: "длинная реплика ", count: 10) + String(number))!, at: 0)
        }
        precondition(lengthy.next(at: 4)?.subtitle.text.hasSuffix("4") == true && !lengthy.hasPending)
        checkCaptureRows()
        print("Game catch-up, silence, replay, objectives, capture gaps, adaptive speed in both modes and movie FIFO passed.")
    }

    static func checkCaptureRows() {
        var gate = SubtitleGate()
        let text = "\(first.text)\n\(objective.text)"
        _ = gate.readFrame(text, highlightedObjective: objective.text)
        let both = gate.readFrame(text, highlightedObjective: objective.text)
        precondition(both.hasDialogue == true && both.subtitles == [first, objective])
        let unchanged = gate.readFrame(text)
        precondition(unchanged.hasDialogue == true && unchanged.subtitles.isEmpty)
        precondition(gate.readFrame("").hasDialogue == false)
        precondition(gate.readFrame(objective.text).hasDialogue == false)
        let wrapped = "Нормас. Помнишь меня?\nВиделись в клубе."
        _ = gate.readFrame(wrapped)
        precondition(gate.readFrame(wrapped).subtitles.map(\.text) == [wrapped])
    }
}
