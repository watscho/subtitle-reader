import Foundation

@main
struct VoiceSettingsTests {
    static func main() {
        let suite = "local.subtitlesreader.voice-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let original = VoiceSettings.load(from: defaults)
        precondition(original == VoiceSettings())
        precondition(original.speaker(for: .russian) == .kseniya && original.speaker(for: .english) == .alex)
        defaults.set("milena", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults) == original)
        defaults.set("en_1", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults).speaker(for: .english) == .jamie)
        defaults.set("xenia", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults).speaker(for: .russian) == .xenia)

        var custom = VoiceSettings(speed: 1.4, volume: 1.5, russianSpeaker: .eugene)
        custom.select(.emma)
        custom.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults) == custom)
        precondition(custom.gainDecibels > 3.5 && custom.gainDecibels < 3.6)
        custom.setSpeed(0)
        custom.setVolume(0)
        custom.save(to: defaults)
        let restored = VoiceSettings.load(from: defaults)
        precondition(restored.speed == VoiceSettings.speedRange.lowerBound && restored.volume == 0)
        precondition(restored.speaker(for: .russian) == .eugene && restored.speaker(for: .english) == .emma)
        precondition(VoiceSettings(speed: .nan, volume: .infinity) == original)

        AppLanguage.russian.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .russian)
        precondition(VoiceSettings.load(from: defaults).speaker(for: .english) == .emma)
        AppLanguage.english.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .english)
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .russian }.count == 4)
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .english }.count == 4)
        print("Voice selection, legacy migration, interface language, and audio settings passed.")
    }
}
