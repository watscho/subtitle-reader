import Foundation
import SQLite3

struct DialogueCachedTrack: Identifiable, Sendable, Equatable {
    let key: String
    let routeKey: String
    let catalogueText: String
    let spokenText: String
    let speaker: SubtitleSpeaker
    let previousDialogue: String?
    let compactPauses: Bool
    let tuning: VoiceTuning?
    let originalSpeakerID: String

    var characterID: String? = nil

    // One supplied full-line recording per (language, catalogue text), independent of voice.
    // A line heard in several scenes can also have one for each of them, see DialogueScene.route.
    static let importPrefix = String(repeating: "0", count: 32)
    static let importRoute = String(repeating: "0", count: 64)
    // Routes are lowercase hexadecimal, so this bound follows every imported route and precedes the generated ones.
    static let importBound = importPrefix + "g"
    var isSceneRecording: Bool { isImported && routeKey != Self.importRoute }
    var importedFilename: String? = nil
    var isImported: Bool { importedFilename != nil }
    var id: String { key }

    static func isValidKey(_ key: String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func validText(_ text: String) -> Bool {
        !text.isEmpty && !text.contains("\0") && text.contains { !$0.isWhitespace }
    }

    private func backend(for id: String) -> VoiceBackend? {
        if let known = SubtitleSpeaker.allCases.first(where: { $0.rawValue == id && $0.language == speaker.language }) {
            return known.backend
        }
        if MacSystemVoices.identifier(id, language: speaker.language) != nil { return .macos }
        return UUID(uuidString: id) == nil ? nil : .piper
    }

    fileprivate func validate() throws {
        guard Self.isValidKey(key), Self.isValidKey(routeKey),
              validText(catalogueText), validText(spokenText),
              previousDialogue.map(validText) ?? true, validText(speaker.title),
              backend(for: speaker.rawValue) == speaker.backend, backend(for: originalSpeakerID) != nil,
              characterID.map({ tuning != nil && validText($0) && $0.count <= 256 }) ?? true,
              importedFilename.map({ validText($0) && routeKey.hasPrefix(Self.importPrefix) && tuning != nil }) ?? true,
              tuning?.isValid != false else { throw Self.invalid }
    }

    fileprivate static let invalid = BilingualText("Invalid cached dialogue track.", "Повреждённая звуковая дорожка реплики.")
}

private struct RecordedVoiceSettings: Codable {
    let tuning: VoiceTuning
    let characterID: String?

    let importedFilename: String?

    private enum CodingKeys: String, CodingKey { case characterID, importedFilename }

    init(tuning: VoiceTuning, characterID: String?, importedFilename: String?) {
        self.tuning = tuning
        self.characterID = characterID
        self.importedFilename = importedFilename
    }

    init(from decoder: Decoder) throws {
        importedFilename = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .importedFilename)
        tuning = try VoiceTuning(from: decoder)
        characterID = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .characterID)
    }

    func encode(to encoder: Encoder) throws {
        try tuning.encode(to: encoder)
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeIfPresent(importedFilename, forKey: .importedFilename)
        try fields.encodeIfPresent(characterID, forKey: .characterID)
    }
}

extension DialogueStore {
    // Capture can finish writing audio before the history writer commits the corresponding phrase.
    // The track therefore retains its exact catalogue text without creating or reviving a catalogue row.
    static let trackSchema = """
        CREATE TABLE IF NOT EXISTS cached_tracks(
          language TEXT NOT NULL CHECK(language IN ('en','ru')), catalogue_text TEXT NOT NULL,
          route_key TEXT NOT NULL CHECK(length(route_key)=64 AND route_key NOT GLOB '*[^0-9a-f]*'),
          pcm_key TEXT NOT NULL CHECK(length(pcm_key)=64 AND pcm_key NOT GLOB '*[^0-9a-f]*'),
          spoken_text TEXT NOT NULL, speaker TEXT NOT NULL, title TEXT NOT NULL, backend TEXT NOT NULL,
          previous_dialogue TEXT, compact_pauses INTEGER NOT NULL CHECK(compact_pauses IN (0,1)),
          tuning TEXT, original_speaker TEXT NOT NULL, PRIMARY KEY(language,catalogue_text,route_key)
        ) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS cached_pcm_key ON cached_tracks(pcm_key);
        CREATE INDEX IF NOT EXISTS custom_track_speaker ON cached_tracks(language,original_speaker) WHERE tuning IS NOT NULL;
        """

    private static let trackColumns = """
        t.language,t.catalogue_text,t.route_key,t.pcm_key,t.spoken_text,t.speaker,t.title,t.backend,
        t.previous_dialogue,t.compact_pauses,t.tuning,t.original_speaker
        """
    private static let trackRoute = "t.language=? AND t.catalogue_text=? AND t.route_key=?"
    private static let trackChanged = BilingualText("The audio track has changed. Select it again.",
                                                   "Звуковая дорожка изменилась. Выбери её заново.")

    private static func routeValues(_ track: DialogueCachedTrack) -> [DialogueSQLValue] {
        [.text(track.speaker.language.rawValue), .text(track.catalogueText), .text(track.routeKey)]
    }

    private static func readTrack(_ row: DialogueStatement) throws -> DialogueCachedTrack {
        guard let language = AppLanguage(rawValue: row.string(0)), let backend = VoiceBackend(rawValue: row.string(7))
        else { throw DialogueCachedTrack.invalid }
        let speaker = SubtitleSpeaker(rawValue: row.string(5), title: row.string(6), language: language, backend: backend)
        let settings = try row.optional(10).map { try JSONDecoder().decode(RecordedVoiceSettings.self, from: Data($0.utf8)) }
        let track = DialogueCachedTrack(key: row.string(3), routeKey: row.string(2), catalogueText: row.string(1),
                                       spokenText: row.string(4), speaker: speaker, previousDialogue: row.optional(8),
                                       compactPauses: row.integer(9) == 1, tuning: settings?.tuning, originalSpeakerID: row.string(11),
                                       characterID: settings?.characterID, importedFilename: settings?.importedFilename)
        try track.validate()
        return track
    }

    private static func currentTrack(_ route: DialogueCachedTrack, in db: DialogueDatabase) throws -> DialogueCachedTrack? {
        try db.query("SELECT " + trackColumns + " FROM cached_tracks t WHERE " + trackRoute,
                     routeValues(route), readTrack).first
    }

    static func validateTracks(in db: DialogueDatabase) throws -> Set<String> {
        let rows = try db.prepare("SELECT " + trackColumns + " FROM cached_tracks t")
        var keys = Set<String>()
        while try rows.next() { keys.insert(try readTrack(rows).key) }
        return keys
    }

    func tracks(for phrase: DialoguePhrase) throws -> [DialogueCachedTrack] {
        try cachedTracks(for: [phrase])[phrase.id] ?? []
    }

    private static func contains(_ phrase: DialoguePhrase, in db: DialogueDatabase) throws -> Bool {
        var values: [DialogueSQLValue] = [.integer(phrase.id), .text(phrase.language.rawValue), .text(phrase.text)]
        var scope = catalogueVisible
        if let entry = phrase.historyEntryID {
            scope = "EXISTS(SELECT 1 FROM events e WHERE e.id=? AND e.phrase=p.id)"
            values.append(.text(entry.uuidString))
        }
        return try !db.query("SELECT 1 FROM phrases p WHERE p.id=? AND p.language=? AND p.text=? AND " + scope,
                             values) { $0.integer(0) }.isEmpty
    }

    func containsCataloguePhrase(_ phrase: DialoguePhrase) throws -> Bool {
        try Self.contains(phrase, in: DialogueDatabase(file.path, readOnly: true))
    }

    func cachedTracks(for phrases: [DialoguePhrase]) throws -> [Int64: [DialogueCachedTrack]] {
        guard !phrases.isEmpty else { return [:] }
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.transaction(write: false) {
            var result = [Int64: [DialogueCachedTrack]]()
            let requested = Array(Dictionary(phrases.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values)
            // Each page probes the track index once per distinct phrase.
            for start in stride(from: 0, to: requested.count, by: 200) {
                let batch = requested[start..<min(start + 200, requested.count)]
                let values = batch.flatMap { phrase -> [DialogueSQLValue] in
                    [.integer(phrase.id), .text(phrase.language.rawValue), .text(phrase.text), .optional(phrase.historyEntryID?.uuidString)]
                }
                let slots = Array(repeating: "(?,?,?,?)", count: batch.count).joined(separator: ",")
                let rows = try db.prepare("""
                    WITH requested(id,lang,text,entry) AS (VALUES \(slots))
                    SELECT \(Self.trackColumns),p.id FROM requested r CROSS JOIN phrases p CROSS JOIN cached_tracks t
                    WHERE p.id=r.id AND p.language=r.lang AND p.text=r.text
                    AND CASE WHEN r.entry IS NULL THEN \(Self.catalogueVisible)
                        ELSE EXISTS(SELECT 1 FROM events e WHERE e.id=r.entry AND e.phrase=p.id) END
                    AND t.language=p.language AND t.catalogue_text=p.text ORDER BY p.id,t.speaker,t.route_key
                    """)
                try rows.bind(values)
                while try rows.next() { result[rows.integer(12), default: []].append(try Self.readTrack(rows)) }
            }
            return result
        }
    }

    func availableTracks(for phrases: [DialoguePhrase], in directory: URL) throws -> ([Int64: [DialogueCachedTrack]], removed: Bool) {
        var missing = false
        let tracks = try cachedTracks(for: phrases).mapValues { tracks in
            try tracks.filter { track in
                if FileManager.default.fileExists(atPath: directory.appendingPathComponent(track.key + ".pcm").path) { return true }
                try deleteTrack(track)
                missing = true
                return false
            }
        }
        return (tracks, missing)
    }

    func cachedTrackKeys(for phrases: [DialoguePhrase]) throws -> [Int64: Set<String>] {
        try cachedTracks(for: phrases).mapValues { Set($0.map(\.key)) }
    }

    /// Reconcile the index before applying a negative filter, including tracks on unvisited pages.
    func removeMissingTrackReferences(in directory: URL) throws -> Bool {
        let keys = try indexedTrackKeys()
        guard !keys.isEmpty else { return false }
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            files = []
        }
        let present = files.lazy.filter { $0.pathExtension == "pcm" }.map { $0.deletingPathExtension().lastPathComponent }
        let missing = keys.subtracting(present)
        guard !missing.isEmpty else { return false }
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            let remove = try db.prepare("DELETE FROM cached_tracks WHERE pcm_key=?")
            for key in missing { try remove.run([.text(key)]) }
        }
        return true
    }

    func indexedTrackKeys() throws -> Set<String> {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try Set(db.query("SELECT DISTINCT pcm_key FROM cached_tracks") { $0.string(0) })
    }

    func importedTrack(for text: String, language: AppLanguage) throws -> DialogueCachedTrack? {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("SELECT " + Self.trackColumns + " FROM cached_tracks t WHERE " + Self.trackRoute,
                            [.text(language.rawValue), .text(text), .text(DialogueCachedTrack.importRoute)], Self.readTrack).first
    }

    /// Recordings supplied for a full line: those of the given scenes in the same order, then the general one.
    func importedTracks(for text: String, language: AppLanguage, scenes: [String]) throws -> [DialogueCachedTrack] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let line: [DialogueSQLValue] = [.text(language.rawValue), .text(text)]
        let routes = scenes.prefix(8).map(DialogueScene.route) + [DialogueCachedTrack.importRoute]
        let slots = Array(repeating: "?", count: routes.count).joined(separator: ",")
        let select = "SELECT " + Self.trackColumns + " FROM cached_tracks t WHERE t.language=? AND t.catalogue_text=? AND "
        let found = try db.query(select + "t.route_key IN (\(slots))", line + routes.map { .text($0) }, Self.readTrack)
        if !found.isEmpty { return routes.compactMap { route in found.first { $0.routeKey == route } } }
        // Any scene's recording is better than none when the general one has been deleted.
        return try db.query(select + "t.route_key<? ORDER BY t.route_key LIMIT 1", line + [.text(DialogueCachedTrack.importBound)], Self.readTrack)
    }

    /// A transferred recording can play without a local model. Never guess between alternate takes.
    func soleFullRecording(for text: String, language: AppLanguage, characterID: String?) throws -> DialogueCachedTrack? {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let tracks = try db.query("""
            SELECT \(Self.trackColumns) FROM cached_tracks t WHERE t.language=? AND t.catalogue_text=? AND t.route_key>?
              AND (json_extract(t.tuning,'$.characterID') IS NULL OR json_extract(t.tuning,'$.characterID')=?)
            LIMIT 2
            """, [.text(language.rawValue), .text(text), .text(DialogueCachedTrack.importBound), .optional(characterID)], Self.readTrack)
        guard tracks.count == 1, let track = tracks.first,
              track.spokenText.split(whereSeparator: \.isWhitespace) == text.split(whereSeparator: \.isWhitespace)
        else { return nil }
        return track
    }

    func libraryRecordings(for text: String, language: AppLanguage, characterID: String?,
                           preferredVoice: String) throws -> [DialogueCachedTrack] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let words = text.split(whereSeparator: \.isWhitespace)
        return try db.query("""
            SELECT \(Self.trackColumns) FROM cached_tracks t WHERE t.language=? AND t.catalogue_text=? AND t.route_key>?
              AND (json_extract(t.tuning,'$.characterID') IS NULL OR json_extract(t.tuning,'$.characterID')=?)
            ORDER BY (json_extract(t.tuning,'$.characterID') IS NOT NULL) DESC, (t.original_speaker=?) DESC, t.route_key
            """, [.text(language.rawValue), .text(text), .text(DialogueCachedTrack.importBound),
                   .optional(characterID), .text(preferredVoice)], Self.readTrack)
            .filter { $0.spokenText.split(whereSeparator: \.isWhitespace) == words }
    }

    func customTracks(forOriginalSpeaker id: String, language: AppLanguage) throws -> [DialogueCachedTrack] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.query("SELECT " + Self.trackColumns + """
             FROM cached_tracks t WHERE t.language=? AND (t.original_speaker=? OR t.route_key<?) AND t.tuning IS NOT NULL
            """, [.text(language.rawValue), .text(id), .text(DialogueCachedTrack.importBound)], Self.readTrack)
    }

    func isTrackKeyReferenced(_ key: String) throws -> Bool {
        guard DialogueCachedTrack.isValidKey(key) else { throw DialogueCachedTrack.invalid }
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try !db.query("SELECT 1 FROM cached_tracks WHERE pcm_key=? LIMIT 1", [.text(key)]) { $0.integer(0) }.isEmpty
    }

    func preferredTrack(catalogueText: String, spokenText: String, originalSpeakerID: String,
                        language: AppLanguage, routeKey: String? = nil) throws -> DialogueCachedTrack? {
        try preferredTrack(catalogueText: catalogueText, spokenText: spokenText, originalSpeakerID: originalSpeakerID,
                           language: language, routeKey: routeKey, context: nil)
    }

    func preferredTrack(catalogueText: String, spokenText: String, originalSpeakerID: String, language: AppLanguage,
                        previousDialogue: String?, compactPauses: Bool, characterID: String? = nil) throws -> DialogueCachedTrack? {
        try preferredTrack(catalogueText: catalogueText, spokenText: spokenText, originalSpeakerID: originalSpeakerID,
                           language: language, routeKey: nil, context: (previousDialogue, compactPauses), characterID: characterID)
    }

    private func preferredTrack(catalogueText: String, spokenText: String, originalSpeakerID: String, language: AppLanguage,
                                routeKey: String?, context: (String?, Bool)?, characterID: String? = nil) throws -> DialogueCachedTrack? {
        let db = try DialogueDatabase(file.path, readOnly: true)
        var sql = "SELECT " + Self.trackColumns + """
             FROM cached_tracks t WHERE t.language=? AND t.catalogue_text=? AND t.spoken_text=?
             AND t.original_speaker=? AND t.route_key>?
            """
        var values: [DialogueSQLValue] = [.text(language.rawValue), .text(catalogueText), .text(spokenText), .text(originalSpeakerID), .text(DialogueCachedTrack.importBound)]
        sql += " AND (json_extract(t.tuning,'$.characterID') IS NULL OR json_extract(t.tuning,'$.characterID')=?)"
        values.append(.optional(characterID))
        if let routeKey {
            sql += " AND t.route_key=?"
            values.append(.text(routeKey))
        }
        if let (previous, compact) = context {
            sql += " ORDER BY (json_extract(t.tuning,'$.characterID') IS NOT NULL) DESC, (t.previous_dialogue IS ? AND t.compact_pauses=?) DESC"
            values += [.optional(previous), .integer(compact ? 1 : 0)]
        }
        let matches = try db.query(sql + " LIMIT 2", values, Self.readTrack)
        guard let first = matches.first, first.tuning != nil else { return nil }
        if matches.count == 1 || first.characterID != matches[1].characterID { return first }
        guard let (previous, compact) = context,
              first.previousDialogue == previous, first.compactPauses == compact,
              matches[1].previousDialogue != previous || matches[1].compactPauses != compact else { return nil }
        return first
    }

    func legacyAudioPhrases(afterID: Int64, limit: Int, recordedOnly: Bool) throws -> [DialoguePhrase] {
        guard limit > 0 else { return [] }
        let db = try DialogueDatabase(file.path, readOnly: true)
        // Each ordered branch advances from the last phrase ID using its existing phrase index.
        // UNION merges the four ordered ID streams before joining to the catalogue.
        let tables = recordedOnly ? ["events"] : ["source_rows", "manual", "source_manual", "events"]
        let candidates = tables.map { table in
            let speakerFilter = recordedOnly ? "" : " AND s.speaker IS NOT NULL"
            return """
                SELECT DISTINCT s.phrase FROM \(table) s WHERE s.phrase>?1 \(speakerFilter)
                AND NOT EXISTS(SELECT 1 FROM catalogue_state c WHERE c.phrase=s.phrase AND c.visible=0)
                """
        }.joined(separator: " UNION ")
        return try db.query("""
            SELECT p.id,p.language,p.text FROM (\(candidates) ORDER BY 1 LIMIT ?2) AS c CROSS JOIN phrases p
            WHERE p.id=c.phrase ORDER BY c.phrase
            """, [.integer(afterID), .integer(Int64(limit))]) { row in
                guard let language = AppLanguage(rawValue: row.string(1)) else { throw DialogueCachedTrack.invalid }
                return DialoguePhrase(id: row.integer(0), language: language, text: row.string(2), speakers: [], sources: [])
            }
    }

    @discardableResult
    func saveTrack(_ track: DialogueCachedTrack, replacing old: DialogueCachedTrack? = nil,
                   for phrase: DialoguePhrase? = nil) throws -> Bool {
        try track.validate()
        let db = try DialogueDatabase(file.path)
        return try db.transaction {
            if let phrase {
                guard track.catalogueText.utf8.elementsEqual(phrase.text.utf8), track.speaker.language == phrase.language,
                      try Self.contains(phrase, in: db) else { throw Self.trackChanged }
                if old == nil, !track.isImported, track.tuning != nil,
                   try !db.query("SELECT 1 FROM cached_tracks WHERE language=? AND catalogue_text=? AND route_key>? LIMIT 1",
                                 [.text(phrase.language.rawValue), .text(phrase.text), .text(DialogueCachedTrack.importBound)], { $0.integer(0) }).isEmpty {
                    return false
                }
            }
            if let old {
                guard old.catalogueText.utf8.elementsEqual(track.catalogueText.utf8),
                      old.speaker.language == track.speaker.language else { throw Self.trackChanged }
                if track.isImported && !old.isImported {
                    // Changing routes must not displace another import or lose the old row on conflict.
                    guard phrase != nil, try Self.currentTrack(track, in: db) == nil else { throw Self.trackChanged }
                } else {
                    guard old.routeKey == track.routeKey, old.spokenText == track.spokenText,
                          old.originalSpeakerID == track.originalSpeakerID else { throw Self.trackChanged }
                }
                guard try Self.currentTrack(old, in: db) == old else { throw Self.trackChanged }
                if old == track { return false }
                try db.run("DELETE FROM cached_tracks AS t WHERE " + Self.trackRoute, Self.routeValues(old))
            }
            let tuning = try track.tuning.map { String(decoding: try JSONEncoder().encode(RecordedVoiceSettings(tuning: $0, characterID: track.characterID, importedFilename: track.importedFilename)), as: UTF8.self) }
            // A late cache hit or preparation completion must preserve a track manually replaced in the meantime.
            try db.run("""
                INSERT INTO cached_tracks(language,catalogue_text,route_key,pcm_key,spoken_text,speaker,title,backend,
                  previous_dialogue,compact_pauses,tuning,original_speaker) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(language,catalogue_text,route_key) DO NOTHING
                """, Self.routeValues(track) + [.text(track.key), .text(track.spokenText), .text(track.speaker.rawValue),
                                                .text(track.speaker.title), .text(track.speaker.backend.rawValue),
                                                .optional(track.previousDialogue), .integer(track.compactPauses ? 1 : 0),
                                                .optional(tuning), .text(track.originalSpeakerID)])
            if sqlite3_changes(db.db) != 0 { return true }
            if track.tuning != nil {
                guard try Self.currentTrack(track, in: db) == track else { throw Self.trackChanged }
            }
            return false
        }
    }

    func deleteTrack(_ track: DialogueCachedTrack, for phrase: DialoguePhrase? = nil) throws {
        let db = try DialogueDatabase(file.path)
        try db.transaction {
            if let phrase {
                guard phrase.text.utf8.elementsEqual(track.catalogueText.utf8), phrase.language == track.speaker.language,
                      try Self.contains(phrase, in: db) else { throw Self.trackChanged }
            }
            guard try Self.currentTrack(track, in: db) == track else { throw Self.trackChanged }
            try db.run("DELETE FROM cached_tracks AS t WHERE " + Self.trackRoute, Self.routeValues(track))
        }
    }
}

struct RecordingConflict: Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let language: AppLanguage
        let text: String

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.language == rhs.language && lhs.text.utf8.elementsEqual(rhs.text.utf8)
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(language)
            hasher.combine(text)
        }
    }
    let id: ID
    let local: [DialogueCachedTrack]
    let incoming: [DialogueCachedTrack]
}

extension DialogueStore {
    static func recordingConflicts(local: URL, package: URL) throws -> [RecordingConflict] {
        let database = local.appending(path: filename)
        guard FileManager.default.fileExists(atPath: database.path) else { return [] }
        let db = try DialogueDatabase(database.path, readOnly: true)
        try db.run("ATTACH DATABASE ? AS incoming", [.text(package.appending(path: filename).path)])
        guard try !db.query("SELECT 1 FROM main.sqlite_schema WHERE name='cached_tracks'", [], { $0.integer(0) }).isEmpty,
              try !db.query("SELECT 1 FROM incoming.sqlite_schema WHERE name='cached_tracks'", [], { $0.integer(0) }).isEmpty
        else { return [] }
        return try db.transaction(write: false) {
            try recordingConflicts(in: db, audio: local.appending(path: "audio"))
        }
    }

    static func recordingConflicts(in db: DialogueDatabase, audio: URL) throws -> [RecordingConflict] {
        func tracks(_ table: String, matching other: String) throws -> [DialogueCachedTrack] {
            try db.query("SELECT " + trackColumns + " FROM " + table + " t WHERE EXISTS(SELECT 1 FROM " + other +
                         " o WHERE o.language=t.language AND o.catalogue_text=t.catalogue_text) ORDER BY t.language,t.catalogue_text,t.route_key") {
                try Task.checkCancellation()
                return try readTrack($0)
            }
        }
        func key(_ track: DialogueCachedTrack) -> RecordingConflict.ID {
            .init(language: track.speaker.language, text: track.catalogueText)
        }
        let local = try tracks("main.cached_tracks", matching: "incoming.cached_tracks").filter {
            FileManager.default.fileExists(atPath: audio.appending(path: $0.key + ".pcm").path)
        }
        guard !local.isEmpty else { return [] }
        let incoming = try tracks("incoming.cached_tracks", matching: "main.cached_tracks")
        let groups = Dictionary(grouping: local, by: key)
        let imported = Dictionary(grouping: incoming, by: key)
        var seen = Set<RecordingConflict.ID>()
        return local.compactMap {
            let id = key($0)
            guard seen.insert(id).inserted, let ours = groups[id], let theirs = imported[id] else { return nil }
            return RecordingConflict(id: id, local: ours, incoming: theirs)
        }
    }
}
