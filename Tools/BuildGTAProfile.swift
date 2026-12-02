import Foundation
@testable import ReaderCore

@main
struct BuildGTAProfile {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 4 else {
            throw DialogueDatabaseError("Expected source profile directory, preferences plist, and release package directory")
        }
        let source = URL(fileURLWithPath: arguments[1], isDirectory: true)
        let preferences = URL(fileURLWithPath: arguments[2])
        let package = URL(fileURLWithPath: arguments[3], isDirectory: true)
        let metadata = source.appendingPathComponent(DialogueSpeakerDirectory.filename)
        let sourceDatabase = source.appendingPathComponent(DialogueStore.filename)
        guard let directory = try DialogueSpeakerDirectory.load(from: metadata),
              directory.source == "gta6-text-lang",
              AppLanguage.allCases.allSatisfy({ language in directory.names.filter { $0.language == language }.count == 109 })
        else { throw DialogueDatabaseError("Expected the verified GTA VI directory with 109 names in each language") }

        let propertyList = try PropertyListSerialization.propertyList(from: Data(contentsOf: preferences), format: nil)
        guard let data = (propertyList as? [String: Any])?[GameWorkspace.key] as? Data else {
            throw DialogueDatabaseError("No saved game workspace in preferences")
        }
        let original = try JSONDecoder().decode(GameWorkspace.self, from: data)
        guard let originalProfile = original.profiles.first(where: { $0.id.uuidString == source.lastPathComponent }),
              originalProfile.recognitionPreset == "GTA VI" else { throw DialogueDatabaseError("Expected a GTA VI source profile") }
        let originalKey = originalProfile.rosterKey
        var originalLibrary = original.characters
        var originalOwners: [DialogueSpeakerDirectory.Key: String] = [:]
        for name in directory.names {
            originalOwners[name.identity] = try originalLibrary.ensureCharacter(named: name.name, language: name.language,
                                                                                in: originalKey)
        }

        let suite = "SubtitleReaderRelease-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let starter = GameWorkspace.load(from: defaults)
        let game = starter.active.rosterKey
        var library = starter.characters
        var owners: [DialogueSpeakerDirectory.Key: String] = [:]
        for name in directory.names {
            owners[name.identity] = try library.ensureCharacter(named: name.name, language: name.language, in: game)
        }

        let result = try makeCatalogue(in: package, from: sourceDatabase, directory: directory, original: originalLibrary,
                                       originalKey: originalKey, originalOwners: originalOwners,
                                       library: &library, game: game, owners: owners)
        let database = package.appendingPathComponent(DialogueStore.filename)
        let roster = library.roster(for: game)
        try DialogueStore.validate(database: database, characters: Dictionary(uniqueKeysWithValues: roster.characters.map { ($0.id, $0.language) }))
        let checkpoint = try DialogueDatabase(database.path)
        guard try checkpoint.query("PRAGMA journal_mode=DELETE", [], { $0.string(0) }) == ["delete"] else {
            throw checkpoint.error()
        }
        let verifiedDirectory = DialogueSpeakerDirectory(version: directory.version, source: directory.source,
                                                         names: directory.names,
                                                         explorer: directory.explorer.filter { result.explorerRows.contains($0.rowIdentity) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(verifiedDirectory).write(to: package.appendingPathComponent(metadata.lastPathComponent))
        _ = try DialogueSpeakerDirectory.load(from: package.appendingPathComponent(metadata.lastPathComponent))
        let transfer = GameTransfer.export(starter.active, library: library, full: true)
        try transfer.encode().write(to: package.appendingPathComponent("profile.json"))
        _ = try GameProfilePackage.manifest(at: package)
        print("Verified speaker associations: Explorer \(result.explorerRows.count); confirmed catalogue matches \(result.history)")
    }

    private static func makeCatalogue(in package: URL, from source: URL, directory: DialogueSpeakerDirectory,
                                      original: CharacterLibrary, originalKey: String,
                                      originalOwners: [DialogueSpeakerDirectory.Key: String],
                                      library: inout CharacterLibrary, game: String, owners: [DialogueSpeakerDirectory.Key: String])
        throws -> (explorerRows: Set<DialogueSpeakerDirectory.Key>, history: Int) {
        let store = try DialogueStore(directory: package)
        let db = try DialogueDatabase(store.file.path, uri: true)
        try db.run("ATTACH DATABASE ? AS original", [.text(source.absoluteString + "?mode=ro")])
        try db.transaction {
            // Build new pages using TSV-owned rows only. OCR-only phrases and event tables stay out of the package.
            try db.run("""
                INSERT INTO phrases(id,language,text,norm,typography,head,tail,size)
                SELECT id,language,text,norm,typography,head,tail,size FROM original.phrases
                WHERE id IN (SELECT phrase FROM original.source_rows WHERE source=?)
                """, [.text(directory.source)])
            try db.run("""
                INSERT INTO source_rows(source,row_id,language,phrase,category)
                SELECT source,row_id,language,phrase,category FROM original.source_rows WHERE source=?
                """, [.text(directory.source)])
        }
        let languages = try db.query("SELECT language,count(*) FROM source_rows GROUP BY language ORDER BY language") {
            "\($0.string(0))=\($0.integer(1))"
        }
        guard languages == ["en=516675", "ru=514592"] else {
            throw DialogueDatabaseError("Unexpected GTA VI TSV import counts: " + languages.joined(separator: ", "))
        }
        print("Pre-indexed TSV rows: " + languages.joined(separator: ", "))
        let originalDatabase = try DialogueDatabase(source.path, readOnly: true)
        let conflictingOwner = try originalDatabase.prepare("""
            SELECT 1 FROM events WHERE phrase=? AND speaker<>?
            UNION ALL SELECT 1 FROM manual WHERE phrase=? AND speaker<>?
            UNION ALL SELECT 1 FROM source_manual WHERE source=? AND row_id=? AND language=? AND speaker<>?
            LIMIT 1
            """)
        let verifiedExplorer = try store.verifiedExplorerRows(directory).compactMap { row, key -> DialogueSpeakerAttribution? in
            guard let owner = owners[key], let entry = library.games[game]?[owner],
                  let originalOwner = originalOwners[key], original.games[originalKey]?[originalOwner]?.status != .blocked
            else { return nil }
            try conflictingOwner.bind([.integer(row.phrase), .text(originalOwner), .integer(row.phrase), .text(originalOwner),
                                       .text(row.source), .text(row.rowID), .text(row.language.rawValue), .text(originalOwner)])
            guard try !conflictingOwner.next() else { return nil }
            return DialogueSpeakerAttribution(row: row, owner: owner, name: entry.label)
        }
        let originalDirectoryIDs = Set(originalOwners.values)
        var verifiedHistory: [DialogueSpeakerAttribution] = []
        for evidence in try DialogueStore.historySpeakerEvidence(file: source) where evidence.row.source == directory.source {
            guard let character = evidence.verifiedCharacter(in: original, game: originalKey, directoryOwners: originalDirectoryIDs)
            else { continue }
            let id = try library.ensureCharacter(named: character.label, language: evidence.row.language, in: game)
            guard let entry = library.games[game]?[id] else { throw DialogueDatabaseError("Missing verified character") }
            verifiedHistory.append(DialogueSpeakerAttribution(row: evidence.row, owner: id, name: entry.label))
        }
        let counts = try store.refreshSpeakerOverlays(explorer: verifiedExplorer, history: verifiedHistory,
                                                      historySource: DialogueStore.bundledHistoryOverlay)
        let explorerRows = Set(verifiedExplorer.map { DialogueSpeakerDirectory.Key(code: $0.row.rowID, language: $0.row.language) })
        guard counts.explorer > 0, counts.explorer == explorerRows.count, counts.history > 0 else {
            throw DialogueDatabaseError("Missing or ambiguous verified speaker associations")
        }
        return (explorerRows, counts.history)
    }
}
