import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let subtitleReaderProfile = UTType(exportedAs: "local.subtitlesreader.game-profile", conformingTo: .package)
}

/// A Finder package keeps the legacy JSON manifest small and streams the much larger database and PCM files.
enum GameProfilePackage {
    static let fileExtension = "srprofile"
    private static let manifestName = "profile.json"
    private static let audioName = "audio"
    private static let bundledMarker = ".bundled-catalogue"
    private static let invalid = BilingualText("Incomplete or invalid game profile package.",
                                               "Неполная или повреждённая копия игрового профиля.")
    private static let files = FileManager.default

    static var bundledGTA: URL? { Bundle.main.url(forResource: "GTA VI", withExtension: fileExtension) }

    private static func check(_ url: URL, directory: Bool) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, (directory ? values.isDirectory : values.isRegularFile) == true else {
            throw invalid
        }
    }

    static func manifest(at package: URL) throws -> GameTransfer {
        try check(package, directory: true)
        let file = package.appendingPathComponent(manifestName)
        try check(file, directory: false)
        let transfer = try GameTransfer.decode(Data(contentsOf: file, options: .mappedIfSafe), sizeLimit: nil)
        guard case .fullProfile = transfer else { throw invalid }
        return transfer
    }

    private static func copyAudio(from source: URL, to destination: URL, importing: Bool, required: Set<String>, indexedOnly: Bool = false) throws {
        try files.createDirectory(at: destination, withIntermediateDirectories: false)
        if indexedOnly && required.isEmpty { return }
        if !importing && !files.fileExists(atPath: source.path) {
            guard required.isEmpty else { throw invalid }
            return
        }
        try check(source, directory: true)
        let entries = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                                                    options: [.skipsHiddenFiles])
        var missing = required
        for url in entries {
            try Task.checkCancellation()
            // Validation reads every file. Without a pool their contents stay in memory until the whole library is copied.
            try autoreleasepool {
                let name = url.deletingPathExtension().lastPathComponent
                if indexedOnly && !required.contains(name) { return }
                guard url.pathExtension == "pcm", DialogueCachedTrack.isValidKey(name) else { throw invalid }
                try check(url, directory: false)
                let out = destination.appendingPathComponent(url.lastPathComponent)
                try files.copyItem(at: url, to: out)
                try check(out, directory: false)
                try DialogueAudioFile.validate(out)
                missing.remove(name)
            }
        }
        guard missing.isEmpty else { throw invalid }
    }

    private static func stage(beside destination: URL, _ write: (URL) throws -> Void) throws -> URL {
        let parent = destination.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".dialogue-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            try write(staging)
            return staging
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    static func export(_ transfer: GameTransfer, snapshot: URL, audio: URL,
                       speakerDirectory: URL? = nil, options: ProfileExportOptions = .full, to destination: URL) throws {
        guard case .fullProfile(let copy) = transfer else { throw invalid }
        let staging = try stage(beside: destination) { directory in
            try transfer.encode(sizeLimit: nil).write(to: directory.appendingPathComponent(manifestName))
            let database = directory.appendingPathComponent(DialogueStore.filename)
            try files.copyItem(at: snapshot, to: database)
            try check(database, directory: false)
            let required = try validate(database, with: copy.roster)
            try copyAudio(from: audio, to: directory.appendingPathComponent(audioName), importing: false, required: required,
                          indexedOnly: !options.includesAllData)
            if options.characters && options.catalogue, let speakerDirectory { try copySpeakerDirectory(from: speakerDirectory, into: directory) }
        }
        defer { try? files.removeItem(at: staging) }
        if destination.pathExtension.lowercased() == ProfileArchive.fileExtension {
            try ProfileArchive.write(package: staging, to: destination)
        } else if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: staging)
        } else {
            try files.moveItem(at: staging, to: destination)
        }
    }

    static func restore(from package: URL, expected: GameTransfer, roster: CharacterRoster, options: ProfileExportOptions = .full, to newDirectory: URL) throws {
        let transfer = try manifest(at: package)
        guard try transfer.encode(sizeLimit: nil) == expected.encode(sizeLimit: nil) else { throw invalid }
        let staging = try stage(beside: newDirectory) { directory in
            let database = package.appendingPathComponent(DialogueStore.filename)
            try check(database, directory: false)
            let copy = directory.appendingPathComponent(DialogueStore.filename)
            try files.copyItem(at: database, to: copy)
            try check(copy, directory: false)
            if !options.includesAllData {
                try DialogueStore.validate(database: copy)
                // Older archives may lack optional tables. Upgrade only the private copy.
                _ = try DialogueStore(directory: directory)
                try options.filter(snapshot: copy)
            }
            let required = try validate(copy, with: roster)
            try copyAudio(from: package.appendingPathComponent(audioName), to: directory.appendingPathComponent(audioName),
                          importing: true, required: required, indexedOnly: !options.includesAllData)
            if options.characters && options.catalogue {
                try copySpeakerDirectory(from: package.appendingPathComponent(DialogueSpeakerDirectory.filename), into: directory)
            }
        }
        defer { try? files.removeItem(at: staging) }
        try files.moveItem(at: staging, to: newDirectory)
    }

    /// The signed app bundle contains a validated, standalone catalogue. Publish the local copy as one directory.
    static func installBundledCatalogue(from package: URL, to destination: URL) throws -> CharacterRoster? {
        if files.fileExists(atPath: destination.path) {
            // Recover if the directory was published just before an interrupted preferences write.
            guard files.fileExists(atPath: destination.appendingPathComponent(bundledMarker).path) else { return nil }
        }
        guard case .fullProfile(let copy) = try manifest(at: package),
              copy.profile.rosterKey == "GTA VI", copy.profile.recognitionPreset == "GTA VI" else { throw invalid }
        if !files.fileExists(atPath: destination.path) {
            let staging = try stage(beside: destination) { directory in
                for name in [DialogueStore.filename, DialogueSpeakerDirectory.filename] {
                    let source = package.appendingPathComponent(name)
                    try check(source, directory: false)
                    try files.copyItem(at: source, to: directory.appendingPathComponent(name))
                }
                try Data().write(to: directory.appendingPathComponent(bundledMarker))
            }
            defer { try? files.removeItem(at: staging) }
            try files.moveItem(at: staging, to: destination)
        }
        return copy.roster
    }

    private static func copySpeakerDirectory(from source: URL, into destination: URL) throws {
        if try DialogueSpeakerDirectory.load(from: source) != nil {
            try files.copyItem(at: source, to: destination.appendingPathComponent(DialogueSpeakerDirectory.filename))
        }
    }

    private static func validate(_ database: URL, with roster: CharacterRoster) throws -> Set<String> {
        let characters = Dictionary(roster.characters.map { ($0.id, $0.language) }, uniquingKeysWith: { first, _ in first })
        return try DialogueStore.validate(database: database, characters: characters)
    }
}

struct ProfileExportOptions: Equatable, Sendable {
    var characters = true
    var recordings = true
    var catalogue = false
    var history = false
    var screen = false

    static let full = Self(catalogue: true, history: true, screen: true)
    var includesAllData: Bool { characters && recordings && catalogue && history }
    var isEmpty: Bool { !characters && !recordings && !catalogue && !history && !screen }

    func transfer(game: GameProfile, roster: CharacterRoster) -> GameTransfer {
        var profile = game
        profile.readyProfileID = nil
        var cast = roster
        if !screen {
            profile.capture = nil
            profile.requiresSourceConfirmation = false
            profile.remotePlay = false
        }
        if !characters {
            cast = CharacterRoster(characters: [], defaultVoices: [:])
        } else if !history {
            for i in cast.characters.indices { cast.characters[i].example = "" }
        }
        return .fullProfile(FullGameCopy(profile: profile, roster: cast))
    }

    /// Only edit the private backup. Rebuild it so deleted OCR strings cannot survive in free pages.
    func filter(snapshot: URL) throws {
        guard !includesAllData else { return }
        let db = try DialogueDatabase(snapshot.path)
        try db.transaction {
            if !recordings { try db.execute("DELETE FROM cached_tracks") }
            if !characters {
                try db.execute("""
                    DELETE FROM character_redirects;
                    DELETE FROM pending_roster;
                    DELETE FROM manual;
                    DELETE FROM source_manual;
                    UPDATE source_rows SET speaker=NULL,raw_speaker=NULL;
                    UPDATE events SET speaker=NULL,raw_speaker=NULL,assigned=0;
                    UPDATE cached_tracks SET tuning=json_remove(tuning,'$.characterID') WHERE tuning IS NOT NULL;
                    """)
            }
            if !history {
                if characters {
                    // Preserve cast links for recordings that only had a speaker in session history.
                    try db.execute("""
                        INSERT OR IGNORE INTO manual(phrase,speaker)
                        SELECT DISTINCT e.phrase,e.speaker FROM events e WHERE e.speaker IS NOT NULL
                        AND NOT EXISTS(SELECT 1 FROM source_rows s WHERE s.phrase=e.phrase AND s.speaker=e.speaker)
                        AND NOT EXISTS(SELECT 1 FROM source_manual m WHERE m.phrase=e.phrase AND m.speaker=e.speaker)
                        """)
                }
                try db.execute("DELETE FROM events; UPDATE cached_tracks SET previous_dialogue=NULL")
            }
            try db.execute("CREATE TEMP TABLE selected(phrase INTEGER PRIMARY KEY)")
            if catalogue {
                try db.execute("INSERT INTO selected SELECT id FROM phrases p WHERE \(DialogueStore.catalogueVisible)")
            }
            if recordings {
                try db.execute("""
                    INSERT OR IGNORE INTO selected SELECT p.id FROM cached_tracks t
                    JOIN phrases p ON p.language=t.language AND p.text=t.catalogue_text
                    """)
            }
            for table in ["manual", "source_manual", "source_rows"] {
                try db.execute("DELETE FROM \(table) WHERE phrase NOT IN (SELECT phrase FROM selected)")
            }
            try db.execute("""
                DELETE FROM catalogue_state;
                INSERT INTO catalogue_state SELECT phrase,1 FROM selected;
                INSERT OR IGNORE INTO catalogue_state SELECT DISTINCT phrase,0 FROM events;
                DELETE FROM phrases WHERE id NOT IN (SELECT phrase FROM catalogue_state);
                """)
        }
        try db.execute("VACUUM")
    }
}
