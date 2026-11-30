import Foundation

enum VoiceBackend: String, CaseIterable {
    case silero, kokoro, qwen, piper
    case qwenDesign = "qwen-design"

    static let downloadablePacks: [Self] = [.silero, .kokoro, .qwen, .qwenDesign]

    var title: String {
        switch self {
        case .silero: "Silero"
        case .kokoro: "Kokoro"
        case .qwen: "Qwen"
        case .qwenDesign: "VoiceDesign 1.7B"
        case .piper: "Piper"
        }
    }

    var downloadDescription: BilingualText? {
        switch self {
        case .silero: BilingualText("4 Russian · 4 English", "4 русских · 4 английских")
        case .kokoro: BilingualText("2 English voices", "2 английских голоса")
        case .qwen: BilingualText("1 Russian voice", "1 русский голос")
        case .qwenDesign: BilingualText("1 Russian voice · 2.3 GB model", "1 русский голос · модель 2,3 ГБ")
        case .piper: nil
        }
    }
}

struct SubtitleSpeaker: Hashable {
    let rawValue: String
    let title: String
    let language: AppLanguage
    let backend: VoiceBackend

    static let kseniya = Self(rawValue: "kseniya", title: "Kseniya", language: .russian, backend: .silero)
    static let xenia = Self(rawValue: "xenia", title: "Xenia", language: .russian, backend: .silero)
    static let aidar = Self(rawValue: "aidar", title: "Aidar", language: .russian, backend: .silero)
    static let eugene = Self(rawValue: "eugene", title: "Eugene", language: .russian, backend: .silero)
    static let alex = Self(rawValue: "en_0", title: "Alex", language: .english, backend: .silero)
    static let jamie = Self(rawValue: "en_1", title: "Jamie", language: .english, backend: .silero)
    static let emma = Self(rawValue: "en_18", title: "Emma", language: .english, backend: .silero)
    static let ryan = Self(rawValue: "en_2", title: "Ryan", language: .english, backend: .silero)
    static let heart = Self(rawValue: "af_heart", title: "Heart (Kokoro)", language: .english, backend: .kokoro)
    static let bella = Self(rawValue: "af_bella", title: "Bella (Kokoro)", language: .english, backend: .kokoro)
    static let qwenRussian = Self(rawValue: "qwen_ru", title: "Qwen (RU)", language: .russian, backend: .qwen)
    static let qwenDesignRussian = Self(rawValue: "qwen_design_ru", title: "VoiceDesign 1.7B (RU)",
                                        language: .russian, backend: .qwenDesign)

    static let allCases: [Self] = [.kseniya, .xenia, .aidar, .eugene, .alex, .jamie, .emma, .ryan,
                                   .heart, .bella, .qwenRussian, .qwenDesignRussian]
}

struct VoiceSettings: Equatable {
    static let speedRange = 0.75...1.75
    static let volumeRange = 0.0...2.0
    private static let speedKey = "subtitleVoiceSpeed"
    private static let volumeKey = "subtitleVoiceVolume"
    private static let russianSpeakerKey = "subtitleVoiceRussianSpeaker"
    private static let englishSpeakerKey = "subtitleVoiceEnglishSpeaker"
    private static let legacySpeakerKey = "subtitleVoiceSpeaker"

    private(set) var speed = 1.12
    private(set) var volume = 1.0
    private(set) var russianSpeaker: SubtitleSpeaker = .kseniya
    private(set) var englishSpeaker: SubtitleSpeaker = .alex

    init(speed: Double = 1.12, volume: Double = 1, russianSpeaker: SubtitleSpeaker = .kseniya,
         englishSpeaker: SubtitleSpeaker = .alex) {
        setSpeed(speed)
        setVolume(volume)
        if russianSpeaker.language == .russian { select(russianSpeaker) }
        if englishSpeaker.language == .english { select(englishSpeaker) }
    }

    func speaker(for language: AppLanguage) -> SubtitleSpeaker {
        language == .russian ? russianSpeaker : englishSpeaker
    }

    func speaker(for language: AppLanguage, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let selected = speaker(for: language)
        if available.contains(selected) { return selected }
        let standard = VoiceSettings().speaker(for: language)
        if available.contains(standard) { return standard }
        return available.first { $0.language == language }
    }

    mutating func select(_ speaker: SubtitleSpeaker) {
        if speaker.language == .russian {
            russianSpeaker = speaker
        } else {
            englishSpeaker = speaker
        }
    }

    mutating func setSpeed(_ speed: Double) {
        self.speed = speed.isFinite ? min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound) : 1.12
    }

    mutating func setVolume(_ volume: Double) {
        self.volume = volume.isFinite ? min(max(volume, Self.volumeRange.lowerBound), Self.volumeRange.upperBound) : 1
    }

    var gainDecibels: Float {
        Float(20 * log10(max(volume, 0.001)))
    }

    static func load(from defaults: UserDefaults = .standard, importedSpeakers: [SubtitleSpeaker] = []) -> VoiceSettings {
        let voices = SubtitleSpeaker.allCases + importedSpeakers
        func voice(forKey key: String) -> SubtitleSpeaker? {
            guard let identifier = defaults.string(forKey: key) else { return nil }
            return voices.first { $0.rawValue == identifier }
        }
        let legacy = voice(forKey: legacySpeakerKey)
        func storedSpeaker(_ key: String, language: AppLanguage, defaultSpeaker: SubtitleSpeaker) -> SubtitleSpeaker {
            let selected = voice(forKey: key)
            return [selected, legacy].compactMap { $0 }.first { $0.language == language } ?? defaultSpeaker
        }
        return VoiceSettings(speed: (defaults.object(forKey: speedKey) as? NSNumber)?.doubleValue ?? 1.12,
                             volume: (defaults.object(forKey: volumeKey) as? NSNumber)?.doubleValue ?? 1,
                             russianSpeaker: storedSpeaker(russianSpeakerKey, language: .russian, defaultSpeaker: .kseniya),
                             englishSpeaker: storedSpeaker(englishSpeakerKey, language: .english, defaultSpeaker: .alex))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(speed, forKey: Self.speedKey)
        defaults.set(volume, forKey: Self.volumeKey)
        defaults.set(russianSpeaker.rawValue, forKey: Self.russianSpeakerKey)
        defaults.set(englishSpeaker.rawValue, forKey: Self.englishSpeakerKey)
    }
}
