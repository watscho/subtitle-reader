import Foundation

enum SubtitleSpeaker: String, CaseIterable {
    case kseniya
    case xenia
    case englishOne = "en_0"
    case englishTwo = "en_1"

    var title: String {
        switch self {
        case .kseniya: "Kseniya"
        case .xenia: "Xenia"
        case .englishOne: "English 1"
        case .englishTwo: "English 2"
        }
    }

    var language: AppLanguage {
        switch self {
        case .kseniya, .xenia: .russian
        case .englishOne, .englishTwo: .english
        }
    }
}

struct VoiceSettings: Equatable {
    static let speedRange = 0.75...1.75
    static let volumeRange = 0.0...2.0
    private static let speedKey = "subtitleVoiceSpeed"
    private static let volumeKey = "subtitleVoiceVolume"

    private static let speakerKey = "subtitleVoiceSpeaker"

    let speed: Double
    let volume: Double
    let speaker: SubtitleSpeaker?

    init(speed: Double = 1.12, volume: Double = 1, speaker: SubtitleSpeaker? = nil) {
        self.speaker = speaker
        self.speed = speed.isFinite
            ? min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound)
            : 1.12
        self.volume = volume.isFinite
            ? min(max(volume, Self.volumeRange.lowerBound), Self.volumeRange.upperBound)
            : 1
    }

    var gainDecibels: Float {
        Float(20 * log10(max(volume, 0.001)))
    }

    static func load(from defaults: UserDefaults = .standard) -> VoiceSettings {
        VoiceSettings(speed: (defaults.object(forKey: speedKey) as? NSNumber)?.doubleValue ?? 1.12,
                      volume: (defaults.object(forKey: volumeKey) as? NSNumber)?.doubleValue ?? 1,
                      speaker: defaults.string(forKey: speakerKey).flatMap(SubtitleSpeaker.init(rawValue:)))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(speed, forKey: Self.speedKey)
        defaults.set(volume, forKey: Self.volumeKey)
        defaults.set(speaker?.rawValue, forKey: Self.speakerKey)
    }
}
