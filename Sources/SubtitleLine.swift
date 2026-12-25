import Foundation

struct SubtitleLine: Equatable, Sendable {
    var text: String
    var language: AppLanguage
    var isObjective: Bool
    var previousDialogue: String?
    var speakerLabel: String?
    var detectedSpeakerLabel: String?
    var originalCaption: String?
    var characterProfile: String?
    // The gate emits only the newly visible tail for speech but history owns the whole caption.
    var occurrenceID: UUID?
    var fullDialogue: String?
    // The complete corrected history text can differ from the spoken continuation.
    var catalogueText: String?
    // Where the preceding lines place this one, the most likely scene first. Empty when they give no hint.
    var scenes: [String] = []
    var precedingRow: String?
    // nil when NPC name matching is inactive. The value travels with queued speech.
    var isNPCInteraction: Bool?
    var caption: String { originalCaption ?? text }

    // Queue items compare their visible and spoken contents. A fresh appearance has a separate history ID.
    static func == (left: Self, right: Self) -> Bool {
        left.text == right.text && left.language == right.language && left.isObjective == right.isObjective
            && left.previousDialogue == right.previousDialogue && left.speakerLabel == right.speakerLabel
            && left.detectedSpeakerLabel == right.detectedSpeakerLabel && left.caption == right.caption
            && left.characterProfile == right.characterProfile && left.isNPCInteraction == right.isNPCInteraction
    }

    // Vision can read the last э of a drawn-out hesitation as 9 on Remote Play frames.
    private static let misreadHesitation = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_‐‑-])([Ээ][‐‑-]([Ээ])[‐‑-])9(?=\.{3}|…)"#
    )

    static func correctingOCR(_ text: String) -> String {
        guard text.contains("9") else { return text }
        return misreadHesitation.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                          withTemplate: "$1$2")
    }

    init?(text: String, isObjective: Bool = false) {
        var english = 0
        var russian = 0
        var first: AppLanguage?
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 65...90, 97...122:
                english += 1
                first = first ?? .english
            case 0x0410...0x044F, 0x0401, 0x0451:
                russian += 1
                first = first ?? .russian
            default:
                continue
            }
        }
        guard let first else { return nil }
        self.text = Self.correctingOCR(text)
        if self.text != text { originalCaption = text }
        self.isObjective = isObjective
        language = english == russian ? first : (english > russian ? .english : .russian)
    }
}

/// Levenshtein distance, returning one past the limit for more distant readings.
enum SubtitleTextDistance {
    static func bounded(_ left: [Character], _ right: [Character], limit: Int) -> Int {
        let outside = limit + 1
        guard abs(left.count - right.count) <= limit else { return outside }
        guard !left.isEmpty, !right.isEmpty else { return max(left.count, right.count) }

        var previous = Array(0...right.count)
        var current = [Int](repeating: outside, count: right.count + 1)
        for i in 1...left.count {
            let start = max(1, i - limit)
            let end = min(right.count, i + limit)
            current[start - 1] = start == 1 ? i : outside
            var best = current[start - 1]
            for j in start...end {
                let substitution = previous[j - 1] + (left[i - 1] == right[j - 1] ? 0 : 1)
                current[j] = min(previous[j] + 1, current[j - 1] + 1, substitution)
                best = min(best, current[j])
            }
            guard best <= limit else { return outside }
            if end < right.count { current[end + 1] = outside }
            swap(&previous, &current)
        }
        return min(previous[right.count], outside)
    }
}

// Associate each subtitle with its on-screen predecessor before playback can fall behind.
struct SubtitleScene {
    private var previous: (text: String, time: Double, speaker: String?)?

    mutating func observe(_ line: SubtitleLine, at time: Double) -> SubtitleLine {
        guard !line.isObjective, line.language == .russian else {
            previous = nil
            return line
        }
        var current = line
        let speaker = line.speakerLabel?.lowercased()
        if let previous, previous.speaker == speaker, (0...4).contains(time - previous.time) {
            current.previousDialogue = previous.text
        }
        previous = (line.text, time, speaker)
        return current
    }
}
