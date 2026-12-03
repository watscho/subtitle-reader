import CryptoKit
import Foundation

struct DialogueSpeakerDirectory: Codable, Sendable {
    struct Key: Hashable, Sendable {
        let code: String
        let language: AppLanguage
    }

    struct Name: Codable, Sendable {
        let key: String
        let language: AppLanguage
        let name: String
        var identity: Key { Key(code: key, language: language) }
    }

    struct ExplorerRow: Codable, Sendable {
        let rowID: String
        let language: AppLanguage
        let key: String
        let sha256: String
        var identity: Key { Key(code: key, language: language) }
        var rowIdentity: Key { Key(code: rowID, language: language) }
    }

    static let filename = "speaker-metadata.json"
    private static let byteLimit = 24 * 1024 * 1024
    let version: Int
    let source: String
    let names: [Name]
    let explorer: [ExplorerRow]

    static func load(from url: URL) throws -> Self? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let invalid = BilingualText("Invalid speaker directory.", "Повреждён справочник говорящих.")
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
              size <= byteLimit else { throw invalid }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: byteLimit + 1), data.count <= byteLimit else { throw invalid }
        let directory = try JSONDecoder().decode(Self.self, from: data)
        let identities = Set(directory.names.map(\.identity))
        guard directory.version == 1, !directory.source.isEmpty, directory.source.count <= 120,
              !DialogueStore.isSpeakerOverlay(directory.source),
              directory.names.count <= 10_000, directory.explorer.count <= 100_000,
              identities.count == directory.names.count,
              directory.names.allSatisfy({
                  !$0.key.isEmpty && $0.key.count <= 128 && !CharacterDialogue.key($0.name).isEmpty &&
                      $0.name.count <= 64 && $0.name.rangeOfCharacter(from: .controlCharacters) == nil
              }),
              directory.explorer.allSatisfy({
                  !$0.rowID.isEmpty && $0.rowID.count <= 256 && identities.contains($0.identity) &&
                      $0.sha256.utf8.count == 64 && $0.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
              }) else { throw invalid }
        return directory
    }
}

struct DialogueSpeakerSource: Sendable {
    let source: String
    let rowID: String
    let language: AppLanguage
    let phrase: Int64
}

struct DialogueHistoryEvidence: Sendable {
    let row: DialogueSpeakerSource
    let owner: String
    let captionName: String?
    let assigned: Bool

    func verifiedCharacter(in library: CharacterLibrary, game: String, directoryOwners: Set<String>) -> GameCharacter? {
        guard let character = library.games[game]?[owner], character.status != .blocked else { return nil }
        if !assigned {
            guard character.status == .approved || directoryOwners.contains(owner),
                  let captionName, library.entry(named: captionName, language: row.language, in: game)?.id == owner
            else { return nil }
        }
        return character
    }
}

struct DialogueSpeakerAttribution: Sendable {
    let row: DialogueSpeakerSource
    let owner: String
    let name: String
}

extension DialogueStore {
    static let explorerOverlay = "Subtitle Reader · GTA VI Explorer"
    static let historyOverlay = "Subtitle Reader · Game history"
    static let bundledHistoryOverlay = "Subtitle Reader · Verified GTA VI"
    private static let overlaySources = [explorerOverlay, historyOverlay, bundledHistoryOverlay]
    static let overlayValues = overlaySources.map(DialogueSQLValue.text)
    static let overlayParameters = overlaySources.map { _ in "?" }.joined(separator: ",")

    static func isSpeakerOverlay(_ source: String) -> Bool { overlaySources.contains(source) }

    func verifiedExplorerRows(_ directory: DialogueSpeakerDirectory, language: AppLanguage? = nil) throws
        -> [(DialogueSpeakerSource, DialogueSpeakerDirectory.Key)] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        return try db.transaction(write: false) {
            let entry = try db.prepare("""
                SELECT s.phrase,p.text FROM source_rows s JOIN phrases p ON p.id=s.phrase
                WHERE s.source=? AND s.row_id=? AND s.language=?
                """)
            return try directory.explorer.compactMap { item in
                try Task.checkCancellation()
                guard language == nil || item.language == language else { return nil }
                try entry.bind([.text(directory.source), .text(item.rowID), .text(item.language.rawValue)])
                guard try entry.next() else { return nil }
                let phrase = entry.integer(0)
                let text = entry.string(1)
                let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
                guard digest == item.sha256 else { return nil }
                return (DialogueSpeakerSource(source: directory.source, rowID: item.rowID, language: item.language,
                                              phrase: phrase), item.identity)
            }
        }
    }

    static func historySpeakerEvidence(file: URL) throws -> [DialogueHistoryEvidence] {
        let db = try DialogueDatabase(file.path, readOnly: true)
        let candidates = try db.query("""
            WITH one_owner AS MATERIALIZED (
                SELECT phrase,min(speaker) AS speaker FROM events WHERE speaker IS NOT NULL
                GROUP BY phrase HAVING count(DISTINCT speaker)=1
            ), one_row AS MATERIALIZED (
                SELECT s.phrase,min(s.source) AS source,min(s.row_id) AS row_id
                FROM one_owner o JOIN source_rows s ON s.phrase=o.phrase WHERE s.source NOT IN (\(overlayParameters))
                GROUP BY s.phrase HAVING count(*)=1
            )
            SELECT DISTINCT s.source,s.row_id,p.language,p.id,e.speaker,e.raw_speaker,e.assigned,e.raw,p.typography
            FROM one_row s JOIN phrases p ON p.id=s.phrase JOIN events e ON e.phrase=s.phrase
            WHERE e.speaker IS NOT NULL
            """, Self.overlayValues) { row -> DialogueHistoryEvidence? in
            guard let language = AppLanguage(rawValue: row.string(2)),
                  row.integer(6) == 1 || Self.typographyKey(Self.phraseKey(row.string(7))) == row.string(8)
            else { return nil }
            return DialogueHistoryEvidence(row: DialogueSpeakerSource(source: row.string(0), rowID: row.string(1),
                                           language: language, phrase: row.integer(3)),
                                           owner: row.string(4), captionName: row.optional(5), assigned: row.integer(6) == 1)
        }
        return candidates.compactMap { $0 }
    }

    func refreshSpeakerOverlays(explorer: [DialogueSpeakerAttribution]?,
                                history: [DialogueSpeakerAttribution],
                                historySource: String = DialogueStore.historyOverlay, language: AppLanguage? = nil) throws -> (explorer: Int, history: Int) {
        precondition(historySource == Self.historyOverlay || historySource == Self.bundledHistoryOverlay)
        let db = try DialogueDatabase(file.path)
        return try db.transaction {
            let insert = try db.prepare("""
                INSERT OR IGNORE INTO source_rows(source,row_id,language,phrase,speaker,raw_speaker,category)
                SELECT ?,s.row_id,s.language,s.phrase,w.owner,?,s.category FROM source_rows s
                CROSS JOIN (SELECT coalesce((SELECT target FROM character_redirects WHERE source=?),?) AS owner) w
                WHERE s.source=? AND s.row_id=? AND s.language=? AND s.phrase=? AND s.speaker IS NULL
                  AND NOT EXISTS (SELECT 1 FROM events e WHERE e.phrase=s.phrase AND e.speaker<>w.owner)
                  AND NOT EXISTS (SELECT 1 FROM manual m WHERE m.phrase=s.phrase AND m.speaker<>w.owner)
                  AND NOT EXISTS (SELECT 1 FROM source_manual m
                                  WHERE m.source=s.source AND m.row_id=s.row_id AND m.language=s.language
                                    AND m.speaker<>w.owner)
                """)
            func replace(_ source: String, with links: [DialogueSpeakerAttribution]) throws -> Int {
                let scope = language == nil ? "source=?" : "source=? AND language=?"
                let args: [DialogueSQLValue] = [.text(source)] + (language.map { [.text($0.rawValue)] } ?? [])
                try db.run("DELETE FROM source_rows WHERE " + scope, args)
                for link in links where language == nil || link.row.language == language {
                    try Task.checkCancellation()
                    try insert.run([.text(source), .text(link.name), .text(link.owner), .text(link.owner),
                                    .text(link.row.source), .text(link.row.rowID), .text(link.row.language.rawValue),
                                    .integer(link.row.phrase)])
                }
                return Int(try db.query("SELECT count(*) FROM source_rows WHERE " + scope, args) { $0.integer(0) }.first ?? 0)
            }
            let explorerCount = try explorer.map { try replace(Self.explorerOverlay, with: $0) } ?? 0
            let historyCount = try replace(historySource, with: history)
            return (explorerCount, historyCount)
        }
    }

    /// Keep an automatic link only while the underlying TSV still has that identity and text.
    static func removeOutdatedSpeakerOverlays(in db: DialogueDatabase) throws {
        try db.run("""
            DELETE FROM source_rows AS a WHERE a.source IN (\(overlayParameters)) AND NOT EXISTS (
                SELECT 1 FROM source_rows s WHERE s.phrase=a.phrase AND s.row_id=a.row_id AND s.language=a.language
                  AND s.source NOT IN (\(overlayParameters))
            )
            """, overlayValues + overlayValues)
    }
}
