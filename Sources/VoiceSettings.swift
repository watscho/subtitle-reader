import Foundation

enum SubtitleSpeaker: String, CaseIterable {
    case kseniya
    case xenia
    case aidar
    case eugene
    case alex = "en_0"
    case jamie = "en_1"
    case emma = "en_18"
    case ryan = "en_2"

    var title: String {
        switch self {
        case .kseniya: "Kseniya"
        case .xenia: "Xenia"
        case .aidar: "Aidar"
        case .eugene: "Eugene"
        case .alex: "Alex"
        case .jamie: "Jamie"
        case .emma: "Emma"
        case .ryan: "Ryan"
        }
    }

    var language: AppLanguage {
        switch self {
        case .kseniya, .xenia, .aidar, .eugene: .russian
        case .alex, .jamie, .emma, .ryan: .english
        }
    }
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

    static func load(from defaults: UserDefaults = .standard) -> VoiceSettings {
        let legacy = defaults.string(forKey: legacySpeakerKey).flatMap(SubtitleSpeaker.init(rawValue:))
        func storedSpeaker(_ key: String, language: AppLanguage, defaultSpeaker: SubtitleSpeaker) -> SubtitleSpeaker {
            let selected = defaults.string(forKey: key).flatMap(SubtitleSpeaker.init(rawValue:))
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
