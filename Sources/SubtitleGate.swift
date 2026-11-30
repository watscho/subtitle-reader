import Foundation

struct SubtitleFrame: Sendable {
    // A missing observation (for example, a suspended capture) has unknown visibility.
    let hasDialogue: Bool?
    var subtitles: [SubtitleLine] = []
}

struct SubtitleGate {
    private struct Candidate {
        let key: String
        let line: SubtitleLine
        let confidence: Float
        let frames: Int
        var isObjective: Bool { line.isObjective }
    }

    private struct SpokenRow {
        let initial: String
        var latest: String
        var missedFrames = 0

        func matches(_ candidate: Candidate) -> Bool {
            let allowExtraEdit = candidate.confidence < 0.8
            return SubtitleGate.matchesSpoken(candidate.key, latest, allowExtraEdit: allowExtraEdit)
                || SubtitleGate.matchesSpoken(candidate.key, initial, allowExtraEdit: allowExtraEdit)
        }
    }

    private var previousRows: [Candidate] = []
    private var spokenRows: [SpokenRow] = []
    private var lastLanguage: AppLanguage?
    private var lastObjective: String?
    private static let leadingInterjection = #"^([аеёиоуыэюяaeiou])(?:[-‑]\p{L}){1,3}[-‑]\1[.!?,…\s]+(?=\p{L})"#

    mutating func readFrame(_ text: String, confidence: Float = 1, isFresh: Bool = true,
                            highlightedObjective: String? = nil) -> SubtitleFrame {
        guard isFresh else { return SubtitleFrame(hasDialogue: nil) }
        let rows = text.split(whereSeparator: \.isNewline).compactMap { row -> Candidate? in
            guard let line = SubtitleLine(text: String(row)) else { return nil }
            let key = Self.normalized(row)
            let highlighted = line.text == highlightedObjective
            let earlier = previousRows.filter { candidate in
                guard candidate.line.language == line.language else { return false }
                if highlighted || candidate.isObjective {
                    return Self.sameNumbers(candidate.key, key) && Self.similar(candidate.key, key, maximumEdits: 2)
                }
                return Self.similar(candidate.key, key)
            }.max { $0.frames < $1.frames }
            let frames = min(4, (earlier?.frames ?? 0) + 1)
            let better = earlier.flatMap { $0.confidence > confidence ? $0 : nil }
            var reading = better?.line ?? line
            reading.isObjective = highlighted || earlier?.isObjective == true
            return Candidate(key: key, line: reading, confidence: better?.confidence ?? confidence, frames: frames)
        }
        previousRows = rows
        let hasDialogue = rows.contains { row in
            !row.isObjective && !(lastObjective.map { Self.matchesObjective(row, $0) } ?? false)
        }
        let confirmed = rows.filter { row in
            let switchingLanguage = lastLanguage.map { $0 != row.line.language } ?? false
            let requiredFrames = switchingLanguage ? (row.confidence < 0.8 ? 4 : 3) : 2
            return row.frames >= requiredFrames
        }

        // A confirmed replacement can follow immediately, even without a blank frame.
        // When any spoken row remains visible, keep the others through brief OCR misses.
        for index in spokenRows.indices {
            if let row = rows.first(where: { spokenRows[index].matches($0) }) {
                spokenRows[index].latest = row.key
                spokenRows[index].missedFrames = 0
            } else {
                spokenRows[index].missedFrames += 1
            }
        }
        if rows.count == 1, !confirmed.isEmpty, !spokenRows.contains(where: { $0.missedFrames == 0 }) {
            spokenRows.removeAll()
        } else {
            spokenRows.removeAll { $0.missedFrames >= 5 }
        }

        var newRows: [SubtitleLine] = []
        for row in confirmed {
            if let lastObjective, Self.matchesObjective(row, lastObjective) { continue }
            let replacesObjective = row.isObjective && lastObjective != nil
            if row.isObjective {
                // An objective can survive pauses, menus and intervening dialogue.
                lastObjective = Self.normalized(row.line.text[...])
            }
            guard replacesObjective || !spokenRows.contains(where: { $0.matches(row) }) else { continue }
            spokenRows.append(SpokenRow(initial: Self.normalized(row.line.text[...]), latest: row.key))
            newRows.append(row.line)
        }
        if let first = newRows.first { lastLanguage = first.language }
        // Two dialogue rows can be one wrapped sentence. An objective is spoken separately.
        if newRows.count > 1, !newRows.contains(where: \.isObjective),
           let wrapped = SubtitleLine(text: newRows.map(\.text).joined(separator: "\n")) {
            newRows = [wrapped]
        }
        return SubtitleFrame(hasDialogue: hasDialogue, subtitles: newRows)
    }

    private static func normalized(_ text: Substring) -> String {
        text.lowercased().replacingOccurrences(of: Self.leadingInterjection, with: "", options: .regularExpression)
            .replacingOccurrences(of: "ё", with: "е").filter { $0.isLetter || $0.isNumber }
    }

    private static func matchesSpoken(_ current: String, _ spoken: String, allowExtraEdit: Bool) -> Bool {
        let length = current.count
        let missing = spoken.count - length
        // A long row may lose its final word at the edge of the OCR bounding box.
        if length >= 24, (1...6).contains(missing), spoken.hasPrefix(current) { return true }
        return similar(current, spoken, allowExtraEdit: allowExtraEdit)
    }

    private static func matchesObjective(_ row: Candidate, _ objective: String) -> Bool {
        guard sameNumbers(row.key, objective) else { return false }
        if similar(row.key, objective, maximumEdits: 2) { return true }
        // A partially recognized row can lose the target at either edge of the crop.
        let length = row.key.count
        guard !row.isObjective, length >= 18, length < objective.count, length * 3 >= objective.count * 2 else {
            return false
        }
        return similar(row.key, String(objective.prefix(length)), maximumEdits: 2)
            || similar(row.key, String(objective.suffix(length)), maximumEdits: 2)
    }

    private static func sameNumbers(_ lhs: String, _ rhs: String) -> Bool {
        lhs.filter(\.isNumber) == rhs.filter(\.isNumber)
    }

    private static func similar(_ lhs: String, _ rhs: String, allowExtraEdit: Bool = false,
                                maximumEdits: Int = 8) -> Bool {
        if lhs == rhs { return true }
        let shorter = min(lhs.count, rhs.count)
        let extraEdit = allowExtraEdit && shorter >= 12 ? 1 : 0
        let limit = min(maximumEdits, shorter / 6 + extraEdit)
        guard shorter >= 7, abs(lhs.count - rhs.count) <= limit else { return false }

        let right = Array(rhs)
        var previous = Array(0...right.count)
        var current = previous
        for (offset, left) in lhs.enumerated() {
            current[0] = offset + 1
            for (index, character) in right.enumerated() {
                let substitution = previous[index] + (left == character ? 0 : 1)
                current[index + 1] = min(previous[index + 1] + 1, current[index] + 1, substitution)
            }
            swap(&previous, &current)
        }
        return previous[right.count] <= limit
    }
}
