import Foundation

/// Lines and signs that Vision has read in Latin letters during recorded Russian GTA VI sessions.
@main
struct DialogueLanguageTests {
    static func main() throws {
        checkStrayText()
        checkForeignWords()
        checkChangeOfLanguage()
        try checkGameText()
        print("Stray Latin text, foreign words, a change of subtitle language and game text passed.")
    }

    private static func line(_ text: String, speaker: String? = nil) -> SubtitleLine {
        var line = SubtitleLine(text: text)!
        line.speakerLabel = speaker
        if let speaker { line.originalCaption = speaker + ": " + text }
        return line
    }

    private static func russian(at time: TimeInterval = 0) -> DialogueLanguage {
        var language = DialogueLanguage()
        for text in ["Ну, я надеюсь, тебе со мной не скучно?", "Ну да, точно, я умираю со скуки.", "Поехали."] {
            precondition(language.read(line(text), at: time, isRussianGameText: { false }) == .asDetected)
        }
        return language
    }

    private static func checkStrayText() {
        var language = russian()
        let signs = ["...NE NE NE", "Huaral Huvaral", "OH HE GOT DONE CONG E NANA CAN TO AN HONE", "Rani aral", "BUY & SELL",
                     "LEONIDA AUTO GREAT", "KEY LENTO POLICE", "NORTH ing Sands", "de vier it", "HANDLE WITH CARE", "ca", "GREAT"]
        for (index, text) in signs.enumerated() {
            precondition(language.read(line(text), at: Double(index), isRussianGameText: { false }) == .stray, text)
        }
        precondition(language.read(line("Давай!"), at: 20, isRussianGameText: { false }) == .asDetected)
        precondition(language.read(line("GREAT"), at: 21, isRussianGameText: { false }) == .stray)
        // The dialogue is long over.
        precondition(language.read(line("GREAT"), at: 142, isRussianGameText: { false }) == .asDetected)

        // One Russian misreading says nothing about an English session.
        var english = DialogueLanguage()
        for text in ["Let's go.", "Все!", "Get in the car, Jason."] {
            precondition(english.read(line(text), at: 0, isRussianGameText: { false }) == .asDetected)
        }
    }

    private static func checkForeignWords() {
        var language = russian()
        for text in ["Эй, benvenuto!", "Тебе конец, carechimba!", "У них жилеты от Bravo Security.", "Эта chiquita?"] {
            precondition(SubtitleLine(text: text)!.language == .english)
            precondition(language.read(line(text), at: 1, isRussianGameText: { false }) == .russian, text)
        }
        for (text, expected) in [("A-a-a!", "А-а-а!"), ("A-a-a! B...", "А-а-а! В..."), ("M-M-Moo", "М-М-Моо"), ("O-o...", "О-о...")] {
            precondition(language.read(line(text), at: 1, isRussianGameText: { false }) == .russian, text)
            precondition(DialogueLanguage.cyrillicHesitation(text) == expected, text)
        }
        for text in ["B-b-but", "GREAT", "TO", "CAMEO", "T-shirt", "X-ray"] {
            precondition(DialogueLanguage.cyrillicHesitation(text) == nil, text)
        }
        precondition(language.read(line("Puta...", speaker: "Лусия"), at: 2, isRussianGameText: { false }) == .russian)
        precondition(language.read(line("Puta..."), at: 3, isRussianGameText: { true }) == .russian)
    }

    private static func checkChangeOfLanguage() {
        var language = russian()
        precondition(language.read(line("I hope you're not bored with me."), at: 1, isRussianGameText: { false }) == .stray)
        for text in ["Yeah, I'm bored to death here.", "Go!", "Right."] {
            precondition(language.read(line(text), at: 2, isRussianGameText: { false }) == .asDetected, text)
        }
        // A sentence between two Russian lines is not a change of language.
        language = russian()
        for _ in 0..<3 {
            precondition(language.read(line("I hope you're not bored with me."), at: 1, isRussianGameText: { false }) == .stray)
            precondition(language.read(line("Давай!"), at: 1, isRussianGameText: { false }) == .asDetected)
        }
        precondition(language.read(line("Go!", speaker: "Lucia"), at: 2, isRussianGameText: { false }) == .asDetected)
        precondition(language.read(line("Right."), at: 3, isRussianGameText: { false }) == .asDetected)
    }

    private static func checkGameText() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dialogue-language-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = try DialogueStore(directory: root)
        let file = root.appendingPathComponent("game.tsv")
        try "id\ttext\tlanguage\n1\tPuta...\tru\n2\tGreat!\ten\n3\tДавай!\tru\n".write(to: file, atomically: true, encoding: .utf8)
        try store.importTSV(url: file, source: "fixture", mapping: DialogueTSVMapping(text: 1, language: 2, rowID: 0)) { name, _ in name }
        for text in ["Puta...", "Puta…"] {
            let found = try store.isGameText(text, language: .russian)
            precondition(found, text)
        }
        for text in ["Great!", "GREAT", "...NE NE NE", "ca"] {
            let found = try store.isGameText(text, language: .russian)
            precondition(!found, text)
        }
    }
}
