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
    var gender: CharacterGender?
    var hiddenFromRoster: Bool?

    var voiceTunings: [String: VoiceTuning]?

    func tuning(for speaker: SubtitleSpeaker) -> VoiceTuning? {
        guard !isHidden, status != .blocked, language == speaker.language,
              let value = voiceTunings?[speaker.rawValue], value.isValid else { return nil }
        return value
    }

    var isHidden: Bool { hiddenFromRoster == true }
}

struct CharacterRoster: Codable {
    var characters: [GameCharacter]
    var defaultVoices: [String: String]
    var importChoices: [String: String]?
}

struct CharacterFilters {
    enum Gender { case all, male, female, unknown }
    enum Assignment { case all, assigned, unassigned }

    var gender = Gender.all
    var assignment = Assignment.all
    var playback: GameCharacter.Playback?
    var search = ""
    var characterID: String?

    func matches(_ entry: GameCharacter, library: CharacterLibrary) -> Bool {
        guard characterID == nil || characterID == entry.id else { return false }
        let effective = library.effectiveGender(entry, in: library.profile)
        switch gender {
        case .male where effective != .male, .female where effective != .female,
             .unknown where effective != nil: return false
        default: break
        }
        if assignment == .assigned && entry.voiceID == nil { return false }
        if assignment == .unassigned && entry.voiceID != nil { return false }
        if let playback {
            if playback == .automatic {
                if (entry.playback ?? .automatic) != .automatic { return false }
            } else if library.playback(for: entry) != playback { return false }
        }
        return search.isEmpty || entry.matchesName(search)
    }
}

extension GameCharacter {
    // Only the roster spelling changes. IDs, raw captions and recognition aliases stay intact.
    private static let latin = CharacterSet(charactersIn: "A"..."Z").union(CharacterSet(charactersIn: "a"..."z"))
    private static let cyrillic = CharacterSet(charactersIn: "\u{0400}"..."\u{052F}")

    var displayName: String {
        let foreign = language == .russian ? Self.latin : Self.cyrillic
        guard label.rangeOfCharacter(from: foreign) != nil else { return label }
        let local = language == .russian ? Self.cyrillic : Self.latin
        if let alias = aliases?.first(where: { $0.rangeOfCharacter(from: local) != nil && $0.rangeOfCharacter(from: foreign) == nil }) {
            return alias
        }
        if language == .russian {
            switch CharacterDialogue.key(label) {
            case "dimez", "the dimez": return "Даймз"
            case "tip dollaz": return "Тип Доллаз"
            default: return label.applyingTransform(StringTransform("Latin-Cyrillic"), reverse: false) ?? label
            }
        }
        return label.applyingTransform(StringTransform("Cyrillic-Latin; Latin-ASCII"), reverse: false) ?? label
    }

    func matchesName(_ search: String) -> Bool {
        label.localizedCaseInsensitiveContains(search) || displayName.localizedCaseInsensitiveContains(search)
            || (aliases?.contains { $0.localizedCaseInsensitiveContains(search) } ?? false)
    }
}

struct CharacterLibrary: Codable {
    static let storageKey = "subtitleGameCharacters.v1"
    private(set) var profile = "GTA VI"
    private(set) var games: [String: [String: GameCharacter]] = ["GTA VI": [:]]
    private var defaultVoices: [String: String] = [:] // Legacy global defaults
    private var voicesByGame: [String: [String: String]]?
    private var recognitionPresets: [String: String]?
    private var importChoicesByGame: [String: [String: String]]?

    func recognitionPreset(for game: String) -> String {
        recognitionPresets?[game] ?? (game == "GTA VI" ? "GTA VI" : "Generic")
    }

    mutating func setRecognitionPreset(_ value: String, for game: String) {
        let previous = recognitionPreset(for: game)
        if recognitionPresets == nil { recognitionPresets = [:] }
        recognitionPresets?[game] = value
        if previous != value { normalizeEntries(for: game) }
    }

    func roster(for game: String) -> CharacterRoster {
        CharacterRoster(characters: (games[game] ?? [:]).values.sorted { $0.id < $1.id },
                        defaultVoices: voicesByGame?[game] ?? [:], importChoices: importChoicesByGame?[game])
    }

    mutating func resetCharacterSettings(in game: String, language: AppLanguage?) -> Int {
        guard var entries = games[game] else { return 0 }
        var changed = 0
        for (id, var entry) in entries where (language == nil || entry.language == language) && !entry.isHidden && (entry.voiceID != nil || entry.playback != nil || entry.gender != nil || entry.voiceTunings != nil) {
            entry.voiceTunings = nil
            entry.voiceID = nil
            entry.playback = nil
            entry.gender = nil
            entries[id] = entry
            changed += 1
        }
        if changed > 0 { games[game] = entries }
        return changed
    }

    @discardableResult
    mutating func removeAllCharacters(in game: String, language: AppLanguage?) -> Int {
        guard var entries = games[game] else { return 0 }
        var removed = 0
        for (id, var entry) in entries where (language == nil || entry.language == language) && !entry.isHidden {
            entry.hiddenFromRoster = true
            entry.status = .pending
            entry.voiceTunings = nil
            entry.voiceID = nil
            entry.playback = nil
            entry.gender = nil
            entries[id] = entry
            removed += 1
        }
        games[game] = entries
        return removed
    }

    @discardableResult
    mutating func showCharacters(_ ids: Set<String>, in game: String) -> Int {
        var shown = 0
        for id in ids where games[game]?[id]?.isHidden == true {
            games[game]?[id]?.hiddenFromRoster = nil
            shown += 1
        }
        return shown
    }

    mutating func installRoster(_ roster: CharacterRoster, for game: String) {
        var entries: [String: GameCharacter] = [:]
        for entry in roster.characters { entries[entry.id] = entry }
        games[game] = entries
        if voicesByGame == nil { voicesByGame = [:] }
        voicesByGame?[game] = roster.defaultVoices
        if importChoicesByGame == nil { importChoicesByGame = [:] }
        importChoicesByGame?[game] = roster.importChoices
        normalizeEntries(for: game)
    }

    /// Rockstar's Only in Leonida cast, with the short labels used in subtitles.
    mutating func installGTAStarterCast(in game: String) {
        let cast = [
            (["Jason", "Jason Duval"], ["Джейсон", "Джейсон Дюваль"]),
            (["Lucia", "Lucia Caminos"], ["Лусия", "Лусия Каминос", "Люсия", "Люсия Каминос"]),
            (["Cal", "Cal Hampton"], ["Кэл", "Кэл Хэмптон"]),
            (["Boobie", "Boobie Ike"], ["Буби", "Буби Айк", "Бубби", "Бубби Айк"]),
            (["Dre'Quan", "Dre'Quan Priest"], ["Дре'куан", "Дре'куан Прист"]),
            (["Bae-Luxe"], ["Бэйлюкс"]),
            (["Roxy", "Roxy Rashad"], ["Рокси", "Рокси Рашад"]),
            (["Raul", "Raul Bautista"], ["Рауль", "Рауль Баутиста"]),
            (["Brian", "Brian Heder"], ["Брайан", "Брайан Хедер"])
        ]
        var entries = games[game] ?? [:]
        for (english, russian) in cast {
            for (language, names) in [(AppLanguage.english, english), (.russian, russian)] {
                let keys = Set(names.map { id($0, language, profile: game) })
                let owners = entries.values.filter { entry in
                    entry.language == language && ([entry.label] + (entry.aliases ?? [])).contains {
                        keys.contains(id($0, language, profile: game))
                    }
                }
                // Ambiguous or previously merged names retain the player's routing.
                guard owners.count <= 1 else { continue }
                let key = id(names[0], language, profile: game)
                var entry = owners.first ?? GameCharacter(id: key, label: names[0], language: language,
                                                          example: "", status: .approved)
                let extraNames = names.filter { id($0, language, profile: game) != entry.id }
                entry.aliases = combinedAliases(entry.aliases, extraNames)
                entries[entry.id] = entry
            }
        }
        games[game] = entries
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              var library = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        if library.voicesByGame == nil {
            library.voicesByGame = library.games.mapValues { _ in library.defaultVoices }
            library.defaultVoices = [:]
        }
        library.normalizeEntries(for: "GTA VI")
        return library
    }

    private mutating func normalizeEntries(for game: String) {
        guard var entries = games[game] else { return }
        // Keep manual decisions. When duplicate records disagree, an explicit block wins.
        func priority(_ entry: GameCharacter) -> Int {
            if entry.status == .blocked { return 3 }
            if entry.voiceID != nil { return 2 }
            return entry.status == .approved ? 1 : 0
        }
        for entry in entries.values.sorted(by: { $0.id < $1.id }) {
            let label = CharacterNames.canonicalLabel(entry.label, profile: recognitionPreset(for: game))
            let key = id(label, entry.language, profile: game)
            guard entry.id != key else { continue }
            entries.removeValue(forKey: entry.id)
            let stored = entries[key]
            if var stored, priority(stored) >= priority(entry) {
                stored.voiceTunings = Self.mergeTunings(stored.voiceTunings, entry.voiceTunings)
                stored.gender = stored.gender ?? entry.gender
                stored.playback = stored.playback ?? entry.playback
                stored.aliases = combinedAliases(stored.aliases, entry.aliases)
                if !entry.isHidden { stored.hiddenFromRoster = nil }
                entries[key] = stored
                continue
            }
            entries[key] = GameCharacter(id: key, label: label, language: entry.language, example: entry.example,
                                         status: entry.status, voiceID: entry.voiceID,
                                         playback: entry.playback ?? stored?.playback,
                                         aliases: combinedAliases(entry.aliases, stored?.aliases),
                                         gender: entry.gender ?? stored?.gender,
                                         hiddenFromRoster: entry.isHidden && stored?.isHidden != false ? true : nil,
                                         voiceTunings: Self.mergeTunings(entry.voiceTunings, stored?.voiceTunings))
        }
        games[game] = entries
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    mutating func removeRoster(for key: String) {
        games.removeValue(forKey: key)
        voicesByGame?.removeValue(forKey: key)
        recognitionPresets?.removeValue(forKey: key)
        importChoicesByGame?.removeValue(forKey: key)
    }

    mutating func selectProfile(_ name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        guard !trimmed.isEmpty else { return }
        profile = games.keys.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ?? trimmed
        if games[profile] == nil { games[profile] = [:] }
    }

    private func id(_ label: String, _ language: AppLanguage, profile: String) -> String {
        language.rawValue + "/" + CharacterDialogue.key(CharacterNames.canonicalLabel(label, profile: recognitionPreset(for: profile)))
    }

    func entry(for line: SubtitleLine) -> GameCharacter? {
        guard let label = line.detectedSpeakerLabel ?? line.speakerLabel else { return nil }
        return entry(named: label, language: line.language, in: line.characterProfile ?? profile)
    }

    func entry(named label: String, language: AppLanguage, in game: String) -> GameCharacter? {
        guard let entries = games[game] else { return nil }
        let key = id(label, language, profile: game)
        // An explicitly resolved alias can also be another character's display name.
        if let owner = importChoicesByGame?[game]?["alias/" + key], owner != key,
           let entry = entries[owner], entry.language == language,
           entry.aliases?.contains(where: { id($0, language, profile: game) == key }) == true {
            return entry
        }
        return entries[key] ?? entries.values.first { entry in
            entry.language == language && (entry.aliases?.contains {
                id($0, language, profile: game) == key
            } ?? false)
        }
    }

    mutating func ensureCharacter(named label: String, language: AppLanguage, in game: String) throws -> String {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !CharacterDialogue.key(name).isEmpty, name.count <= 64,
              name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw BilingualText("Invalid character name.", "Недопустимое имя персонажа.")
        }
        if let entry = entry(named: name, language: language, in: game) {
            showCharacters([entry.id], in: game)
            return entry.id
        }
        let canonical = CharacterNames.canonicalLabel(name, profile: recognitionPreset(for: game))
        let key = id(canonical, language, profile: game)
        games[game, default: [:]][key] = GameCharacter(id: key, label: canonical, language: language, example: "")
        return key
    }

    @discardableResult
    mutating func merge(_ sourceID: String, into targetID: String) -> Bool {
        guard sourceID != targetID, let source = games[profile]?[sourceID],
              var target = games[profile]?[targetID], source.language == target.language else { return false }
        let adopted = ([source.label] + (source.aliases ?? [])).filter {
            id($0, target.language, profile: profile) != targetID
        }
        let adoptedKeys = Set(adopted.map { id($0, target.language, profile: profile) })
        target.aliases = combinedAliases(target.aliases, adopted)
        var entries = games[profile] ?? [:]
        entries[targetID] = target
        entries.removeValue(forKey: sourceID)
        // An imported alias may already override a primary name. A manual merge moves
        // its spellings to the user's chosen target and leaves each spelling one owner.
        for var other in entries.values where other.id != targetID && other.language == target.language {
            guard let aliases = other.aliases else { continue }
            let kept = aliases.filter { !adoptedKeys.contains(id($0, other.language, profile: profile)) }
            if kept.count != aliases.count {
                other.aliases = kept.isEmpty ? nil : kept
                entries[other.id] = other
            }
        }
        games[profile] = entries
        var choices = (importChoicesByGame?[profile] ?? [:]).mapValues { $0 == sourceID ? targetID : $0 }
        for key in adoptedKeys where entries[key] != nil || choices["alias/" + key] != nil {
            choices["alias/" + key] = targetID
        }
        if !choices.isEmpty {
            if importChoicesByGame == nil { importChoicesByGame = [:] }
            importChoicesByGame?[profile] = choices
        }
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
                let key = CharacterDialogue.key(CharacterNames.canonicalLabel(alias, profile: recognitionPreset(for: profile)))
                result[entry.language, default: [:]][key] = entry.label
            }
        }
        return result
    }

    // Only the first confirmed sighting writes to disk. Later frames and repetitions are free.
    @discardableResult
    mutating func discover(_ line: SubtitleLine) -> Bool {
        guard let label = line.detectedSpeakerLabel ?? line.speakerLabel else { return false }
        let game = line.characterProfile ?? profile
        if let existing = entry(for: line) { return showCharacters([existing.id], in: game) > 0 }
        let canonical = CharacterNames.canonicalLabel(label, profile: recognitionPreset(for: game))
        let key = id(canonical, line.language, profile: game)
        games[game, default: [:]][key] = GameCharacter(
            id: key, label: canonical, language: line.language, example: String(line.text.prefix(220)))
        return true
    }

    mutating func setGender(_ gender: CharacterGender?, id: String) {
        games[profile]?[id]?.gender = gender
    }

    func effectiveGender(_ character: GameCharacter, in game: String) -> CharacterGender? {
        character.gender ?? CharacterNames.infer(character.label, profile: recognitionPreset(for: game))
    }

    @discardableResult
    mutating func setStatus(_ status: GameCharacter.Status, id: String) -> Bool {
        guard let entry = games[profile]?[id], !entry.isHidden, entry.status != status else { return false }
        games[profile]?[id]?.status = status
        return true
    }

    @discardableResult
    mutating func setPlayback(_ playback: GameCharacter.Playback, id: String) -> Bool {
        let value = playback == .automatic ? nil : playback
        guard let entry = games[profile]?[id], entry.playback != value else { return false }
        games[profile]?[id]?.playback = value
        return true
    }

    @discardableResult
    mutating func setPlayback(_ playback: GameCharacter.Playback, ids: Set<String>) -> Bool {
        var changed = false
        for id in ids where games[profile]?[id]?.status != .blocked {
            if setPlayback(playback, id: id) { changed = true }
        }
        return changed
    }

    private static func mergeTunings(_ preferred: [String: VoiceTuning]?, _ other: [String: VoiceTuning]?) -> [String: VoiceTuning]? {
        preferred?.merging(other ?? [:]) { existing, _ in existing } ?? other
    }

    mutating func setTuning(_ tuning: VoiceTuning?, for speaker: SubtitleSpeaker, id: String) {
        guard let entry = games[profile]?[id], !entry.isHidden, entry.status != .blocked,
              speaker.language == entry.language, tuning?.isValid != false else { return }
        var values = entry.voiceTunings ?? [:]
        values[speaker.rawValue] = tuning
        games[profile]?[id]?.voiceTunings = values.isEmpty ? nil : values
    }

    @discardableResult
    mutating func assign(_ speaker: SubtitleSpeaker?, id: String) -> Bool {
        guard let entry = games[profile]?[id], !entry.isHidden, entry.status != .blocked,
              speaker == nil || speaker?.language == entry.language,
              entry.status != .approved || entry.voiceID != speaker?.rawValue else { return false }
        games[profile]?[id]?.voiceID = speaker?.rawValue
        games[profile]?[id]?.status = .approved
        return true
    }

    mutating func setDefault(_ speaker: SubtitleSpeaker?, language: AppLanguage, gender: CharacterGender) {
        guard speaker == nil || speaker?.language == language else { return }
        if voicesByGame == nil { voicesByGame = [:] }
        voicesByGame?[profile, default: [:]][language.rawValue + "/" + gender.rawValue] = speaker?.rawValue
    }

    func defaultVoiceID(_ gender: CharacterGender, language: AppLanguage, game: String? = nil) -> String? {
        voicesByGame?[game ?? profile]?[language.rawValue + "/" + gender.rawValue]
    }

    func defaultVoice(_ gender: CharacterGender, language: AppLanguage, available: [SubtitleSpeaker], game: String? = nil) -> SubtitleSpeaker? {
        let stored = defaultVoiceID(gender, language: language, game: game)
        return available.first { $0.rawValue == stored && $0.language == language }
            ?? automaticVoice(gender, language: language, available: available)
    }

    func automaticVoice(_ gender: CharacterGender, language: AppLanguage, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let options = available.lazy.filter { $0.language == language && $0.characterGender == gender }
        return options.first { $0.backend == .qwenDesign } ?? options.first
    }

    func voiceOptions(for character: GameCharacter, in game: String, available: [SubtitleSpeaker]) -> [SubtitleSpeaker] {
        let gender = effectiveGender(character, in: game)
        return available.filter { $0.language == character.language && (gender == nil || $0.characterGender == gender) }
    }

    func playback(for line: SubtitleLine) -> GameCharacter.Playback {
        guard !line.isObjective, let label = line.speakerLabel else { return .foreground }
        let entry = entry(for: line)
        return playback(for: entry?.label ?? label, in: line.characterProfile ?? profile,
                        entry: entry, isNPCInteraction: line.isNPCInteraction)
    }

    func playback(for entry: GameCharacter) -> GameCharacter.Playback {
        playback(for: entry.label, in: profile, entry: entry)
    }

    private func playback(for label: String, in game: String, entry: GameCharacter?,
                          isNPCInteraction: Bool? = nil) -> GameCharacter.Playback {
        if entry?.status == .blocked { return .foreground }
        if isNPCInteraction == true && entry?.playback != .muted { return .foreground }
        if let playback = entry?.playback, playback != .automatic { return playback }
        if isNPCInteraction == false {
            let isGTA = recognitionPreset(for: game) == "GTA VI"
            return isGTA && CharacterNames.isGTACastMember(label) ? .foreground : .background
        }
        return .foreground
    }

    func isPriorityReply(_ line: SubtitleLine) -> Bool {
        guard !line.isObjective, let label = line.speakerLabel else { return false }
        let game = line.characterProfile ?? profile
        let entry = entry(for: line)
        let name = entry?.label ?? label
        guard entry?.status != .blocked,
              playback(for: name, in: game, entry: entry, isNPCInteraction: line.isNPCInteraction) == .foreground else { return false }
        return entry?.playback == .foreground || (recognitionPreset(for: game) == "GTA VI" && CharacterNames.isGTACastMember(name))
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
        guard let character = entry(for: line) else { return fallback }
        return voice(for: character, in: line.characterProfile ?? profile, available: available, fallback: fallback)
    }

    func voice(for character: GameCharacter, in game: String, available: [SubtitleSpeaker], fallback: SubtitleSpeaker?) -> SubtitleSpeaker? {
        guard character.status != .blocked else { return fallback }
        if let personal = available.first(where: { $0.rawValue == character.voiceID && $0.language == character.language }) {
            return personal
        }
        guard let gender = effectiveGender(character, in: game) else { return fallback }
        return defaultVoice(gender, language: character.language, available: available, game: game) ?? fallback
    }
}

extension SubtitleSpeaker {
    var characterGender: CharacterGender? {
        if backend == .macos { return MacSystemVoices.genders[rawValue] }
        switch self {
        case .qwenDesignMaleRussian, .qwenDesignMaleEnglish, .voxMaleRU, .voxMale, .fishMaleRU, .fishMaleEN,
             .aidar, .eugene, .jamie, .ryan: return .male
        case .qwenDesignRussian, .qwenDesignEnglish, .voxFemaleRU, .voxFemale, .fishFemaleRU, .fishFemaleEN,
             .kseniya, .xenia, .alex, .emma, .heart, .bella, .qwenRussian: return .female
        default: return nil // Imported Piper voices can be assigned explicitly.
        }
    }
}
