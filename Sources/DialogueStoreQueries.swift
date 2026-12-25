import Foundation

enum DialogueHistorySpeaker: Hashable {
    case character(String)
    case unknown
}

enum DialogueAudioFilter: CaseIterable {
    case all, withAudio, withoutAudio

    func title(in ui: AppLanguage) -> String {
        switch self {
        case .all: ui.text("All", "Все")
        case .withAudio: ui.text("With audio", "С аудио")
        case .withoutAudio: ui.text("Without audio", "Без аудио")
        }
    }
}

/// Keep the languages of off-page selections available without loading subtitle text.
struct CatalogueLineSelection: Sendable {
    private var groups: [AppLanguage: Set<Int64>] = [:]

    var languages: Set<AppLanguage> { Set(groups.keys.filter { groups[$0]?.isEmpty == false }) }
    var count: Int { groups.values.reduce(0) { $0 + $1.count } }
    var singleID: Int64? { count == 1 ? groups.values.lazy.compactMap(\.first).first : nil }
    var ids: Set<Int64> { groups.values.reduce(into: Set<Int64>()) { $0.formUnion($1) } }

    func contains(_ phrase: DialoguePhrase) -> Bool {
        groups[phrase.language]?.contains(phrase.id) == true
    }

    mutating func set(_ selected: Bool, id: Int64, language: AppLanguage) {
        if selected { groups[language, default: []].insert(id) }
        else { groups[language]?.remove(id) }
    }

    mutating func formIntersection(_ other: Self) {
        for language in AppLanguage.allCases {
            groups[language]?.formIntersection(other.groups[language] ?? [])
        }
    }
}

extension DialogueStore {
    static let catalogueVisible = "NOT EXISTS(SELECT 1 FROM catalogue_state c WHERE c.phrase=p.id AND c.visible=0)"
    func importedCharacterIDs(language: AppLanguage? = nil) throws -> Set<String> {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let scope = language == nil ? "" : " AND language=?"
        let args = Self.overlayValues + (language.map { [.text($0.rawValue)] } ?? [])
        return try Set(db.query("""
            SELECT DISTINCT speaker FROM source_rows WHERE speaker IS NOT NULL AND source NOT IN (\(Self.overlayParameters))\(scope)
            """, args) { $0.string(0) })
    }

    private static func page(_ limit: Int, _ offset: Int) -> [DialogueSQLValue] {
        [.integer(Int64(min(max(0, limit), 1000))), .integer(Int64(max(0, offset)))]
    }

    private static func readLanguage(_ row: DialogueStatement, _ column: Int32) throws -> AppLanguage {
        guard let language = AppLanguage(rawValue: row.string(column)) else { throw DialogueDatabaseError("Invalid dialogue language") }
        return language
    }

    private static func readID(_ row: DialogueStatement, _ column: Int32) throws -> UUID {
        guard let id = UUID(uuidString: row.string(column)) else { throw DialogueDatabaseError("Invalid dialogue identifier") }
        return id
    }

    private static func cataloguePredicate(search: String, characterID: String?, audio: DialogueAudioFilter) -> (String, [DialogueSQLValue]) {
        var filters = [Self.catalogueVisible]
        var values = [DialogueSQLValue]()
        if audio != .all {
            // Begin with the much smaller audio index and use each phrase's unique language/text lookup.
            filters.append("""
                p.id \(audio == .withAudio ? "IN" : "NOT IN") (SELECT a.id FROM cached_tracks t CROSS JOIN phrases a
                         WHERE a.language=t.language AND a.text=t.catalogue_text)
                """)
        }
        if let characterID {
            filters.append("p.id IN (SELECT phrase FROM speaker_links WHERE speaker=?)")
            values.append(.text(characterID))
        }
        let search = Self.phraseKey(search)
        if !search.isEmpty {
            filters.append("(instr(p.norm,?)>0 OR EXISTS(SELECT 1 FROM source_rows s WHERE s.phrase=p.id AND instr(lower(s.row_id),?)>0))")
            values.append(contentsOf: [.text(search), .text(search)])
        }
        return ("WHERE " + filters.joined(separator: " AND "), values)
    }

    /// Keep even a full imported catalogue selection lightweight. Resolve text and voices when a batch starts.
    func catalogueSelection(search: String, characterID: String?, audio: DialogueAudioFilter) throws -> CatalogueLineSelection {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let (predicate, values) = Self.cataloguePredicate(search: search, characterID: characterID, audio: audio)
        let statement = try db.prepare("SELECT p.id,p.language FROM phrases p " + predicate)
        try statement.bind(values)
        var result = CatalogueLineSelection()
        var scanned = 0
        while try statement.next() {
            if scanned.isMultiple(of: 1024) { try Task.checkCancellation() }
            result.set(true, id: statement.integer(0), language: try Self.readLanguage(statement, 1))
            scanned += 1
        }
        return result
    }

    /// Fetch only visible selected lines, in ID order. A shared line uses the explicitly selected character.
    func catalogueAudioPhrases(ids: ArraySlice<Int64>, characterID: String?) throws -> [DialoguePhrase] {
        guard !ids.isEmpty else { return [] }
        let db = try DialogueDatabase(file.path, readOnly: true)
        let speaker = characterID == nil
            ? "(SELECT CASE WHEN min(speaker)=max(speaker) THEN min(speaker) END FROM speaker_links WHERE phrase=p.id)"
            : "?"
        let link = characterID == nil ? "" : " AND EXISTS(SELECT 1 FROM speaker_links WHERE phrase=p.id AND speaker=?)"
        return try db.transaction(write: false) {
            var phrases: [DialoguePhrase] = []
            for start in stride(from: ids.startIndex, to: ids.endIndex, by: 400) {
                let batch = ids[start..<min(start + 400, ids.endIndex)]
                let slots = Array(repeating: "?", count: batch.count).joined(separator: ",")
                let character = characterID.map { [DialogueSQLValue.text($0)] } ?? []
                let sql = "SELECT p.id,p.language,p.text, " + speaker + " FROM phrases p WHERE p.id IN (" + slots +
                    ") AND " + Self.catalogueVisible + link + " ORDER BY p.id"
                phrases += try db.query(sql, character + batch.map(DialogueSQLValue.integer) + character) { row in
                    let cast = row.optional(3).map { [DialogueSpeakerCount(characterID: $0, count: 0, imported: false, manual: false)] } ?? []
                    return DialoguePhrase(id: row.integer(0), language: try Self.readLanguage(row, 1), text: row.string(2),
                                          speakers: cast, sources: [])
                }
            }
            return phrases
        }
    }

    func catalog(search: String = "", characterID: String? = nil, limit: Int = 100, offset: Int = 0,
                 audio: DialogueAudioFilter = .all) throws -> [DialoguePhrase] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let (predicate, values) = Self.cataloguePredicate(search: search, characterID: characterID, audio: audio)
        return try db.transaction(write: false) {
            let speakers = try db.prepare("""
                SELECT speaker,sum(seen),max(imported),max(manual) FROM speaker_links
                WHERE phrase=? GROUP BY speaker ORDER BY sum(seen) DESC,speaker
                """)
            let sources = try db.prepare("SELECT source,row_id,category,raw_speaker FROM source_rows WHERE phrase=? ORDER BY source,row_id")
            return try db.query("SELECT id,language,text FROM phrases p \(predicate) ORDER BY id LIMIT ? OFFSET ?", values + Self.page(limit, offset)) { row in
                let id = row.integer(0)
                try speakers.bind([.integer(id)])
                var counts: [DialogueSpeakerCount] = []
                while try speakers.next() {
                    counts.append(DialogueSpeakerCount(characterID: speakers.string(0), count: Int(speakers.integer(1)),
                                                       imported: speakers.integer(2) != 0, manual: speakers.integer(3) != 0))
                }
                try sources.bind([.integer(id)])
                var refs: [DialogueSourceRow] = []
                while try sources.next() {
                    refs.append(DialogueSourceRow(source: sources.string(0), rowID: sources.string(1),
                                                  category: sources.optional(2), rawSpeaker: sources.optional(3)))
                }
                return DialoguePhrase(id: id, language: try Self.readLanguage(row, 1), text: row.string(2), speakers: counts, sources: refs)
            }
        }
    }

    func preparationPhrases(characterID: String) throws -> [(text: String, language: AppLanguage)] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("""
            SELECT text,language FROM phrases p WHERE id IN (SELECT phrase FROM speaker_links WHERE speaker=?)
            AND \(Self.catalogueVisible) ORDER BY id
            """, [.text(characterID)]) { ($0.string(0), try Self.readLanguage($0, 1)) }
    }

    func characterCounts() throws -> [String: DialogueCharacterCount] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let rows = try db.query("""
            SELECT l.speaker,count(DISTINCT CASE WHEN c.visible=0 THEN NULL ELSE l.phrase END),sum(l.seen)
            FROM speaker_links l LEFT JOIN catalogue_state c ON c.phrase=l.phrase GROUP BY l.speaker
            """) {
            ($0.string(0), DialogueCharacterCount(phrases: Int($0.integer(1)), occurrences: Int($0.integer(2))))
        }
        return Dictionary(uniqueKeysWithValues: rows)
    }

    func sessions(limit: Int = 100, offset: Int = 0) throws -> [DialogueSession] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("SELECT session,min(time),count(*) FROM events GROUP BY session ORDER BY min(time) DESC,session LIMIT ? OFFSET ?",
                            Self.page(limit, offset)) { row in
            DialogueSession(id: try Self.readID(row, 0), date: Date(timeIntervalSince1970: row.double(1)), count: Int(row.integer(2)))
        }
    }

    /// Includes history-only lines. One surviving event per text is enough to reconcile its shared recordings.
    func sessionAudioPhrases(session: UUID, afterID: Int64, limit: Int) throws -> [DialoguePhrase] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("""
            SELECT p.id,p.language,p.text,h.entry FROM (
                SELECT phrase,min(id) AS entry FROM events WHERE session=? AND phrase>?
                GROUP BY phrase ORDER BY phrase LIMIT ?
            ) h JOIN phrases p ON p.id=h.phrase ORDER BY h.phrase
            """, [.text(session.uuidString), .integer(afterID), .integer(Int64(limit))]) {
                DialoguePhrase(id: $0.integer(0), language: try Self.readLanguage($0, 1), text: $0.string(2),
                               speakers: [], sources: [], historyEntryID: try Self.readID($0, 3))
            }
    }

    func historySpeakers(sessionID: UUID) throws -> [(speaker: DialogueHistorySpeaker, rawLabel: String?)] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("""
            SELECT speaker,min(nullif(raw_speaker,'')) FROM events WHERE session=? GROUP BY speaker
            """, [.text(sessionID.uuidString)]) { row in
                (row.optional(0).map(DialogueHistorySpeaker.character) ?? .unknown, row.optional(1))
        }
    }

    private static func historyPredicate(sessionID: UUID?, search: String, audio: DialogueAudioFilter,
                                         speaker: DialogueHistorySpeaker?) -> (String, [DialogueSQLValue]) {
        var filters: [String] = []
        var values: [DialogueSQLValue] = []
        if let sessionID {
            filters.append("e.session=?")
            values.append(.text(sessionID.uuidString))
        }
        switch speaker {
        case .character(let id):
            filters.append("e.speaker=?")
            values.append(.text(id))
        case .unknown:
            filters.append("e.speaker IS NULL")
        case nil: break
        }
        if audio != .all {
            let exists = "EXISTS(SELECT 1 FROM cached_tracks t WHERE t.language=p.language AND t.catalogue_text=p.text)"
            filters.append(audio == .withAudio ? exists : "NOT " + exists)
        }
        let search = Self.phraseKey(search)
        if !search.isEmpty {
            filters.append("instr(p.norm,?)>0")
            values.append(.text(search))
        }
        let predicate = filters.isEmpty ? "" : "WHERE " + filters.joined(separator: " AND ")
        return (predicate, values)
    }

    func historySelection(sessionID: UUID, search: String, audio: DialogueAudioFilter,
                          speaker: DialogueHistorySpeaker? = nil) throws -> [HistoryRecordingEntry] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let (predicate, values) = Self.historyPredicate(sessionID: sessionID, search: search, audio: audio, speaker: speaker)
        return try db.query("""
            SELECT e.id,p.id,e.ordinal,p.text,p.language,e.speaker FROM events e JOIN phrases p ON p.id=e.phrase
            \(predicate) ORDER BY e.ordinal
            """, values) { row in
                HistoryRecordingEntry(id: try Self.readID(row, 0), phraseID: row.integer(1), order: Int(row.integer(2)),
                                      finalText: row.string(3), language: try Self.readLanguage(row, 4), characterID: row.optional(5))
            }
    }

    func history(sessionID: UUID? = nil, search: String = "", audio: DialogueAudioFilter = .all,
                 speaker: DialogueHistorySpeaker? = nil,
                 limit: Int = 100, offset: Int = 0) throws -> [DialogueOccurrence] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let (predicate, values) = Self.historyPredicate(sessionID: sessionID, search: search, audio: audio, speaker: speaker)
        let order = sessionID == nil ? "e.time DESC,e.session DESC,e.ordinal DESC" : "e.ordinal"
        let sql = """
            SELECT e.id,e.session,e.time,e.ordinal,e.raw,p.text,p.language,e.speaker,e.raw_speaker,p.id,e.raw_caption
            FROM events e JOIN phrases p ON p.id=e.phrase \(predicate) ORDER BY \(order) LIMIT ? OFFSET ?
            """
        return try db.transaction(write: false) {
            let candidates = try db.prepare("SELECT DISTINCT speaker FROM speaker_links WHERE phrase=? ORDER BY speaker")
            return try db.query(sql, values + Self.page(limit, offset)) { row in
                var suggestions: [String] = []
                if row.optional(7) == nil {
                    try candidates.bind([.integer(row.integer(9))])
                    while try candidates.next() { suggestions.append(candidates.string(0)) }
                }
                return DialogueOccurrence(id: try Self.readID(row, 0), phraseID: row.integer(9), sessionID: try Self.readID(row, 1),
                                          date: Date(timeIntervalSince1970: row.double(2)), order: Int(row.integer(3)),
                                          rawText: row.string(4), rawCaption: row.optional(10), finalText: row.string(5), language: try Self.readLanguage(row, 6),
                                          characterID: row.optional(7), rawSpeaker: row.optional(8), suggestions: suggestions)
            }
        }
    }

    /// The scenes of the subtitle file that contain this exact line.
    func scenes(for text: String, language: AppLanguage) throws -> [String] {
        try matchLock.withLock {
            let rows = try matchConnection.query("""
                SELECT s.row_id FROM phrases p JOIN source_rows s ON s.phrase=p.id
                WHERE p.language=? AND p.text=? AND instr(s.row_id,'/')>1
                """, [.text(language.rawValue), .text(text)]) { $0.string(0) }
            return Set(rows.compactMap(DialogueScene.name)).sorted()
        }
    }

    /// Whether an imported subtitle file contains this line in the given language.
    func isGameText(_ text: String, language: AppLanguage) throws -> Bool {
        let line = try correctedText(text, language: language)
        return try matchLock.withLock {
            try !matchConnection.query("""
                SELECT 1 FROM phrases p WHERE p.language=? AND p.text=?
                AND EXISTS (SELECT 1 FROM source_rows s WHERE s.phrase=p.id) LIMIT 1
                """, [.text(language.rawValue), .text(line)]) { $0.string(0) }.isEmpty
        }
    }

    /// The matching connection has its own WAL snapshot. Staging and committing TSV uses another connection.
    func correctedText(_ raw: String, language: AppLanguage) throws -> String {
        let key = Self.phraseKey(raw)
        guard !key.isEmpty else { return raw }
        return try matchLock.withLock {
            let db = matchConnection
            let imported = "EXISTS (SELECT 1 FROM source_rows s WHERE s.phrase=p.id)"
            return try db.transaction(write: false) {
                let typography = Self.typographyKey(key)
                let exactSQL = "SELECT text FROM phrases p WHERE language=? AND typography=? AND " + imported + " LIMIT 2"
                func matchingTypography(_ value: String) throws -> [String] {
                    try db.query(exactSQL, [.text(language.rawValue), .text(value)]) { $0.string(0) }
                }
                var exact = try matchingTypography(typography)
                if exact.isEmpty, typography.contains("..") {
                    let repaired = Self.clippedEllipsis.stringByReplacingMatches(in: typography,
                        range: NSRange(typography.startIndex..., in: typography), withTemplate: "…")
                    if repaired != typography { exact = try matchingTypography(repaired) }
                }
                if !exact.isEmpty {
                    guard exact.count == 1, !exact[0].hasSuffix("*") || key.hasSuffix("*") else { return raw }
                    return exact[0]
                }
                if typography.contains(",") || typography.contains(".") {
                    let punctuationKey = (typography + " ").replacingOccurrences(of: ", ", with: ". ")
                    let matches = try db.query("""
                        SELECT text,typography FROM phrases p
                        WHERE language=? AND \(Self.punctuationKeySQL)=? AND \(imported) LIMIT 2
                        """, [.text(language.rawValue), .text(punctuationKey)]) { ($0.string(0), $0.string(1)) }
                    if let (text, candidate) = matches.first {
                        guard matches.count == 1, Self.commaKey(typography) == Self.commaKey(candidate),
                              !text.hasSuffix("*") || key.hasSuffix("*") else { return raw }
                        return text
                    }
                }

                // Very short fragments and numbers are unsafe to infer. Every one-edit match of this length
                // retains either its first or its last four characters. Reject crowded candidate buckets.
                let length = key.count
                guard (12...512).contains(length), key.contains(" ") else { return raw }
                let sql = """
                    SELECT text,norm FROM phrases p WHERE language=? AND head=? AND size BETWEEN ? AND ? AND \(imported)
                    UNION ALL
                    SELECT text,norm FROM phrases p WHERE language=? AND tail=? AND size BETWEEN ? AND ? AND head<>? AND \(imported)
                    LIMIT 65
                    """
                let low = DialogueSQLValue.integer(Int64(length - 2))
                let high = DialogueSQLValue.integer(Int64(length + 2))
                let lang = DialogueSQLValue.text(language.rawValue)
                let head = DialogueSQLValue.text(String(key.prefix(4)))
                let candidates = try db.query(sql, [lang, head, low, high, lang, .text(String(key.suffix(4))), low, high, head]) {
                    ($0.string(0), $0.string(1))
                }
                guard candidates.count < 65 else { return raw }
                let input = Array(key)
                var nearest: String?
                for (text, norm) in candidates {
                    let distance = SubtitleTextDistance.bounded(input, Array(norm), limit: 2)
                    guard distance <= 2 else { continue }
                    // A second plausible reading vetoes a correction even when one edit closer.
                    guard nearest == nil, distance == 1, Self.safeEdit(key, norm) else { return raw }
                    nearest = text
                }
                guard let nearest else { return raw }

                // A two-edit runner-up may change both edges. In that case exactly one edit is
                // at each edge, and its untouched interior starts/ends at most one grapheme away
                // from the input's four-grapheme boundaries. Search the remaining disjoint bucket.
                var middleKeys = Set<String>()
                for start in 3...5 {
                    for tail in 3...5 {
                        let middle = input[start..<(input.count - tail)].prefix(16)
                        middleKeys.insert(String(String(middle).unicodeScalars.prefix(16)))
                    }
                }
                let placeholders = Array(repeating: "?", count: middleKeys.count).joined(separator: ",")
                let interior = """
                    SELECT norm FROM phrases p WHERE language=? AND \(Self.middleKeySQL) IN (\(placeholders))
                    AND size BETWEEN ? AND ? AND head<>? AND tail<>? AND \(imported) LIMIT ?
                    """
                let remaining = 65 - candidates.count
                let values: [DialogueSQLValue] = [lang] + middleKeys.map { .text($0) } +
                    [low, high, head, .text(String(key.suffix(4))), .integer(Int64(remaining))]
                let alternatives = try db.query(interior, values) { $0.string(0) }
                guard alternatives.count < remaining,
                      !alternatives.contains(where: { SubtitleTextDistance.bounded(input, Array($0), limit: 2) <= 2 })
                else { return raw }
                return nearest
            }
        }
    }

    /// Only commas after words can match a period. Keep punctuation in numbers and runs of marks.
    private static func commaKey(_ key: String) -> String {
        commaAfterWord.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: ".")
    }

    private static let commaAfterWord = try! NSRegularExpression(pattern: #"(?<=\p{L}),(?= |$)"#)
    private static let clippedEllipsis = try! NSRegularExpression(pattern: #"(?<=\p{L})\.\.(?= |$)"#)

    /// Protect short function words and numeric identifiers. A fuzzy change
    /// must occur inside a longer alphabetic word, with the other words still in their original positions.
    private static func safeEdit(_ input: String, _ candidate: String) -> Bool {
        let a = input.split(separator: " "), b = candidate.split(separator: " ")
        guard a.count == b.count else { return false }
        let changed = zip(a,b).filter { $0 != $1 }
        guard changed.count == 1, let (left,right) = changed.first else { return false }
        let lhs = left.filter(\.isLetter), rhs = right.filter(\.isLetter)
        return min(lhs.count,rhs.count) >= 4 && lhs != rhs &&
            left.filter { !$0.isLetter } == right.filter { !$0.isLetter }
    }

}
