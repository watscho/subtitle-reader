import Foundation

@main
struct SpeakerRuleTests {
    static func main() throws {
        for (format, caption): (SpeakerRule.Format, String) in [
            (.colon, "Саша：Подожди!"), (.brackets, "[Саша] Подожди!"),
            (.dash, "Саша — Подожди!"), (.dash, "Саша - Подожди!"), (.custom, "Саша | Подожди!")
        ] {
            let rule = SpeakerRule(format: format)
            precondition(rule.isValid)
            let data = try JSONEncoder().encode(rule)
            let restored = try JSONDecoder().decode(SpeakerRule.self, from: data)
            precondition(rule == restored)
            let preview = CharacterDialogue.parse(caption, speakerRule: restored)
            precondition(preview?.speakerLabel == "Саша" && preview?.text == "Подожди!" && preview?.caption == caption)

            let objective = "Найдите машину."
            let frame = caption + "\nу входа.\n" + objective
            var gate = SubtitleGate()
            _ = gate.readFrame(frame, highlightedObjective: objective, detectSpeakers: true, speakerRule: rule)
            let lines = gate.readFrame(frame, highlightedObjective: objective, detectSpeakers: true, speakerRule: rule).subtitles
            precondition(lines.map(\.text) == ["Подожди!\nу входа.", objective])
            precondition(lines.map(\.speakerLabel) == ["Саша", nil] && lines[1].isObjective)

            let upper = SubtitleTextSelector.Observation(text: caption,
                bounds: CGRect(x: 0.35, y: 0.7, width: 0.30, height: 0.10), inkFraction: 0.09)
            let size = CGSize(width: 960, height: 200)
            precondition(SubtitleTextSelector.recognize(from: [upper], frameSize: size, detectSpeakers: true,
                                                        speakerRule: rule)?.line.text == caption)
            precondition(SubtitleTextSelector.recognize(from: [upper], frameSize: size, speakerRule: rule) == nil)
        }
        let bracket = SpeakerRule(format: .brackets)
        for plain in ["Objective: Escape.", "[Music] Over here.", "[Mission] Find Jason.", "Walk [quietly] away.",
                      "[Speaking Spanish] Let's go.", "Jason: Over here.", "[Jason]"] {
            precondition(CharacterDialogue.parse(plain, speakerRule: bracket) == nil)
        }
        precondition(CharacterDialogue.parse("Turn left - then right.", speakerRule: .init(format: .colon)) == nil)
        precondition(CharacterDialogue.parse("Bae-Luxe – Let's go.", speakerRule: .init(format: .dash))?.speakerLabel == "Bae-Luxe")
        var aliases = SubtitleGate(characterProfile: "Generic", characterAliases: [.english: ["alex": "Sam"]])
        let first = "[Alex] Look around."
        _ = aliases.readFrame(first, detectSpeakers: true, speakerRule: bracket)
        let signed = aliases.readFrame(first, detectSpeakers: true, speakerRule: bracket).subtitles.first
        precondition(signed?.speakerLabel == "Sam" && signed?.detectedSpeakerLabel == "Alex")
        aliases.updateCharacterAliases([.english: ["alex": "Casey"]])
        precondition(aliases.readFrame(first, detectSpeakers: true, speakerRule: bracket).subtitles.isEmpty)
        let longer = first + "\nOver here!"
        _ = aliases.readFrame(longer, detectSpeakers: true, speakerRule: bracket)
        let continuation = aliases.readFrame(longer, detectSpeakers: true, speakerRule: bracket).subtitles.first
        precondition(continuation?.text == "Over here!" && continuation?.speakerLabel == "Casey")
        precondition(continuation?.detectedSpeakerLabel == "Alex")

        var custom = SpeakerRule(format: .custom, pattern: #"\{(?<speaker>[^}]+)\} (?<text>.+)"#)
        let example = "{Alex} I'm here."
        precondition(CharacterDialogue.parse(example, speakerRule: custom)?.speakerLabel == "Alex")
        precondition(CharacterDialogue.parse("Info " + example, speakerRule: custom) == nil)
        precondition(CharacterDialogue.parse("{Alex} " + String(repeating: "a", count: 520), speakerRule: custom) == nil)
        for invalid in ["(", "(?<speaker>.*)", "(?<text>.+)", #"\Q(?<speaker>.*?)\E(?<text>.+)"#,
                        String(repeating: ".", count: SpeakerRule.patternLimit + 1)] {
            custom.pattern = invalid
            precondition(!custom.isValid)
            let fallback = CharacterDialogue.rows(example, highlighted: nil, detectSpeakers: true, speakerRule: custom)
            precondition(fallback.first?.text == example && fallback.first?.speakerLabel == nil)
        }
        custom.pattern = #"(?<speaker>(a+)+)!(?<text>.+)"#
        let start = ContinuousClock.now
        precondition(CharacterDialogue.parse(String(repeating: "a", count: 300) + "?", speakerRule: custom) == nil)
        precondition(start.duration(to: .now) < .seconds(1))
        print("Speaker format previews, custom expressions, selector and gate passed.")
    }
}
