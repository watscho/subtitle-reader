import Foundation

/// A shared character carries only routing information. Dialogue samples stay in a full profile.
struct SharedCharacter: Codable {
    let label: String
    let language: AppLanguage
    let status: GameCharacter.Status
    let aliases: [String]?
    let gender: CharacterGender?
    let voiceID: String?
    let playback: GameCharacter.Playback?

    let voiceTunings: [String: VoiceTuning]?

    init(_ entry: GameCharacter) {
        label = entry.label
        language = entry.language
        status = entry.status
        aliases = entry.aliases
        gender = entry.gender
        voiceID = entry.voiceID
        voiceTunings = entry.voiceTunings
        playback = entry.playback
    }

    var entry: GameCharacter {
        GameCharacter(id: "", label: label, language: language, example: "", status: status,
                      voiceID: voiceID, playback: playback, aliases: aliases, gender: gender, voiceTunings: voiceTunings)
    }
}

struct CharacterPack: Codable {
    var characters: [SharedCharacter]
    var rule: SpeakerRule
}

struct FullGameCopy: Codable {
    var profile: GameProfile
    var roster: CharacterRoster

    func template(options: ProfileExportOptions, reading: Bool) -> GameProfile {
        var game = profile
        game.readyProfileID = nil
        if !reading {
            game.adoptReadingSettings(from: GameProfile(name: profile.name, rosterKey: "", recognitionPreset: profile.recognitionPreset,
                                                       settings: ProfileVoiceSettings(VoiceSettings()), mode: .game, prioritizeCast: true))
        }
        if !options.screen {
            game.capture = nil
            game.requiresSourceConfirmation = false
            game.remotePlay = false
        }
        return game
    }
}

enum GameTransfer {
    case characterPack(CharacterPack)
    case fullProfile(FullGameCopy)

    private enum Kind: String, Codable { case characterPack, fullProfile }
    private struct Envelope: Codable {
        let version: Int
        let type: Kind
        let characterPack: CharacterPack?
        let fullProfile: FullGameCopy?
    }

    static let maxBytes = 16 * 1024 * 1024

    static func export(_ profile: GameProfile, library: CharacterLibrary, full: Bool) -> Self {
        let roster = library.roster(for: profile.rosterKey)
        if full { return .fullProfile(FullGameCopy(profile: profile, roster: roster)) }
        return .characterPack(CharacterPack(characters: roster.characters.filter { !$0.isHidden }.map(SharedCharacter.init),
                                           rule: profile.rule))
    }

    func encode(sizeLimit: Int? = Self.maxBytes) throws -> Data {
        let envelope: Envelope
        switch self {
        case .characterPack(let pack):
            envelope = Envelope(version: 1, type: .characterPack, characterPack: pack, fullProfile: nil)
        case .fullProfile(let copy):
            envelope = Envelope(version: 1, type: .fullProfile, characterPack: nil, fullProfile: copy)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(envelope)
        if let sizeLimit, data.count > sizeLimit {
            throw BilingualText("The file exceeds the 16 MB import limit.", "Файл превышает лимит импорта в 16 МБ.")
        }
        return data
    }

    static func read(from url: URL) throws -> Self {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try decode(handle.read(upToCount: maxBytes + 1) ?? Data())
    }

    static func decode(_ data: Data, sizeLimit: Int? = maxBytes) throws -> Self {
        let invalid = BilingualText("Invalid or unsupported game file.", "Повреждённый или неподдерживаемый файл игры.")
        guard sizeLimit.map({ data.count <= $0 }) ?? true, let file = try? JSONDecoder().decode(Envelope.self, from: data),
              file.version == 1 else { throw invalid }
        let result: Self
        let entries: [GameCharacter]
        switch (file.type, file.characterPack, file.fullProfile) {
        case (.characterPack, let pack?, nil):
            guard pack.rule.isValid else { throw invalid }
            entries = pack.characters.map(\.entry)
            result = .characterPack(pack)
        case (.fullProfile, nil, let copy?):
            let validKeys = Set(AppLanguage.allCases.flatMap { language in
                CharacterGender.allCases.map { language.rawValue + "/" + $0.rawValue }
            })
            guard copy.profile.isValid, copy.profile.rule.isValid,
                  copy.roster.defaultVoices.allSatisfy({ validKeys.contains($0.key) && validID($0.value) })
            else { throw invalid }
            entries = copy.roster.characters
            result = .fullProfile(copy)
        default: throw invalid
        }
        var canonicalNames = Set<String>()
        for entry in entries {
            guard validLabel(entry.label), (entry.aliases ?? []).allSatisfy(validLabel),
                  entry.voiceID.map(validID) ?? true, entry.example.count <= 220,
                  entry.voiceTunings?.allSatisfy({ validID($0.key) && $0.value.isValid }) != false,
                  canonicalNames.insert(entry.language.rawValue + "/" + CharacterDialogue.key(entry.label)).inserted
            else { throw invalid }
        }
        return result
    }

    private static func validLabel(_ label: String) -> Bool {
        !CharacterDialogue.key(label).isEmpty && label.count <= 64
            && label.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private static func validID(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 256 && value.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

struct RosterImportPlan {
    struct Conflict: Identifiable {
        let id: String
        let spelling: String
        let language: AppLanguage
        let owners: [String]
        let previous: String?
    }

    let characterIDs: [String: String]
    let added: [GameCharacter]
    let conflicts: [Conflict]
    let roster: CharacterRoster?
    private let entries: [String: GameCharacter]

    init(existing: CharacterRoster, incoming: [GameCharacter], preset: String, choices: [String: String] = [:]) {
        func canonical(_ name: String) -> String { CharacterNames.canonicalLabel(name, profile: preset) }
        func key(_ name: String, _ language: AppLanguage) -> String {
            language.rawValue + "/" + CharacterDialogue.key(canonical(name))
        }
        var entries: [String: GameCharacter] = [:]
        var claims: [String: Set<String>] = [:]
        var spellings: [String: String] = [:]
        func claim(_ alias: String, language: AppLanguage, for id: String) {
            let aliasID = key(alias, language)
            guard aliasID != id else { return }
            claims[aliasID, default: []].insert(id)
            if spellings[aliasID] == nil { spellings[aliasID] = alias }
        }
        var conflicts: [Conflict] = []
        var savedChoices = existing.importChoices ?? [:]
        var hasUnresolved = false
        func owner(_ candidates: Set<String>, prefix: String, name: String, language: AppLanguage) -> String? {
            guard candidates.count > 1 else { return candidates.first }
            let conflictID = prefix + key(name, language)
            let previous = savedChoices[conflictID].flatMap { candidates.contains($0) ? $0 : nil }
            conflicts.append(Conflict(id: conflictID, spelling: name, language: language, owners: candidates.sorted(), previous: previous))
            guard let selected = choices[conflictID] ?? previous, candidates.contains(selected) else {
                hasUnresolved = true
                return nil
            }
            savedChoices[conflictID] = selected
            return selected
        }

        for entry in existing.characters {
            entries[entry.id] = entry
            for alias in entry.aliases ?? [] { claim(alias, language: entry.language, for: entry.id) }
        }
        let localNames = Set(entries.keys)
        let localClaims = claims
        // An inverse match can establish identity only when the incoming pack itself
        // assigns that spelling to a single character, including its primary names.
        var incomingOwners: [String: Set<String>] = [:]
        for entry in incoming {
            let primary = key(entry.label, entry.language)
            for spelling in [entry.label] + (entry.aliases ?? []) {
                incomingOwners[key(spelling, entry.language), default: []].insert(primary)
            }
        }
        var ids: [String: String] = [:]
        var added: [GameCharacter] = []
        for entry in incoming {
            let nameID = key(entry.label, entry.language)
            let aliases = entry.aliases ?? []
            let target: String
            if localNames.contains(nameID) {
                target = nameID
            } else {
                // A shared spelling alone is insufficient to identify a character. A primary
                // name matching an alias in either direction can link the imported identity.
                let direct = localClaims[nameID] ?? []
                let inverse = aliases.map { key($0, entry.language) }.filter { incomingOwners[$0]?.count == 1 }
                let matches = direct.union(localNames.intersection(inverse))
                if matches.isEmpty { target = nameID }
                else {
                    guard let chosen = owner(matches, prefix: "character/", name: entry.label, language: entry.language)
                    else { continue }
                    target = chosen
                }
            }
            if !entry.id.isEmpty { ids[entry.id] = target }
            if entries[target] == nil {
                let new = GameCharacter(id: target, label: canonical(entry.label), language: entry.language,
                                        example: entry.example, status: entry.status, voiceID: entry.voiceID,
                                        playback: entry.playback, gender: entry.gender,
                                        hiddenFromRoster: entry.hiddenFromRoster, voiceTunings: entry.voiceTunings)
                entries[target] = new
                added.append(new)
            } else if !entry.isHidden {
                entries[target]?.hiddenFromRoster = nil
            }
            claim(entry.label, language: entry.language, for: target)
            for alias in aliases { claim(alias, language: entry.language, for: target) }
        }

        var aliasesByOwner: [String: [String]] = [:]
        for aliasID in claims.keys.sorted() {
            guard var candidates = claims[aliasID], let spelling = spellings[aliasID],
                  let language = candidates.compactMap({ entries[$0]?.language }).first else { continue }
            if entries[aliasID] != nil { candidates.insert(aliasID) }
            guard let chosen = owner(candidates, prefix: "alias/", name: spelling, language: language),
                  chosen != aliasID else { continue }
            aliasesByOwner[chosen, default: []].append(spelling)
        }
        let updated = entries.values.map { entry in
            var result = entry
            result.aliases = aliasesByOwner[entry.id]?.sorted()
            return result
        }.sorted { $0.id < $1.id }
        characterIDs = ids
        self.added = added
        self.entries = entries
        self.conflicts = conflicts
        self.roster = hasUnresolved ? nil : CharacterRoster(characters: updated, defaultVoices: existing.defaultVoices,
                                                          importChoices: savedChoices.isEmpty ? nil : savedChoices)
    }

    func label(for id: String) -> String { entries[id]?.label ?? id }
}
