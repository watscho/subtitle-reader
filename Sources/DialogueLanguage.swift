import Foundation

/// Follows the language of the subtitles. In a Russian dialogue, a shop sign or a misread word in Latin letters
/// would otherwise go to the English voice and hold up the replies behind it.
struct DialogueLanguage {
    enum Reading { case asDetected, russian, stray }

    private static let memory: TimeInterval = 120
    private var russianLines = 0
    private var russianSeenAt = 0.0
    private var englishSentences = 0

    /// The game text can contain Russian subtitles written in Latin letters, such as "Puta..." or a song.
    mutating func read(_ line: SubtitleLine, at time: TimeInterval, isRussianGameText: () -> Bool) -> Reading {
        if line.language == .russian {
            noteRussian(at: time)
            return .asDetected
        }
        guard russianLines >= 3, time - russianSeenAt <= Self.memory else {
            russianLines = 0
            return .asDetected
        }
        // A foreign name can outweigh the Russian words around it.
        if line.caption.unicodeScalars.contains(where: { (0x0410...0x044F).contains($0.value) || $0.value == 0x0401 || $0.value == 0x0451 })
            || Self.cyrillicHesitation(line.text) != nil || isRussianGameText() {
            noteRussian(at: time)
            return .russian
        }
        // Two sentences in a row, or a named speaker, mean that the subtitles have changed to English.
        if Self.isSentence(line.text) { englishSentences += 1 }
        guard line.speakerLabel != nil || englishSentences >= 2 else { return .stray }
        self = Self()
        return .asDetected
    }

    private static let lookalikes = Dictionary(uniqueKeysWithValues: zip("ABCEHKMOPTXaceopxy", "АВСЕНКМОРТХасеорху"))

    /// Vision can read a drawn-out "А-а-а!" entirely in Latin letters of the same shape.
    static func cyrillicHesitation(_ text: String) -> String? {
        let start = text.drop { !$0.isLetter }
        let parts = start.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 1, parts[1].prefix(1).lowercased() == parts[0].lowercased(),
              start.allSatisfy({ !$0.isLetter || lookalikes[$0] != nil }) else { return nil }
        return String(text.map { lookalikes[$0] ?? $0 })
    }

    private mutating func noteRussian(at time: TimeInterval) {
        russianLines += 1
        russianSeenAt = time
        englishSentences = 0
    }

    // Signs and misread letters are mostly capitals or fragments.
    private static func isSentence(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).count { $0.count(where: \.isLowercase) >= 2 } >= 3
    }
}
