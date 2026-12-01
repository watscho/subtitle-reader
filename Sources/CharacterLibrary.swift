import Foundation

struct GameCharacter: Codable, Identifiable {
    enum Status: String, Codable, CaseIterable {
        case pending, approved, blocked
    }

    enum Playback: String, Codable, CaseIterable {
        case automatic, foreground, background, muted
    }

    let id: String
    let label: String
    let language: AppLanguage
    let example: String
    var status = Status.pending
    var voiceID: String?
    var playback: Playback?
    var aliases: [String]?
}

struct CharacterLibrary: Codable {
    static let storageKey = "subtitleGameCharacters.v1"
    private(set) var profile = "GTA VI"
    private(set) var games: [String: [String: GameCharacter]] = ["GTA VI": [:]]
    private var defaultVoices: [String: String] = [:]

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              var library = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        library.mergeLegacyGTALabels()
        return library
    }

    private mutating func mergeLegacyGTALabels() {
        guard var entries = games["GTA VI"] else { return }
        // Keep manual decisions. When duplicate records disagree, an explicit block wins.
        func priority(_ entry: GameCharacter) -> Int {
            if entry.status == .blocked { return 3 }
            if entry.voiceID != nil { return 2 }
            return entry.status == .approved ? 1 : 0
        }
        for entry in entries.values.sorted(by: { $0.id < $1.id }) {
            let label = CharacterNames.canonicalLabel(entry.label, profile: "GTA VI")
            let key = id(label, entry.language, profile: "GTA VI")
            guard entry.id != key else { continue }
            entries.removeValue(forKey: entry.id)
            let stored = entries[key]
            if var stored, priority(stored) >= priority(entry) {
                stored.playback = stored.playback ?? entry.playback
                stored.aliases = combinedAliases(stored.aliases, entry.aliases)
                entries[key] = stored
                continue
            }
            entries[key] = GameCharacter(id: key, label: label, language: entry.language, example: entry.example,
                                         status: entry.status, voiceID: entry.voiceID,
                                         playback: entry.playback ?? stored?.playback,
                                         aliases: combinedAliases(entry.aliases, stored?.aliases))
        }
        games["GTA VI"] = entries
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    mutating func selectProfile(_ name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        guard !trimmed.isEmpty else { return }
        profile = games.keys.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ?? trimmed
        if games[profile] == nil { games[profile] = [:] }
    }

    private func id(_ label: String, _ language: AppLanguage, profile: String) -> String {
        language.rawValue + "/" + CharacterDialogue.key(CharacterNames.canonicalLabel(label, profile: profile))
    }

    func entry(for line: SubtitleLine) -> GameCharacter? {
        guard let label = line.speakerLabel else { return nil }
        let game = line.characterProfile ?? profile
        guard let entries = games[game] else { return nil }
        let key = id(label, line.language, profile: game)
        return entries[key] ?? entries.values.first { entry in
            entry.language == line.language && (entry.aliases?.contains {
                id($0, line.language, profile: game) == key
            } ?? false)
        }
    }

    @discardableResult
    mutating func merge(_ sourceID: String, into targetID: String) -> Bool {
        guard sourceID != targetID, let source = games[profile]?[sourceID],
              var target = games[profile]?[targetID], source.language == target.language else { return false }
        target.aliases = combinedAliases(target.aliases, [source.label] + (source.aliases ?? []))
        games[profile]?[targetID] = target
        games[profile]?.removeValue(forKey: sourceID)
        return true
    }

    private func combinedAliases(_ first: [String]?, _ second: [String]?) -> [String]? {
        let labels = Set((first ?? []) + (second ?? []))
        return labels.isEmpty ? nil : labels.sorted()
    }

    func speakerAliases() -> CharacterAliases {
        var result: CharacterAliases = [:]
        for entry in games[profile]?.values ?? [:].values {
            for alias in entry.aliases ?? [] {
                let key = CharacterDialogue.key(CharacterNames.canonicalLabel(alias, profile: profile))
                result[entry.language, default: [:]][key] = entry.label
            }
        }
        return result
    }

    // Only the first confirmed sighting writes to disk. Later frames and repetitions are free.
    @discardableResult
    mutating func discover(_ line: SubtitleLine) -> Bool {
        guard let label = line.speakerLabel, entry(for: line) == nil else { return false }
        let game = line.characterProfile ?? profile
        let canonical = CharacterNames.canonicalLabel(label, profile: game)
        let key = id(canonical, line.language, profile: game)
        games[game, default: [:]][key] = GameCharacter(
            id: key, label: canonical, language: line.language, example: String(line.text.prefix(220)))
        return true
    }

    mutating func setStatus(_ status: GameCharacter.Status, id: String) {
        games[profile]?[id]?.status = status
    }

    mutating func setPlayback(_ playback: GameCharacter.Playback, id: String) {
        games[profile]?[id]?.playback = playback == .automatic ? nil : playback
    }

    mutating func assign(_ speaker: SubtitleSpeaker?, id: String) {
        guard let entry = games[profile]?[id], entry.status != .blocked,
              speaker == nil || speaker?.language == entry.language else { return }
        games[profile]?[id]?.voiceID = speaker?.rawValue
        games[profile]?[id]?.status = .approved
    }

    mutating func setDefault(_ speaker: SubtitleSpeaker?, language: AppLanguage, gender: CharacterGender) {
        guard speaker == nil || speaker?.language == language else { return }
        defaultVoices[language.rawValue + "/" + gender.rawValue] = speaker?.rawValue
    }

    func defaultVoice(_ gender: CharacterGender, language: AppLanguage, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let options = available.filter { $0.language == language }
        let stored = defaultVoices[language.rawValue + "/" + gender.rawValue]
        return options.first { $0.rawValue == stored } ?? options.first { $0.characterGender == gender }
    }

    private static let crowdLabels: Set<String> = [
        "тусовщик", "тусовщица", "местный житель", "местная жительница", "местные жители", "работники",
        "прохожий", "прохожая", "прохожие", "partygoer", "partygoers", "local resident", "local residents",
        "local", "locals", "passerby", "passersby", "pedestrian", "pedestrians", "workers"
    ]

    func playback(for line: SubtitleLine) -> GameCharacter.Playback {
        guard !line.isObjective, let label = line.speakerLabel else { return .foreground }
        let entry = entry(for: line)
        return playback(for: entry?.label ?? label, in: line.characterProfile ?? profile, entry: entry)
    }

    func playback(for entry: GameCharacter) -> GameCharacter.Playback {
        playback(for: entry.label, in: profile, entry: entry)
    }

    private func playback(for label: String, in game: String, entry: GameCharacter?) -> GameCharacter.Playback {
        if let playback = entry?.playback, playback != .automatic { return playback }
        let isCrowd = game == "GTA VI" && Self.crowdLabels.contains(CharacterDialogue.key(label))
        let usesDefaultPriority = entry?.voiceID == nil && (entry == nil || entry?.status == .pending)
        return isCrowd && usesDefaultPriority ? .background : .foreground
    }

    func isBackgroundRole(_ line: SubtitleLine) -> Bool {
        playback(for: line) == .background
    }

    func canSpeak(_ line: SubtitleLine, backgroundEnabled: Bool = true) -> Bool {
        switch playback(for: line) {
        case .muted: false
        case .background: backgroundEnabled
        case .foreground, .automatic: true
        }
    }

    func voice(for line: SubtitleLine, available: [SubtitleSpeaker], fallback: SubtitleSpeaker?) -> SubtitleSpeaker? {
        guard canSpeak(line) else { return nil }
        guard let character = entry(for: line), character.status != .blocked else { return fallback }
        if let personal = available.first(where: { $0.rawValue == character.voiceID && $0.language == line.language }) {
            return personal
        }
        guard let gender = CharacterNames.infer(character.label, profile: line.characterProfile ?? profile) else { return fallback }
        return defaultVoice(gender, language: line.language, available: available) ?? fallback
    }
}

extension SubtitleSpeaker {
    var characterGender: CharacterGender? {
        switch self {
        case .qwenDesignMaleRussian, .qwenDesignMaleEnglish, .voxMaleRU, .voxMale, .fishMaleRU, .fishMaleEN,
             .aidar, .eugene, .jamie, .ryan: return .male
        case .qwenDesignRussian, .qwenDesignEnglish, .voxFemaleRU, .voxFemale, .fishFemaleRU, .fishFemaleEN,
             .kseniya, .xenia, .alex, .emma, .heart, .bella, .qwenRussian: return .female
        default: return nil // Imported Piper voices can be assigned explicitly.
        }
    }
}
