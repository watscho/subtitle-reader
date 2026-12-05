import Foundation
import SQLite3

struct DialogueSourceRow: Hashable, Sendable {
    let source: String
    let rowID: String
    let category: String?
    let rawSpeaker: String?
}

struct DialoguePendingSpeaker: Sendable {
    let batchID: UUID
    let source: String
    let rawSpeaker: String
    let language: AppLanguage
    let characterID: String
}

struct DialogueSpeakerCount: Sendable {
    let characterID: String
    let count: Int
    let imported: Bool
    let manual: Bool
}

struct DialoguePhrase: Identifiable, Sendable {
    let id: Int64
    let language: AppLanguage
    let text: String
    let speakers: [DialogueSpeakerCount]
    let sources: [DialogueSourceRow]
    /// History can still own this line after it has been removed from the catalogue.
    var historyEntryID: UUID? = nil
}

struct DialogueCharacterCount: Sendable {
    let phrases: Int
    let occurrences: Int
}

struct DialogueSession: Identifiable, Sendable {
    let id: UUID
    let date: Date
    let count: Int
}

struct DialogueOccurrence: Identifiable, Sendable {
    let id: UUID
    let phraseID: Int64
    let sessionID: UUID
    let date: Date
    let order: Int
    let rawText: String
    let rawCaption: String?
    let finalText: String
    let language: AppLanguage
    let characterID: String?
    let rawSpeaker: String?
    let suggestions: [String]
    var corrected: Bool { rawText != finalText }

    var recordingEntry: HistoryRecordingEntry {
        HistoryRecordingEntry(id: id, phraseID: phraseID, order: order, finalText: finalText,
                              language: language, characterID: characterID)
    }

    var audioPhrase: DialoguePhrase { recordingEntry.audioPhrase }
}

/// The fields needed for bulk selection and recording, including lines outside the displayed page.
struct HistoryRecordingEntry: Identifiable, Sendable {
    let id: UUID
    let phraseID: Int64
    let order: Int
    let finalText: String
    let language: AppLanguage
    let characterID: String?

    var audioPhrase: DialoguePhrase {
        let speakers = characterID.map { [DialogueSpeakerCount(characterID: $0, count: 1, imported: false, manual: false)] } ?? []
        return DialoguePhrase(id: phraseID, language: language, text: finalText, speakers: speakers,
                              sources: [], historyEntryID: id)
    }
}

final class DialogueStore: @unchecked Sendable {
    static let filename = "dialogue.sqlite"
    private static let applicationID = 0x53524447 // SRDG
    let file: URL
    let matchLock = NSLock()
    let matchConnection: DialogueDatabase

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent(Self.filename)
        let db = try DialogueDatabase(file.path)
        let version = try db.query("PRAGMA user_version") { $0.integer(0) }.first
        if version == 0 {
            try db.transaction {
                if try db.query("SELECT name FROM sqlite_schema LIMIT 1", [], { $0.string(0) }).isEmpty {
                    try db.execute(Self.schema)
                    try db.execute("PRAGMA application_id = \(Self.applicationID); PRAGMA user_version = 1")
                } else {
                    try Self.checkVersion(db)
                }
            }
        } else {
            try Self.checkVersion(db)
        }
        let indexes = try Self.indexNames(in: db)
        for (name, definition) in Self.derivedIndexes where !indexes.contains(name) {
            try db.execute(definition)
        }
        try db.execute(Self.catalogueStateSchema)
        if !indexes.contains("cached_pcm_key") || !indexes.contains("custom_track_speaker") {
            try db.transaction { try db.execute(Self.trackSchema) }
        }
        let mode = try db.query("PRAGMA journal_mode") { $0.string(0) }.first
        if mode != "wal" { try db.execute("PRAGMA journal_mode = WAL") }
        // Keep a writable-capable connection alive so read-only clients can attach even before the
        // first event creates WAL sidecars in a newly opened, empty profile.
        _ = try db.query("SELECT id FROM phrases LIMIT 1") { $0.integer(0) }
        matchConnection = db
    }

    // head and tail already contain four Swift graphemes each. SQLite length/substr count
    // Unicode scalars, so remove their measured widths before taking the interior prefix.
    static let middleKeySQL = "substr(norm,length(head)+1,min(16,max(0,length(norm)-length(head)-length(tail))))"
    // Appending a space lets the same lookup cover internal and terminal punctuation.
    static let punctuationKeySQL = "replace(typography || ' ', ', ', '. ')"
    private static let derivedIndexes = [
        ("session_audio_phrase", "CREATE INDEX IF NOT EXISTS session_audio_phrase ON events(session,phrase,id)"),
        ("middle_phrase", "CREATE INDEX IF NOT EXISTS middle_phrase ON phrases(language,\(middleKeySQL),size)"),
        ("punctuation_phrase", "CREATE INDEX IF NOT EXISTS punctuation_phrase ON phrases(language,\(punctuationKeySQL))")
    ]
    private static let catalogueStateSchema = """
        CREATE TABLE IF NOT EXISTS catalogue_state(
          phrase INTEGER PRIMARY KEY REFERENCES phrases(id) ON DELETE CASCADE,
          visible INTEGER NOT NULL CHECK(visible IN (0,1))
        ) WITHOUT ROWID
        """

    private static func indexNames(in db: DialogueDatabase) throws -> Set<String> {
        try Set(db.query("SELECT name FROM sqlite_schema WHERE type='index'") { $0.string(0) })
    }

    private static let schema = """
        CREATE TABLE phrases(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          language TEXT NOT NULL CHECK(language IN ('en','ru')),
          text TEXT NOT NULL, norm TEXT NOT NULL, typography TEXT NOT NULL, head TEXT NOT NULL, tail TEXT NOT NULL, size INTEGER NOT NULL,
          UNIQUE(language,text)
        );
        CREATE INDEX exact_phrase ON phrases(language,typography);
        CREATE INDEX head_phrase ON phrases(language,head,size);
        CREATE INDEX tail_phrase ON phrases(language,tail,size);
        CREATE TABLE source_rows(
          source TEXT NOT NULL, row_id TEXT NOT NULL, language TEXT NOT NULL,
          phrase INTEGER NOT NULL REFERENCES phrases(id), speaker TEXT, raw_speaker TEXT, category TEXT,
          PRIMARY KEY(source,row_id,language)
        ) WITHOUT ROWID;
        CREATE INDEX source_phrase ON source_rows(phrase,speaker);
        CREATE INDEX source_speaker ON source_rows(speaker,phrase) WHERE speaker IS NOT NULL;
        CREATE TABLE character_redirects(source TEXT PRIMARY KEY,target TEXT NOT NULL CHECK(target<>source)) WITHOUT ROWID;
        CREATE TABLE pending_roster(
          source TEXT NOT NULL, raw_speaker TEXT NOT NULL, language TEXT NOT NULL, speaker TEXT NOT NULL, batch TEXT NOT NULL,
          PRIMARY KEY(source,raw_speaker,language)
        ) WITHOUT ROWID;
        CREATE INDEX pending_batch ON pending_roster(batch);
        CREATE TABLE manual(
          phrase INTEGER NOT NULL REFERENCES phrases(id), speaker TEXT NOT NULL,
          PRIMARY KEY(phrase,speaker)
        ) WITHOUT ROWID;
        CREATE INDEX manual_speaker ON manual(speaker,phrase);
        CREATE TABLE source_manual(
          source TEXT NOT NULL, row_id TEXT NOT NULL, language TEXT NOT NULL,
          speaker TEXT NOT NULL, phrase INTEGER NOT NULL REFERENCES phrases(id),
          PRIMARY KEY(source,row_id,language,speaker)
        ) WITHOUT ROWID;
        CREATE INDEX pin_speaker ON source_manual(speaker,phrase);
        CREATE INDEX pin_phrase ON source_manual(phrase,speaker);
        CREATE TABLE events(
          id TEXT PRIMARY KEY NOT NULL, session TEXT NOT NULL, ordinal INTEGER NOT NULL, time REAL NOT NULL,
          raw TEXT NOT NULL, raw_caption TEXT, phrase INTEGER NOT NULL REFERENCES phrases(id), speaker TEXT, raw_speaker TEXT,
          assigned INTEGER NOT NULL DEFAULT 0 CHECK(assigned IN (0,1)), UNIQUE(session,ordinal)
        );
        CREATE INDEX event_phrase ON events(phrase,speaker);
        CREATE INDEX event_speaker ON events(speaker,phrase) WHERE speaker IS NOT NULL;
        CREATE VIEW speaker_links AS
          SELECT phrase,speaker,1 AS imported,0 AS manual,0 AS seen FROM source_rows WHERE speaker IS NOT NULL
          UNION ALL SELECT phrase,speaker,0,1,0 FROM manual
          UNION ALL SELECT phrase,speaker,0,1,0 FROM source_manual
          UNION ALL SELECT phrase,speaker,0,0,1 FROM events WHERE speaker IS NOT NULL;
        """

    private static func checkVersion(_ db: DialogueDatabase) throws {
        let version = try db.query("PRAGMA user_version") { $0.integer(0) }.first
        let identifier = try db.query("PRAGMA application_id") { $0.integer(0) }.first
        guard version == 1, identifier == Int64(applicationID) else {
            throw BilingualText("Unsupported dialogue database.", "Неподдерживаемая база реплик.")
        }
    }

    /// Reject foreign schemas (including unexpected triggers or views) before installing a copied profile.
    @discardableResult
    static func validate(database fileURL: URL, characters: [String:AppLanguage]? = nil) throws -> Set<String> {
        let db = try DialogueDatabase(fileURL.path, readOnly: true)
        try checkVersion(db)
        let expected = try DialogueDatabase(":memory:")
        try expected.execute(schema)
        // Older v1 snapshots acquire any missing search indexes on first open.
        let indexes = try indexNames(in: db)
        for (name, definition) in derivedIndexes where indexes.contains(name) {
            try expected.execute(definition)
        }
        if try db.query("SELECT name FROM sqlite_schema WHERE type='table' AND name='catalogue_state'", [], { $0.string(0) }).first != nil {
            try expected.execute(catalogueStateSchema)
        }
        let hasTracks = try !db.query("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='cached_tracks'") { $0.integer(0) }.isEmpty
        if hasTracks { try expected.execute(trackSchema) }
        let objects = "SELECT type,name,coalesce(sql,'') FROM sqlite_schema WHERE NOT (type='table' AND name IN ('sqlite_stat1','sqlite_stat4')) ORDER BY type,name"
        func definitions(_ db: DialogueDatabase) throws -> [[String]] {
            try db.query(objects) { [$0.string(0), $0.string(1), $0.string(2)] }
        }
        let invalid = BilingualText("Invalid dialogue database.", "Повреждённая база реплик.")
        guard try definitions(db) == definitions(expected),
              try db.query("PRAGMA quick_check", [], { $0.string(0) }) == ["ok"],
              try db.query("PRAGMA foreign_key_check", [], { $0.string(0) }).isEmpty else { throw invalid }
        let trackKeys = hasTracks ? try validateTracks(in: db) : []
        let invalidEvents = try db.prepare("SELECT id,session FROM events")
        while try invalidEvents.next() {
            guard UUID(uuidString: invalidEvents.string(0)) != nil,
                  UUID(uuidString: invalidEvents.string(1)) != nil else { throw invalid }
        }
        let pending = try db.prepare("SELECT batch,raw_speaker,language,speaker FROM pending_roster")
        while try pending.next() {
            let name = pending.string(1)
            guard UUID(uuidString: pending.string(0)) != nil, !name.isEmpty, name.count <= 64,
                  name.rangeOfCharacter(from: .controlCharacters) == nil,
                  try characterLanguage(pending.string(3)).rawValue == pending.string(2) else { throw invalid }
        }
        let redirects = try db.prepare("""
            SELECT r.source,r.target,next.target FROM character_redirects r
            LEFT JOIN character_redirects next ON next.source=r.target
            """)
        while try redirects.next() {
            guard redirects.optional(2) == nil,
                  try characterLanguage(redirects.string(0)) == characterLanguage(redirects.string(1)) else { throw invalid }
        }
        if let characters {
            let links = try db.prepare("""
                SELECT DISTINCT l.speaker,p.language FROM speaker_links l JOIN phrases p ON p.id=l.phrase
                """)
            while try links.next() {
                guard characters[links.string(0)]?.rawValue == links.string(1) else {
                    throw BilingualText("A dialogue character is missing from this profile's roster.",
                                        "Персонаж из библиотеки реплик отсутствует в списке этого профиля.")
                }
            }
        }
        return trackKeys
    }

    /// sqlite3_backup includes committed frames in the WAL. The destination is a standalone database.
    func backup(to fileURL: URL) throws {
        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw BilingualText("The backup destination already exists.", "Файл копии уже существует.")
        }
        let staging = fileURL.deletingLastPathComponent().appendingPathComponent(".dialogue-backup-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: staging) }
        let snapshot = staging.appendingPathComponent(Self.filename)
        let source = try DialogueDatabase(file.path, readOnly: true)
        do {
            let destination = try DialogueDatabase(snapshot.path)
            try source.transaction(write: false) {
                guard let copy = sqlite3_backup_init(destination.db, "main", source.db, "main") else { throw destination.error() }
                let status = sqlite3_backup_step(copy, -1)
                let finish = sqlite3_backup_finish(copy)
                guard status == SQLITE_DONE, finish == SQLITE_OK else { throw destination.error() }
            }
            guard try destination.query("PRAGMA journal_mode=DELETE", [], { $0.string(0) }) == ["delete"] else {
                throw destination.error()
            }
        }
        try FileManager.default.moveItem(at: snapshot, to: fileURL)
    }

    static func phraseKey(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Typography is allowed to vary only where the words, digits and sentence inflection survive.
    /// A trailing star after punctuation is a capture artifact on the calibration scene.
    static func typographyKey(_ key: String) -> String {
        guard key.contains("*") || key.contains("...") || key.contains("—") || key.contains("–") || key.contains("-") else { return key }
        guard key.lazy.filter(\.isLetter).prefix(4).count == 4 else { return key }
        var result = key.replacingOccurrences(of: "...", with: "…")
        if result.last == "*", let end = result.dropLast().last, ".!?…".contains(end), !result.dropLast().contains("*") {
            result.removeLast()
        }
        if result.contains("—") || result.contains("–") || result.contains(" - ") {
            let range = NSRange(result.startIndex..., in: result)
            result = typographyDash.stringByReplacingMatches(in: result, range: range, withTemplate: " — ")
        }
        return result
    }

    private static let typographyDash = try! NSRegularExpression(
        pattern: #"(?<=[\p{L},.!?])(?: *[–—] *| - )(?=\p{L})"#
    )

    static func phraseValues(_ text: String, _ language: AppLanguage) -> [DialogueSQLValue] {
        let key = phraseKey(text)
        return [.text(language.rawValue), .text(text), .text(key), .text(typographyKey(key)), .text(String(key.prefix(4))),
                .text(String(key.suffix(4))), .integer(Int64(key.count))]
    }

    static let phraseInsert = "INSERT INTO phrases(language,text,norm,typography,head,tail,size) VALUES(?,?,?,?,?,?,?) ON CONFLICT(language,text) DO NOTHING"

    static let orphanCondition = """
        NOT EXISTS(SELECT 1 FROM source_rows s WHERE s.phrase=phrases.id)
        AND NOT EXISTS(SELECT 1 FROM manual m WHERE m.phrase=phrases.id)
        AND NOT EXISTS(SELECT 1 FROM source_manual m WHERE m.phrase=phrases.id)
        AND NOT EXISTS(SELECT 1 FROM events e WHERE e.phrase=phrases.id)
        AND NOT EXISTS(SELECT 1 FROM catalogue_state c WHERE c.phrase=phrases.id AND c.visible=1)
        """

    static let wrongLanguage = BilingualText("The character and subtitle must use the same language.",
                                             "Язык персонажа и реплики должен совпадать.")

    static func characterLanguage(_ id: String) throws -> AppLanguage {
        guard let separator = id.firstIndex(of: "/"), separator < id.index(before: id.endIndex),
              let language = AppLanguage(rawValue: String(id[..<separator])) else { throw wrongLanguage }
        return language
    }

    private static func resolved(_ id: String?, in db: DialogueDatabase) throws -> String? {
        guard let id else { return nil }
        return try db.query("SELECT target FROM character_redirects WHERE source=?", [.text(id)]) { $0.string(0) }.first ?? id
    }

    func correctSpeaker(sessionID: UUID, occurrenceID: UUID, language: AppLanguage,
                        characterID: String?, rawSpeaker: String, rawCaption: String) throws -> Bool {
        let db = try DialogueDatabase(file.path)
        return try db.transaction {
            let characterID = try Self.resolved(characterID, in: db)
            if let characterID, try Self.characterLanguage(characterID) != language { throw Self.wrongLanguage }
            try db.run("""
                UPDATE events SET raw_speaker=?,raw_caption=?,speaker=CASE WHEN assigned=1 THEN speaker ELSE ? END
                WHERE id=? AND session=? AND phrase IN (SELECT id FROM phrases WHERE id=events.phrase AND language=?)
                """, [.text(rawSpeaker), .text(rawCaption), .optional(characterID), .text(occurrenceID.uuidString),
                         .text(sessionID.uuidString), .text(language.rawValue)])
            return sqlite3_changes(db.db) > 0
        }
    }

    func record(sessionID: UUID, occurrenceID: UUID, date: Date, rawText: String, finalText: String,
                language: AppLanguage, characterID: String?, rawSpeaker: String? = nil, rawCaption: String? = nil) throws {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let characterID = try Self.resolved(characterID, in: db)
            if let characterID, try Self.characterLanguage(characterID) != language { throw Self.wrongLanguage }
            let old = try db.query("""
                SELECT e.phrase,p.language,coalesce(c.visible,1) FROM events e JOIN phrases p ON p.id=e.phrase
                LEFT JOIN catalogue_state c ON c.phrase=e.phrase WHERE e.id=?
                """, [.text(occurrenceID.uuidString)]) { ($0.integer(0), $0.string(1), $0.integer(2)) }.first
            let sameLanguage = DialogueSQLValue.integer(old == nil || old?.1 == language.rawValue ? 1 : 0)
            try db.run(Self.phraseInsert, Self.phraseValues(finalText, language))
            if old?.2 == 0, sqlite3_changes(db.db) == 1 {
                // OCR can extend a deleted line. Only carry its hidden state onto newly created text.
                try db.run("INSERT INTO catalogue_state(phrase,visible) VALUES(last_insert_rowid(),0)")
            }
            let sql = """
                INSERT INTO events(id,session,ordinal,time,raw,raw_caption,phrase,speaker,raw_speaker)
                SELECT ?,?,(SELECT coalesce(max(ordinal),0)+1 FROM events WHERE session=?),?,?,?,id,?,?
                FROM phrases WHERE language=? AND text=?
                ON CONFLICT(id) DO UPDATE SET raw=excluded.raw, phrase=excluded.phrase,
                  raw_caption=CASE WHEN excluded.raw_caption IS NOT NULL THEN excluded.raw_caption
                                   WHEN events.raw=excluded.raw THEN events.raw_caption ELSE NULL END,
                  speaker=CASE WHEN ?=0 THEN excluded.speaker WHEN assigned=1 THEN events.speaker ELSE coalesce(excluded.speaker,events.speaker) END,
                  assigned=CASE WHEN ?=0 THEN 0 ELSE events.assigned END,
                  raw_speaker=coalesce(excluded.raw_speaker,events.raw_speaker)
                WHERE events.session=excluded.session
                """
            try db.run(sql, [.text(occurrenceID.uuidString), .text(sessionID.uuidString), .text(sessionID.uuidString),
                             .real(date.timeIntervalSince1970), .text(rawText), .optional(rawCaption), .optional(characterID), .optional(rawSpeaker),
                             .text(language.rawValue), .text(finalText), sameLanguage, sameLanguage])
            guard sqlite3_changes(db.db) == 1 else { throw DialogueDatabaseError("Occurrence belongs to another session") }
            if let old {
                try db.run("DELETE FROM phrases WHERE id=? AND " + Self.orphanCondition, [.integer(old.0)])
            } else {
                try db.run("DELETE FROM catalogue_state WHERE visible=0 AND phrase=(SELECT phrase FROM events WHERE id=?)",
                           [.text(occurrenceID.uuidString)])
            }
        }
    }

    func assign(occurrenceIDs: [UUID], characterID: String?) throws {
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let characterID = try Self.resolved(characterID, in: db)
            let language = try characterID.map(Self.characterLanguage)?.rawValue
            let update = try db.prepare("""
                UPDATE events SET speaker=?,assigned=1 WHERE id=? AND
                (? IS NULL OR EXISTS (SELECT 1 FROM phrases p WHERE p.id=events.phrase AND p.language=?))
                """)
            for id in Set(occurrenceIDs) {
                try update.run([.optional(characterID), .text(id.uuidString), .optional(language), .optional(language)])
                guard sqlite3_changes(db.db) > 0 else { throw BilingualText("The selection changed or the character language differs.", "Выбор изменился или язык персонажа отличается.") }
            }
        }
    }

    func link(phraseID: Int64, characterID: String, source: DialogueSourceRow? = nil) throws {
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let characterID = try Self.resolved(characterID, in: db) ?? characterID
            let lang = try db.query("SELECT language FROM phrases p WHERE id=? AND " + Self.catalogueVisible,
                                    [.integer(phraseID)]) { $0.string(0) }.first
            guard let lang else {
                throw BilingualText("The phrase has changed. Refresh the catalogue.", "Реплика изменилась. Обновите каталог.")
            }
            guard try Self.characterLanguage(characterID).rawValue == lang else { throw Self.wrongLanguage }
            if let source {
                try db.run("""
                    INSERT INTO source_manual(source,row_id,language,speaker,phrase)
                    SELECT source,row_id,language,?,phrase FROM source_rows WHERE source=? AND row_id=? AND phrase=?
                    ON CONFLICT(source,row_id,language,speaker) DO UPDATE SET phrase=excluded.phrase
                    """, [.text(characterID), .text(source.source), .text(source.rowID), .integer(phraseID)])
                guard sqlite3_changes(db.db) > 0 else {
                    throw BilingualText("The imported row has changed. Refresh the catalogue.", "Строка импорта изменилась. Обновите каталог.")
                }
            } else {
                try db.run("INSERT OR IGNORE INTO manual(phrase,speaker) VALUES(?,?)", [.integer(phraseID), .text(characterID)])
            }
        }
    }

    /// Imported rows and this replayable roster delta commit together. The caller acknowledges
    /// after writing character preferences. An ordinary open sees only previously unacknowledged names.
    func pendingRoster() throws -> [DialoguePendingSpeaker] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("""
            SELECT p.batch,p.source,p.raw_speaker,p.language,coalesce(r.target,p.speaker)
            FROM pending_roster p LEFT JOIN character_redirects r ON r.source=p.speaker
            ORDER BY p.source,p.raw_speaker,p.language
            """) { row in
                guard let batchID = UUID(uuidString: row.string(0)), let lang = AppLanguage(rawValue: row.string(3)) else {
                    throw DialogueDatabaseError("Invalid pending character import")
                }
                return DialoguePendingSpeaker(batchID: batchID, source: row.string(1), rawSpeaker: row.string(2),
                                              language: lang, characterID: row.string(4))
            }
    }

    func acknowledgeRoster(batchIDs: Set<UUID>) throws {
        guard !batchIDs.isEmpty else { return }
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let delete = try db.prepare("DELETE FROM pending_roster WHERE batch=?")
            for id in batchIDs { try delete.run([.text(id.uuidString)]) }
        }
    }

    func remapImportedSpeaker(source: String, rawSpeaker: String, language: AppLanguage, to characterID: String) throws {
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let id = try Self.resolved(characterID, in: db) ?? characterID
            guard try Self.characterLanguage(id) == language else { throw Self.wrongLanguage }
            try db.run("UPDATE source_rows SET speaker=? WHERE source=? AND language=? AND raw_speaker=?",
                       [.text(id), .text(source.trimmingCharacters(in: .whitespacesAndNewlines)), .text(language.rawValue), .text(rawSpeaker)])
        }
    }

    func mergeCharacter(_ sourceID: String, into targetID: String) throws {
        guard sourceID != targetID else { return }
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let sourceID = try Self.resolved(sourceID, in: db) ?? sourceID
            let targetID = try Self.resolved(targetID, in: db) ?? targetID
            guard sourceID != targetID else { return }
            guard try Self.characterLanguage(sourceID) == Self.characterLanguage(targetID) else { throw Self.wrongLanguage }
            // Remember the merge for writers that resolved a name before the UI committed it.
            try db.run("UPDATE character_redirects SET target=? WHERE target=?", [.text(targetID), .text(sourceID)])
            try db.run("INSERT INTO character_redirects(source,target) VALUES(?,?)", [.text(sourceID), .text(targetID)])
            for table in ["manual", "source_manual"] {
                try db.run("UPDATE OR IGNORE \(table) SET speaker=? WHERE speaker=?", [.text(targetID), .text(sourceID)])
                try db.run("DELETE FROM \(table) WHERE speaker=?", [.text(sourceID)])
            }
            for table in ["events", "source_rows"] {
                try db.run("UPDATE \(table) SET speaker=? WHERE speaker=?", [.text(targetID), .text(sourceID)])
            }
        }
    }
}
