import Foundation

struct SubtitleGate {
    private var candidate = ""
    private var stableFrames = 0
    private var emptyFrames = 0
    private var lastSpoken = ""
    private var lastSpokenRows: Set<String> = []

    mutating func accept(_ text: String, isFresh: Bool = true) -> String? {
        let normalized = Self.normalized(text)

        guard !normalized.isEmpty else {
            // A timer tick with no new frame does not confirm that the subtitle disappeared.
            guard isFresh else { return nil }
            candidate = ""
            stableFrames = 0
            emptyFrames += 1
            if emptyFrames == 5 {
                lastSpoken = ""
                lastSpokenRows.removeAll()
            }
            return nil
        }

        emptyFrames = 0
        if candidate == normalized {
            stableFrames += 1
        } else {
            candidate = normalized
            stableFrames = 1
        }

        guard stableFrames >= 2, normalized != lastSpoken, !lastSpokenRows.contains(normalized) else { return nil }
        lastSpoken = normalized
        lastSpokenRows = Set(text.split(whereSeparator: \.isNewline).map { Self.normalized(String($0)) })
        return text
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "ё", with: "е").filter { $0.isLetter || $0.isNumber }
    }
}
