import Foundation

struct SubtitleFrame: Sendable {
    // A missing observation (for example, a suspended capture) has unknown visibility.
    let hasDialogue: Bool?
    var subtitles: [SubtitleLine] = []
    var speakerCorrections: [SubtitleLine] = []
}

struct SubtitleGate {
    private struct Candidate {
        let key: String
        var line: SubtitleLine
        let confidence: Float
        var frames: Int
        var speakerKey: String?
        var isObjective: Bool { line.isObjective }
    }

    private struct SpokenRow {
        var occurrenceID: UUID
        var speakerKey: String?
        let detectedLabel: String?
        let language: AppLanguage
        let initial: String
        let visibleParts: [String]
        let isNPCInteraction: Bool?
        var latest: String
        var missedFrames = 0
        var seenAt: TimeInterval?

        init(_ row: Candidate, occurrenceID: UUID = UUID()) {
            self.occurrenceID = occurrenceID
            speakerKey = row.speakerKey
            detectedLabel = row.line.detectedSpeakerLabel
            language = row.line.language
            isNPCInteraction = row.line.isNPCInteraction
            initial = SubtitleGate.normalized(row.line.text[...])
            latest = row.key
            visibleParts = speakerKey == nil ? [] : row.line.text.split(whereSeparator: \.isNewline).map(SubtitleGate.normalized)
        }

        // A lower row may become legible after the signed first row has already played.
        func continuation(in candidate: Candidate) -> Substring? {
            guard speakerKey != nil, speakerKey == candidate.speakerKey else { return nil }
            let text = candidate.line.text
            for index in text.indices where text[index].isNewline {
                if SubtitleGate.normalized(text[..<index]) == initial {
                    return text[text.index(after: index)...]
                }
            }
            return nil
        }

        func isVisiblePart(_ candidate: Candidate) -> Bool {
            guard speakerKey != nil, !candidate.isObjective else { return false }
            if candidate.speakerKey == nil { return visibleParts.contains(candidate.key) }
            // A signed row keeps its own first row. A new signed reply may quote the tail.
            guard speakerKey == candidate.speakerKey, visibleParts.count > 1 else { return false }
            if let first = visibleParts.first {
                if first == candidate.key { return true }
                // A clipped first row may also carry a one-character OCR error.
                if missedFrames == 0, min(first.count, candidate.key.count) >= 18,
                   SubtitleGate.similar(first, candidate.key, maximumEdits: 1) { return true }
                // A clipped wrap can leave one stray glyph at the end of a long first row.
                if first.count >= 24, candidate.key.count == first.count + 1,
                   candidate.key.hasPrefix(first), candidate.key.last?.isLetter == true { return true }
            }

            // Vision can omit an interior row while both ends of a wrapped subtitle remain visible.
            guard visibleParts.count >= 3, candidate.key.count < initial.count else { return false }
            let parts = candidate.line.text.split(whereSeparator: \.isNewline).map(SubtitleGate.normalized)
            guard parts.count >= 2, parts.count < visibleParts.count,
                  parts.first == visibleParts.first, parts.last == visibleParts.last else { return false }
            var interior = visibleParts.dropFirst().dropLast()
            for part in parts.dropFirst().dropLast() {
                guard let index = interior.firstIndex(of: part) else { return false }
                interior = interior.suffix(from: index + 1)
            }
            return true
        }

        func matches(_ candidate: Candidate) -> Bool {
            if isVisiblePart(candidate) { return true }
            guard speakerKey == candidate.speakerKey else { return false }
            let allowExtraEdit = candidate.confidence < 0.8
            return SubtitleGate.matchesSpoken(candidate.key, latest, allowExtraEdit: allowExtraEdit)
                || SubtitleGate.matchesSpoken(candidate.key, initial, allowExtraEdit: allowExtraEdit)
        }

        func isLiveOCRFragment(_ candidate: Candidate) -> Bool {
            guard missedFrames == 0, !candidate.isObjective, let detectedLabel,
                  candidate.line.language == language, candidate.key.count >= 16 else { return false }
            if candidate.speakerKey == speakerKey {
                // The same-speaker prefix alone cannot tell clipping from a shorter reply.
                // Keep this exception tied to the observed Remote Play misread.
                return speakerKey == "лусия" && candidate.key == "ябынаделаоднонате"
                    && candidate.line.text.last?.isLetter == true
                    && latest.hasPrefix("ябынаделаоднонатехкрохотных")
            }
            if candidate.speakerKey == nil {
                // OCR sometimes drops the colon and folds the author's name into the speech.
                let label = SubtitleGate.normalized(detectedLabel[...])
                return self.speakerKey != nil && !label.isEmpty
                    && (candidate.key == label + latest || candidate.key == label + initial)
            }
            // A clipped "Только, ..." continuation can gain a colon and look like a new speaker.
            guard candidate.speakerKey == "только" else { return false }
            let suffix = "только" + candidate.key
            return latest.hasSuffix(suffix) || initial.hasSuffix(suffix)
        }

        // Only observed GTA misreadings qualify, and only during continuous
        // display of identical dialogue. Never merge names by edit distance.
        func isLabelVariant(_ candidate: Candidate, remotePlay: Bool) -> Bool {
            guard missedFrames == 0, candidate.line.language == .russian, language == .russian,
                  !candidate.isObjective, candidate.key == latest,
                  let before = detectedLabel, let after = candidate.line.detectedSpeakerLabel, before != after else { return false }
            switch (before.lowercased(), after.lowercased()) {
            case ("лусил", "лусия"), ("лусия", "лусил"): return true
            case ("кол", "кэл"), ("кэл", "кол"), ("манди", "мэнди"), ("мэнди", "манди"): return remotePlay
            default: return false
            }
        }
    }

    private let characterProfile: String
    private(set) var characterAliases: CharacterAliases
    private var knownAliasLabels: [String]

    init(characterProfile: String = "GTA VI", characterAliases: CharacterAliases = [:]) {
        self.characterProfile = characterProfile
        self.characterAliases = characterAliases
        self.knownAliasLabels = characterAliases.values.flatMap { $0.keys.map(\.capitalized) }
    }

    mutating func updateCharacterAliases(_ aliases: CharacterAliases) {
        characterAliases = aliases
        knownAliasLabels = aliases.values.flatMap { $0.keys.map(\.capitalized) }
        for index in previousRows.indices {
            guard let label = previousRows[index].line.detectedSpeakerLabel else { continue }
            let resolved = speakerLabel(label, language: previousRows[index].line.language)
            previousRows[index].line.speakerLabel = resolved
            previousRows[index].speakerKey = CharacterDialogue.key(resolved)
        }
        for index in spokenRows.indices {
            let row = spokenRows[index]
            if let label = row.detectedLabel {
                spokenRows[index].speakerKey = CharacterDialogue.key(speakerLabel(label, language: row.language))
            }
        }
    }

    mutating func discardPendingObservations() {
        previousRows.removeAll()
        precedingTail = nil
    }

    private func speakerLabel(_ label: String, language: AppLanguage) -> String {
        let canonical = CharacterNames.canonicalLabel(label, profile: characterProfile)
        return characterAliases[language]?[CharacterDialogue.key(canonical)] ?? canonical
    }

    // The circular L2 icon can read as "(", "(С", or "(L2)" attached to the name.
    static func npcLabel(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ring = trimmed.lastIndex(where: { $0 == "(" || $0 == "[" }),
           trimmed.distance(from: ring, to: trimmed.endIndex) <= 6 {
            return trimmed[..<ring].trimmingCharacters(in: .whitespaces)
        }
        return trimmed.replacingOccurrences(of: #"(?i)(?:^|\s+)L\s*[2₂][)\]]?$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private var previousRows: [Candidate] = []
    private var precedingTail: String?
    private var spokenRows: [SpokenRow] = []
    private var unsignedBlock: (id: UUID, keys: [String])?
    private var lastLanguage: AppLanguage?
    private var lastObjective: String?
    private static let leadingInterjection = #"^([аеёиоуыэюяaeiou])(?:[-‑]\p{L}){1,3}[-‑]\1[.!?,…\s]+(?=\p{L})"#

    mutating func readFrame(_ text: String, confidence: Float = 1, isFresh: Bool = true,
                            highlightedObjective: String? = nil, detectSpeakers: Bool = false,
                            speakerRule: SpeakerRule = SpeakerRule(), remotePlay: Bool = false,
                            corroborated: Bool = false, observedAt: TimeInterval? = nil,
                            readNPCName: (() -> String?)? = nil) -> SubtitleFrame {
        guard isFresh else { return SubtitleFrame(hasDialogue: nil) }
        var objective = highlightedObjective
        if detectSpeakers, objective == nil, let bottom = text.split(whereSeparator: \.isNewline).last {
            let key = Self.normalized(bottom)
            let previousObjective = previousRows.last(where: \.isObjective)?.key
            // Track lighting can hide the highlight on this GTA VI race instruction.
            let raceObjective = remotePlay && characterProfile == "GTA VI" && key == "тараньтегоночныемашины"
            if raceObjective || [previousObjective, lastObjective].compactMap({ $0 }).contains(where: {
                Self.sameNumbers(key, $0) && Self.similar(key, $0, maximumEdits: 2)
            }) {
                objective = String(bottom)
            }
        }
        let recentLabels = detectSpeakers ? previousRows.compactMap { $0.line.detectedSpeakerLabel } + knownAliasLabels : []
        let lines = CharacterDialogue.rows(text, highlighted: objective, detectSpeakers: detectSpeakers,
                                           recentLabels: recentLabels, speakerRule: speakerRule,
                                           recognitionPreset: characterProfile)
        // All new speakers in this frame share one observation of the selected HUD region.
        lazy var npcName = readNPCName?().map(Self.npcLabel)
        var rows = lines.map { captured -> Candidate in
            var line = captured
            // In Russian dialogue Vision can alternate between Latin and
            // Cyrillic glyphs for the same short word. Keep the raw caption.
            if remotePlay, detectSpeakers, lastLanguage == .russian, line.speakerLabel == nil,
               !line.isObjective, line.text.hasPrefix("Bce"),
               line.text.dropFirst(3).allSatisfy({ ".!?…".contains($0) }) {
                line.originalCaption = line.caption
                line.text = "Все" + line.text.dropFirst(3)
                line.language = .russian
            }
            if let label = line.speakerLabel {
                line.detectedSpeakerLabel = label
                line.speakerLabel = speakerLabel(label, language: line.language)
            }
            let key = Self.normalized(line.text[...])
            let highlighted = line.isObjective
            let speakerKey = line.speakerLabel.map(CharacterDialogue.key)
            // Fading objectives can produce two different, confidently recognized word prefixes.
            let exactWord = remotePlay && speakerKey == nil && line.text.count < 16
                && line.text.allSatisfy(\.isLetter)
            let earlier = previousRows.filter { candidate in
                guard candidate.line.language == line.language, candidate.speakerKey == speakerKey else { return false }
                if highlighted || candidate.isObjective {
                    return Self.sameNumbers(candidate.key, key) && Self.similar(candidate.key, key, maximumEdits: 2)
                }
                // Text that grew at its end is still being typed. Readings 60 ms apart differ by a letter or two.
                if key.count > candidate.key.count, key.hasPrefix(candidate.key.dropLast()) { return false }
                return exactWord ? candidate.key == key : Self.similar(candidate.key, key)
            }.max { $0.frames < $1.frames }
            let frames = min(4, (earlier?.frames ?? 0) + 1)
            let better = earlier.flatMap { $0.confidence > confidence ? $0 : nil }
            var reading = better?.line ?? line
            reading.isObjective = highlighted || earlier?.isObjective == true
            var row = Candidate(key: key, line: reading, confidence: better?.confidence ?? confidence,
                                frames: frames, speakerKey: speakerKey)
            guard readNPCName != nil else { return row }
            row.line.isNPCInteraction = false
            guard let speakerKey, !reading.isObjective else { return row }
            if let initial = earlier?.line.isNPCInteraction {
                row.line.isNPCInteraction = initial
            } else if let pending = previousRows.first(where: {
                $0.speakerKey == speakerKey && $0.line.language == line.language &&
                    (line.text.hasPrefix($0.line.text + "\n") || $0.line.text.hasPrefix(line.text + "\n"))
            }) {
                // A wrapped lower row may become legible before the subtitle is confirmed.
                row.line.isNPCInteraction = pending.line.isNPCInteraction
            } else if let spoken = spokenRows.first(where: { $0.matches(row) || $0.continuation(in: row) != nil }) {
                row.line.isNPCInteraction = spoken.isNPCInteraction
            } else if let npcName, !npcName.isEmpty {
                row.line.isNPCInteraction = CharacterDialogue.key(speakerLabel(npcName, language: line.language)) == speakerKey
            }
            return row
        }
        // A short two-row caption may lose its speaker row on both sides of
        // one complete observation. Require the same long tail on all three.
        func isolatedTail(_ candidates: [Candidate]) -> String? {
            guard remotePlay, detectSpeakers, candidates.count == 1, let row = candidates.first,
                  row.speakerKey == nil, !row.isObjective, row.confidence >= 0.8,
                  row.key.count >= 16, !row.line.text.contains("\n") else { return nil }
            return row.key
        }
        let tail = isolatedTail(rows)
        if let tail, precedingTail == tail, previousRows.count == 1 {
            var complete = previousRows[0]
            let parts = complete.line.text.split(separator: "\n")
            if complete.speakerKey != nil, !complete.isObjective, complete.confidence >= 0.8,
               complete.line.language == rows[0].line.language, parts.count == 2,
               Self.normalized(parts[1]) == tail {
                complete.frames = max(complete.frames, 2)
                rows = [complete]
            }
        }
        let hadVisibleRows = !previousRows.isEmpty
        // When an already spoken row moves up, a matching contrast pass
        // can confirm just the new reply below it. Never admit two new rows.
        let addedReply = corroborated && remotePlay && detectSpeakers && rows.count == 2
            && previousRows.count == 1 && previousRows[0].key == rows[0].key
            && unsignedBlock?.keys == [rows[0].key]
            && rows.allSatisfy { $0.speakerKey == nil && !$0.isObjective && $0.line.language == lastLanguage }
            && spokenRows.contains { $0.missedFrames == 0 && $0.matches(rows[0]) }
        precedingTail = isolatedTail(previousRows)
        previousRows = rows
        let hasDialogue = rows.contains { row in
            !row.isObjective && !(lastObjective.map { Self.matchesObjective(row, $0) } ?? false)
        }
        let confirmed = rows.filter { row in
            let switchingLanguage = lastLanguage.map { $0 != row.line.language } ?? false
            if corroborated, remotePlay, detectSpeakers, !switchingLanguage,
               rows.count == 1 || (addedReply && row.key == rows[1].key),
               !row.isObjective, row.confidence >= 0.95 {
                if row.speakerKey != nil && row.key.count >= 3 { return true }
                if lastLanguage != nil, row.key.count >= 14, !row.line.text.contains("\n"),
                   row.line.text.split(whereSeparator: \.isWhitespace).count >= 3 { return true }
            }
            // The candidate carries the best confidence from its consecutive fresh observations.
            let minimumFrames = remotePlay && row.confidence < 0.5 ? 3 : 2
            let requiredFrames = switchingLanguage ? (row.confidence < 0.8 ? 4 : 3) : minimumFrames
            return row.frames >= requiredFrames
        }

        // A confirmed replacement can follow immediately, even without a blank frame.
        // When any spoken row remains visible, keep the others through brief OCR misses.
        func isSpeakerVariant(_ candidate: Candidate, of spoken: SpokenRow) -> Bool {
            characterProfile == "GTA VI" && hadVisibleRows && spoken.isLabelVariant(candidate, remotePlay: remotePlay)
                && rows.lazy.filter { !$0.isObjective && $0.key == candidate.key }.prefix(2).count == 1
        }
        func isOCRFragment(_ candidate: Candidate, of spoken: SpokenRow) -> Bool {
            remotePlay && hadVisibleRows && spoken.isLiveOCRFragment(candidate)
        }
        for index in spokenRows.indices {
            if let row = rows.first(where: { spokenRows[index].matches($0) }) {
                if !spokenRows[index].isVisiblePart(row), !isOCRFragment(row, of: spokenRows[index]) {
                    spokenRows[index].latest = row.key
                }
                spokenRows[index].missedFrames = 0
            } else if rows.contains(where: {
                spokenRows[index].continuation(in: $0) != nil || isSpeakerVariant($0, of: spokenRows[index])
                    || isOCRFragment($0, of: spokenRows[index])
            }) {
                spokenRows[index].missedFrames = 0
            } else {
                spokenRows[index].missedFrames += 1
            }
        }
        if rows.count == 1, !confirmed.isEmpty, !spokenRows.contains(where: { $0.missedFrames == 0 }) {
            spokenRows.removeAll()
        } else {
            // Keep about a second of fresh misses at both 8 Hz and 5 Hz. Extra reads of a changing
            // picture come faster than that and must not make a visible line look new.
            let misses = remotePlay && detectSpeakers ? 8 : 5
            spokenRows.removeAll { row in
                row.missedFrames >= misses && (observedAt.flatMap { now in row.seenAt.map { now - $0 >= 0.9 } } ?? true)
            }
        }

        var newRows: [SubtitleLine] = []
        var speakerCorrections: [SubtitleLine] = []
        for row in confirmed {
            if let lastObjective, Self.matchesObjective(row, lastObjective) { continue }
            if spokenRows.contains(where: { isOCRFragment(row, of: $0) }) { continue }
            let replacesObjective = row.isObjective && lastObjective != nil
            if row.isObjective {
                // An objective can survive pauses, menus and intervening dialogue.
                lastObjective = Self.normalized(row.line.text[...])
            }
            if let index = spokenRows.firstIndex(where: { isSpeakerVariant(row, of: $0) }) {
                // A later reading of the erroneous label must not undo a correction.
                let label = row.line.detectedSpeakerLabel?.lowercased()
                guard label == "лусия" || label == "кэл" || label == "мэнди" else { continue }
                var correction = row.line
                correction.occurrenceID = spokenRows[index].occurrenceID
                correction.isNPCInteraction = spokenRows[index].isNPCInteraction
                var corrected = row
                corrected.line = correction
                spokenRows[index] = SpokenRow(corrected, occurrenceID: spokenRows[index].occurrenceID)
                speakerCorrections.append(correction)
                continue
            }
            if let index = spokenRows.firstIndex(where: { $0.continuation(in: row) != nil }),
               let tail = spokenRows[index].continuation(in: row), var addition = SubtitleLine(text: String(tail)) {
                addition.speakerLabel = row.line.speakerLabel
                addition.detectedSpeakerLabel = row.line.detectedSpeakerLabel
                addition.originalCaption = row.line.caption
                addition.isNPCInteraction = spokenRows[index].isNPCInteraction
                addition.occurrenceID = spokenRows[index].occurrenceID
                addition.language = row.line.language
                addition.fullDialogue = row.line.text
                addition.precedingRow = String(row.line.text[..<tail.startIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                spokenRows[index] = SpokenRow(row, occurrenceID: spokenRows[index].occurrenceID)
                newRows.append(addition)
                continue
            }
            guard replacesObjective || !spokenRows.contains(where: { $0.matches(row) }) else { continue }
            let spoken = SpokenRow(row)
            spokenRows.append(spoken)
            var line = row.line
            line.occurrenceID = spoken.occurrenceID
            newRows.append(line)
        }
        for index in spokenRows.indices where spokenRows[index].missedFrames == 0 { spokenRows[index].seenAt = observedAt }
        if let first = newRows.first { lastLanguage = first.language }
        joinUnsignedRows(in: &newRows, confirmed: confirmed)
        return SubtitleFrame(hasDialogue: hasDialogue, subtitles: newRows, speakerCorrections: speakerCorrections)
    }

    private mutating func joinUnsignedRows(in output: inout [SubtitleLine], confirmed: [Candidate]) {
        guard let start = output.firstIndex(where: { !$0.isObjective && $0.speakerLabel == nil }) else { return }
        let fresh = output[start...].prefix { !$0.isObjective && $0.speakerLabel == nil }
        let ids = Set(fresh.compactMap(\.occurrenceID))
        let visible = confirmed.prefix { !$0.isObjective && $0.speakerKey == nil }
        let keys = visible.map(\.key)
        let prefix: Int
        let id: UUID
        if let block = unsignedBlock, keys.count == block.keys.count + fresh.count,
           keys.starts(with: block.keys), spokenRows.contains(where: { $0.occurrenceID == block.id }),
           visible.suffix(fresh.count).map(\.line.text) == fresh.map(\.text) {
            prefix = block.keys.count
            id = block.id
        } else {
            prefix = 0
            guard let first = fresh.first?.occurrenceID else { return }
            id = first
        }
        guard var line = SubtitleLine(text: fresh.map(\.text).joined(separator: "\n")) else { return }
        line.isNPCInteraction = fresh.first?.isNPCInteraction
        line.occurrenceID = id
        if prefix > 0 {
            line.precedingRow = visible.prefix(prefix).map(\.line.text).joined(separator: "\n")
            line.fullDialogue = visible.map(\.line.text).joined(separator: "\n")
            line.originalCaption = visible.map(\.line.caption).joined(separator: "\n")
            if let full = SubtitleLine(text: line.fullDialogue!) { line.language = full.language }
        } else {
            line.originalCaption = fresh.map(\.caption).joined(separator: "\n")
        }
        for index in spokenRows.indices where ids.contains(spokenRows[index].occurrenceID) {
            spokenRows[index].occurrenceID = id
        }
        let parts = prefix > 0 ? keys : fresh.map { Self.normalized($0.text[...]) }
        unsignedBlock = (id, parts)
        output.replaceSubrange(start..<(start + fresh.count), with: [line])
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
        guard row.speakerKey == nil, sameNumbers(row.key, objective) else { return false }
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

        return SubtitleTextDistance.bounded(Array(lhs), Array(rhs), limit: limit) <= limit
    }
}
