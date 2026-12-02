import Foundation

extension DialogueStore {
    func importedCharacterIDs() throws -> Set<String> {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try Set(db.query("""
            SELECT DISTINCT speaker FROM source_rows WHERE speaker IS NOT NULL AND source NOT IN (\(Self.overlayParameters))
            """, Self.overlayValues) { $0.string(0) })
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

    func catalog(search: String = "", characterID: String? = nil, limit: Int = 100, offset: Int = 0) throws -> [DialoguePhrase] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        var filters = [String]()
        var values = [DialogueSQLValue]()
        if let characterID {
            filters.append("p.id IN (SELECT phrase FROM speaker_links WHERE speaker=?)")
            values.append(.text(characterID))
        }
        let search = Self.phraseKey(search)
        if !search.isEmpty {
            filters.append("(instr(p.norm,?)>0 OR EXISTS(SELECT 1 FROM source_rows s WHERE s.phrase=p.id AND instr(lower(s.row_id),?)>0))")
            values.append(contentsOf: [.text(search), .text(search)])
        }
        let predicate = filters.isEmpty ? "" : "WHERE " + filters.joined(separator: " AND ")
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
            SELECT text,language FROM phrases WHERE id IN (SELECT phrase FROM speaker_links WHERE speaker=?) ORDER BY id
            """, [.text(characterID)]) { ($0.string(0), try Self.readLanguage($0, 1)) }
    }

    func characterCounts() throws -> [String: DialogueCharacterCount] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let rows = try db.query("SELECT speaker,count(DISTINCT phrase),sum(seen) FROM speaker_links GROUP BY speaker") {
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

    func history(sessionID: UUID? = nil, search: String = "", limit: Int = 100, offset: Int = 0) throws -> [DialogueOccurrence] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        var filters: [String] = []
        var values: [DialogueSQLValue] = []
        if let sessionID {
            filters.append("e.session=?")
            values.append(.text(sessionID.uuidString))
        }
        let search = Self.phraseKey(search)
        if !search.isEmpty {
            filters.append("instr(p.norm,?)>0")
            values.append(.text(search))
        }
        let predicate = filters.isEmpty ? "" : "WHERE " + filters.joined(separator: " AND ")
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
                return DialogueOccurrence(id: try Self.readID(row, 0), sessionID: try Self.readID(row, 1),
                                          date: Date(timeIntervalSince1970: row.double(2)), order: Int(row.integer(3)),
                                          rawText: row.string(4), rawCaption: row.optional(10), finalText: row.string(5), language: try Self.readLanguage(row, 6),
                                          characterID: row.optional(7), rawSpeaker: row.optional(8), suggestions: suggestions)
            }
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
                let exact = try db.query("SELECT text FROM phrases p WHERE language=? AND typography=? AND " + imported + " LIMIT 2",
                                         [.text(language.rawValue), .text(typography)]) { $0.string(0) }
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
                    let distance = Self.limitedDistance(input, Array(norm))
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
                      !alternatives.contains(where: { Self.limitedDistance(input, Array($0)) <= 2 })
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

    /// Banded Levenshtein, exact up to two edits. Compare full strings, including their boundaries.
    private static func limitedDistance(_ a: [Character], _ b: [Character]) -> Int {
        guard abs(a.count - b.count) <= 2, !a.isEmpty, !b.isEmpty else { return 3 }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 3, count: b.count + 1)
        for i in 1...a.count {
            let start = max(1,i-2), end = min(b.count,i+2)
            guard start <= end else { return 3 }
            current[start-1] = start == 1 ? i : 3
            var best = current[start-1]
            for j in start...end {
                current[j] = min(previous[j]+1, current[j-1]+1, previous[j-1] + (a[i-1] == b[j-1] ? 0 : 1))
                best = min(best,current[j])
            }
            guard best <= 2 else { return 3 }
            if end < b.count { current[end+1] = 3 }
            swap(&previous,&current)
        }
        return previous[b.count]
    }
}
