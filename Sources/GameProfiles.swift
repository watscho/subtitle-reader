import Foundation

struct ProfileVoiceSettings: Codable {
    var russianVoiceID: String
    var englishVoiceID: String
    var speed: Double
    var qwenSpeed: Double
    var voxSpeed: Double
    var fishSpeed: Double
    var volume: Double
    var backgroundVolume: Double

    init(_ value: VoiceSettings) {
        russianVoiceID = value.russianSpeaker.rawValue
        englishVoiceID = value.englishSpeaker.rawValue
        speed = value.speed
        qwenSpeed = value.speed(for: .gameQwen)
        voxSpeed = value.speed(for: .voxcpm2)
        fishSpeed = value.speed(for: .fish)
        volume = value.volume
        backgroundVolume = value.backgroundVolume
    }

    func resolve(with speakers: [SubtitleSpeaker]) -> VoiceSettings {
        var settings = VoiceSettings(speed: speed, volume: volume)
        settings.setSpeed(qwenSpeed, for: .gameQwen)
        settings.setSpeed(voxSpeed, for: .voxcpm2)
        settings.setSpeed(fishSpeed, for: .fish)
        settings.setBackgroundVolume(backgroundVolume)
        for language in AppLanguage.allCases {
            let id = language == .russian ? russianVoiceID : englishVoiceID
            if let voice = speakers.first(where: { $0.language == language && $0.rawValue == id }) {
                settings.select(voice)
            }
        }
        return settings
    }

    var isValid: Bool {
        [speed, qwenSpeed, voxSpeed, fishSpeed].allSatisfy(VoiceSettings.speedRange.contains)
            && VoiceSettings.volumeRange.contains(volume)
            && VoiceSettings.backgroundVolumeRange.contains(backgroundVolume)
            && [russianVoiceID, englishVoiceID].allSatisfy { !$0.isEmpty && $0.count <= 256 }
    }
}

struct SavedGameWindow: Codable {
    var bundleID: String
    var title: String
    var size: CGSize
    var region: WindowRegion
    var npcRegion: WindowRegion?
    // Older profiles enabled the feature by saving a name region.
    var npcFocusEnabled: Bool?
    var activeNPCRegion: WindowRegion? { npcFocusEnabled == false ? nil : npcRegion }

    func fits(_ currentSize: CGSize) -> Bool {
        guard size.width > 0, size.height > 0, currentSize.width > 0, currentSize.height > 0,
              region.isValid else { return false }
        let aspectChange = (currentSize.width / currentSize.height) / (size.width / size.height)
        let rect = region.pixelRect(in: CGRect(origin: .zero, size: currentSize))
        return (0.985...1.015).contains(aspectChange) && rect.width >= 32 && rect.height >= 12
    }

    func matches(bundle: String?, title currentTitle: String?) -> Bool {
        !bundleID.isEmpty && bundleID == bundle && title == (currentTitle ?? "")
    }
}

enum GameCapture: Codable {
    case display(SavedRegion)
    case window(SavedGameWindow)

    var isValid: Bool {
        switch self {
        case .display(let display): return display.fits(displaySize: display.displaySize) && !display.displayID.isEmpty
        case .window(let window):
            return window.region.isValid && (window.npcRegion?.isValid ?? true)
                && window.size.width > 0 && window.size.height > 0
        }
    }
}

struct GameProfile: Codable, Identifiable {
    var id = UUID()
    var name: String
    var rosterKey: String
    var recognitionPreset: String
    var settings: ProfileVoiceSettings
    var mode: ReadingMode
    var prioritizeCast: Bool
    var capture: GameCapture?
    var requiresSourceConfirmation = false
    var rule = SpeakerRule()
    var remotePlay = false
    var libraryOnly: Bool?
    var readyProfileID: String?
    private(set) var voiceTunings: [String: VoiceTuning]?
    private(set) var missingRecordingModelID: String?

    var missingRecordingModel: VoiceBackend? {
        get { missingRecordingModelID.flatMap(VoiceBackend.init(rawValue:)) }
        set { missingRecordingModelID = newValue?.rawValue }
    }

    mutating func adoptReadingSettings(from other: GameProfile) {
        settings = other.settings
        mode = other.mode
        prioritizeCast = other.prioritizeCast
        voiceTunings = other.voiceTunings
        missingRecordingModelID = other.missingRecordingModelID
        libraryOnly = other.libraryOnly
        rule = other.rule
    }

    func tuning(for speaker: SubtitleSpeaker) -> VoiceTuning {
        guard let tuning = voiceTunings?[speaker.rawValue], tuning.isValid else { return VoiceTuning() }
        return tuning
    }

    mutating func setVoiceTuning(_ tuning: VoiceTuning, for speaker: SubtitleSpeaker) {
        guard tuning.isValid else { return }
        var value = tuning
        value.normalizeDirection(for: speaker.backend)
        var tunings = voiceTunings ?? [:]
        tunings[speaker.rawValue] = value == VoiceTuning() ? nil : value
        voiceTunings = tunings.isEmpty ? nil : tunings
    }

    mutating func recordCapture(_ source: GameCapture, explicitlySelected: Bool) {
        // Always compare later window sizes against the user's last confirmed geometry.
        if explicitlySelected {
            capture = source
            requiresSourceConfirmation = false
        }
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 64
            && !recognitionPreset.isEmpty && recognitionPreset.count <= 64 && settings.isValid
            && (capture?.isValid ?? true)
            && (voiceTunings?.allSatisfy { !$0.key.isEmpty && $0.key.count <= 256 && $0.value.isValid } ?? true)
    }
}

/// One encoded value commits profiles and their character rosters together, including on import.
struct GameWorkspace: Codable {
    static let key = "subtitleGameWorkspace.v1"
    private(set) var profiles: [GameProfile]
    private(set) var activeID: UUID
    var characters: CharacterLibrary
    private var installedGTACastVersion: Int?
    private(set) var pendingBundledCatalogue: UUID?

    var active: GameProfile {
        get { profiles.first(where: { $0.id == activeID })! }
        set {
            guard newValue.id == activeID, let index = profiles.firstIndex(where: { $0.id == activeID }) else { return }
            profiles[index] = newValue
        }
    }

    static func load(from defaults: UserDefaults = .standard, importedSpeakers: [SubtitleSpeaker] = [],
                     bundledCatalogueAvailable: Bool = false) -> Self {
        if let data = defaults.data(forKey: key), var workspace = try? JSONDecoder().decode(Self.self, from: data),
           workspace.profiles.contains(where: { $0.id == workspace.activeID }) {
            if workspace.installGTACastIfNeeded() { workspace.save(to: defaults) }
            return workspace
        }
        let library = CharacterLibrary.load(from: defaults)
        let settings = VoiceSettings.load(from: defaults, importedSpeakers: importedSpeakers)
        var snapshot = ProfileVoiceSettings(settings)
        snapshot.russianVoiceID = defaults.string(forKey: "subtitleVoiceRussianSpeaker") ?? snapshot.russianVoiceID
        snapshot.englishVoiceID = defaults.string(forKey: "subtitleVoiceEnglishSpeaker") ?? snapshot.englishVoiceID
        let savedRegion = SavedRegion.load(from: defaults)
        let savedGTAPriority = defaults.object(forKey: "subtitleReaderPrioritizeGTACast") as? Bool
        let isFirstSetup = savedRegion == nil && savedGTAPriority == nil
            && defaults.object(forKey: Self.key) == nil
            && defaults.object(forKey: CharacterLibrary.storageKey) == nil
        let profiles = Set(library.games.keys).union([library.profile]).sorted().map { key in
            let isGTA = key == "GTA VI"
            let mode = ReadingMode.load(from: defaults, fallback: isGTA ? .game : .movie)
            return GameProfile(name: key, rosterKey: key, recognitionPreset: isGTA ? "GTA VI" : "Generic",
                               settings: snapshot, mode: mode, prioritizeCast: isGTA ? (savedGTAPriority ?? true) : true,
                               capture: key == library.profile ? savedRegion.map(GameCapture.display) : nil,
                               remotePlay: isFirstSetup && isGTA && mode == .game)
        }
        let active = profiles.first { $0.rosterKey == library.profile }!
        var workspace = Self(profiles: profiles, activeID: active.id, characters: library)
        for profile in profiles {
            workspace.characters.setRecognitionPreset(profile.recognitionPreset, for: profile.rosterKey)
        }
        _ = workspace.installGTACastIfNeeded()
        if isFirstSetup && bundledCatalogueAvailable && active.rosterKey == "GTA VI" {
            workspace.pendingBundledCatalogue = active.id
        }
        workspace.save(to: defaults)
        return workspace
    }

    mutating func finishBundledCatalogue(roster: CharacterRoster?) {
        if let roster, let profile = profiles.first(where: { $0.id == pendingBundledCatalogue }) {
            characters.installRoster(roster, for: profile.rosterKey)
        }
        pendingBundledCatalogue = nil
    }

    private mutating func installGTACastIfNeeded() -> Bool {
        guard installedGTACastVersion == nil,
              let gta = profiles.first(where: { $0.rosterKey == "GTA VI" && $0.recognitionPreset == "GTA VI" }) else { return false }
        characters.installGTAStarterCast(in: gta.rosterKey)
        installedGTACastVersion = 1
        return true
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    mutating func select(_ id: UUID) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        activeID = id
        characters.selectProfile(profile.rosterKey)
        characters.setRecognitionPreset(profile.recognitionPreset, for: profile.rosterKey)
    }

    mutating func applyImportedSettings(_ source: GameProfile, to id: UUID, reading: Bool, screen: Bool) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        if reading { profiles[index].adoptReadingSettings(from: source) }
        if screen, let capture = source.capture {
            profiles[index].capture = capture
            profiles[index].remotePlay = source.remotePlay
            profiles[index].requiresSourceConfirmation = true
        }
    }

    mutating func removeInactiveProfile(_ id: UUID) {
        guard id != activeID, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let removed = profiles.remove(at: index)
        if !profiles.contains(where: { $0.rosterKey == removed.rosterKey }) {
            characters.removeRoster(for: removed.rosterKey)
        }
        if pendingBundledCatalogue == id { pendingBundledCatalogue = nil }
    }

    static func name(_ input: String) -> String {
        String(input.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
    }

    private func uniqueName(_ proposed: String, excluding id: UUID? = nil) -> String {
        let base = Self.name(proposed)
        var result = base
        var number = 2
        while profiles.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(result) == .orderedSame }) {
            let suffix = " (\(number))"
            result = String(base.prefix(64 - suffix.count)) + suffix
            number += 1
        }
        return result
    }

    mutating func rename(_ name: String) {
        guard !Self.name(name).isEmpty else { return }
        active.name = uniqueName(name, excluding: activeID)
    }

    mutating func add(_ template: GameProfile, id: UUID = UUID()) -> GameProfile {
        var game = template
        game.id = id
        game.name = uniqueName(template.name)
        game.rosterKey = game.id.uuidString
        profiles.append(game)
        characters.setRecognitionPreset(game.recognitionPreset, for: game.rosterKey)
        return game
    }
}
