import CoreGraphics
import Foundation

@main
struct GameDialogueReplayTests {
    static func main() {
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }
        let jackie = "Джеки: Во-первых... за языком следи."
        let second = "Мой лапусик — никакая не псина. Во-вторых,"
        let third = "он прекрасно обходится без людей."
        let screen = ["Тусовщик: Твое лицо!", jackie, second, third]
        let observations = screen.enumerated().map { index, text in
            SubtitleTextSelector.Observation(text: text,
                bounds: CGRect(x: 0.25, y: 0.77 - Double(index) * 0.16, width: 0.5, height: 0.10),
                inkFraction: 0.16)
        }
        let match = SubtitleTextSelector.recognize(from: observations.reversed(),
            frameSize: CGSize(width: 2500, height: 510), rowSeparator: "\n", detectSpeakers: true)
        check(match?.line.text == screen.joined(separator: "\n"), "Collect all four rows in visual order")
        let faintTail = SubtitleTextSelector.Observation(text: "Погоди.",
            bounds: CGRect(x: 0.45, y: 0.345, width: 0.10, height: 0.113), inkFraction: 0.030, confidence: 0.5)
        let partygoer = SubtitleTextSelector.Observation(text: "Тусовщик: Ладно, иди-ка сюда. Эй...",
            bounds: CGRect(x: 0.22, y: 0.491, width: 0.56, height: 0.155), inkFraction: 0.086)
        let size = CGSize(width: 2500, height: 510)
        let faint = SubtitleTextSelector.recognize(from: [faintTail, partygoer], frameSize: size,
                                                   rowSeparator: "\n", detectSpeakers: true)
        check(faint?.line.text == partygoer.text + "\nПогоди.", "Keep a short faded continuation under a named speaker")
        check(SubtitleTextSelector.recognize(from: [faintTail], frameSize: size, detectSpeakers: true) == nil,
              "An isolated faint word cannot start dialogue")
        typealias Frame = (text: String, highlight: String?)
        func read(_ frames: [Frame]) -> [SubtitleLine] {
            var gate = SubtitleGate()
            return frames.flatMap { frame in
                (0..<3).flatMap { _ in
                    gate.readFrame(frame.text, highlightedObjective: frame.highlight, detectSpeakers: true).subtitles
                }
            }
        }
        let apology = "Бэйлюкс: Ну, извините!"
        let task = "Отправляйтесь в Peewees."
        let both = apology + "\n" + task
        let flicker = read([(task, task), (both, task), (both, nil), (both, task)])
        check(flicker.map(\.text) == [task, "Ну, извините!"] && flicker[0].isObjective,
              "A fading objective must stay separate from the apology")
        var intermittent = SubtitleGate()
        let changes: [String?] = [task, nil, nil, task, nil]
        let alternating = changes.flatMap {
            intermittent.readFrame(both, highlightedObjective: $0, detectSpeakers: true).subtitles
        }
        check(alternating.map(\.text) == ["Ну, извините!", task] && alternating.last?.isObjective == true,
              "One highlight frame identifies a persistent objective without duplicating dialogue")
        let guardName = "«Брат Гуардиа»"
        let speech = "Эй, похоже,\nв наши ряды затесалась крыса."
        for marker in ["[По-испански]", "[По испанский)", "По-испански]", "[По‑испански"] {
            let named = read([(guardName + ": " + marker + " " + speech, nil)])
            check(named.map(\.text) == [speech] && named.first?.speakerLabel == guardName, "Remove OCR marker " + marker)
            let unnamed = read([(marker + " " + speech.replacingOccurrences(of: "\n", with: " "), nil)])
            check(unnamed.map(\.text) == [speech.replacingOccurrences(of: "\n", with: " ")], "Remove marker without a label")
        }
        let lostColon = read([(guardName + " [По-испански] " + speech, nil)])
        check(lostColon.map(\.text) == [speech] && lostColon.first?.speakerLabel == guardName, "Recover a quoted label before a language cue")
        let lostBrackets = read([(guardName + ": По испанский Эй, похоже,\nв наши ряды затесалась крыса.", nil)])
        check(lostBrackets.map(\.text) == [speech], "Recover the missing brackets before a new interjection")
        check(CharacterNames.infer(guardName, profile: "GTA VI") == .male, "Use the male default for the singular Guardia role")
        let split = read([(guardName + ": [По-испански]\n" + speech, nil)])
        check(split.map(\.text) == [speech] && split.first?.speakerLabel == guardName, "Keep speaker when the note occupies its own row")
        check(read([("[По-испански]", nil)]).isEmpty, "A language cue alone is silent")
        check(read([("Лусия: По-испански я немного говорю.", nil)]).first?.text == "По-испански я немного говорю.",
              "Keep an actual sentence about speaking Spanish")
        check(read([("Лусия: [смех] По-испански?", nil)]).first?.text == "[смех] По-испански?", "Keep unrelated brackets")
        var plainGate = SubtitleGate()
        let plain = guardName + ": [По-испански] Эй, похоже."
        _ = plainGate.readFrame(plain)
        check(plainGate.readFrame(plain).subtitles.first?.text == guardName + ": Эй, похоже.", "Movie and plain OCR also remove the cue")
        let kamal = "Камаль: Вся эта херня уже в прошлом, с ней покончено.\nЯ завязал."
        let reply = "Джеки: Ты серьёзно?"
        let clipped = read([(kamal, nil), ("Я завязал.\n" + reply, nil), (kamal, nil)])
        check(clipped.map(\.speakerLabel) == ["Камаль", "Джеки"], "A wrapped tail keeps the visible line alive")
        let lostLabel = read([(apology, nil), ("Ну, извините!", nil), (apology, nil)])
        check(lostLabel.map(\.speakerLabel) == ["Бэйлюкс"], "Keep a signed line through loss of just its label")
        let question = "Даунплей: И эта публика заслуживает,\nчтобы перед ней выступил настоящий рэпер.\nНастоящий рэпер?"
        let answer = read([(question, nil), ("Настоящий рэпер?", nil), ("Даунплей: Настоящий рэпер.", nil)])
        check(answer.count == 2 && answer.last?.text == "Настоящий рэпер.",
              "A newly signed answer can repeat the words of the previous unsigned tail")
        let resident = "Местные жители: Ты как со мной разговариваешь?"
        let middle = "У тебя ни грамма мускулов! Ты хоть сколько жмешь?"
        let last = "Килограмм?"
        let full = [resident, middle, last].joined(separator: "\n")
        let partial = [resident, last].joined(separator: "\n")
        let lucia = "Лусия: Ладно. Значит... я была права."
        let residentExchange = read([
            (full, nil), (partial, nil), (full, nil), (partial, nil), (full + "\n" + lucia, nil)
        ])
        check(residentExchange.map(\.speakerLabel) == ["Местные жители", "Лусия"] &&
              residentExchange.first?.text.contains(middle) == true,
              "Losing and recovering a middle row must keep the original speech and the next reply")
        let changed = [resident, "А сколько поднимаешь ты?", last].joined(separator: "\n")
        check(read([(full, nil), (changed, nil)]).count == 2,
              "Matching first and last rows must still allow a new middle row")
        let fourRows = [resident, "У тебя ни грамма мускулов!", "Ты хоть сколько жмешь?", last]
        let shortened = [fourRows[0], fourRows[2], last].joined(separator: "\n")
        let sequence = read([(fourRows.joined(separator: "\n"), nil), (shortened, nil), (changed, nil)])
        check(sequence.count == 2 && sequence.last?.text.contains("А сколько поднимаешь ты?") == true,
              "Only suppress retained rows from the same subtitle in their original order")
        let growing = "Тусовщик: О-о, секси!"
        let extensionFrames = read([(growing, nil), (growing + "\nЛадно.", nil), (growing, nil),
                                    (growing + "\nЛадно.", nil)])
        check(extensionFrames.map(\.text) == ["О-о, секси!", "Ладно."] &&
              extensionFrames.allSatisfy { $0.speakerLabel == "Тусовщик" },
              "Speak only the newly visible continuation, using the original voice")
        let noisy = read([("Джеки: Камаль! Я просила не впутывать меня в свои\nкобелиные дрязги.", nil),
                          ("джеки: камаль. и просила не впутывать меня в свои\nкобелиные дрязги.\n" + kamal, nil)])
        check(noisy.map(\.speakerLabel) == ["Джеки", "Камаль"], "Keep a known speaker when OCR loses uppercase")
        let caseOnly = read([("Тусовщик: Твое лицо!", nil), ("тусовщик: твое лицо:\n" + jackie, nil)])
        check(caseOnly.map(\.speakerLabel) == ["Тусовщик", "Джеки"], "A lowercased visible label must not be spoken")
        let parking = ": Припаркуйся у входа, и я выйду."
        let names = read([("Дре куан" + parking, nil), ("Дре'куан" + parking, nil)])
        check(names.count == 1, "An OCR spelling change cannot repeat the parking instruction")
        let dialogue = read([("Джейсон: Покажи, покажи!", nil), ("Лусия: Покажи, покажи!", nil),
                             ("", nil), ("", nil), ("Лусия: Покажи, покажи!", nil)])
        check(dialogue.map(\.speakerLabel) == ["Джейсон", "Лусия", "Лусия"], "Keep replies and later real repeats")
        for (label, gender) in [("Дре куан", CharacterGender.male), ("Дре'куан", .male),
                                ("Бэйлюкс", .female), ("Джеки", .female), ("Камаль", .male),
                                ("Тусовщик", .male)] {
            check(CharacterNames.infer(label, profile: "GTA VI") == gender, "Route " + label)
        }
        for failure in failures { print("FAIL: " + failure) }
        if !failures.isEmpty { exit(1) }
        print("Game dialogue replay regressions passed.")
    }
}
