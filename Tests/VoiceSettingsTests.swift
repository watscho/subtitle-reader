import Foundation

@main
struct VoiceSettingsTests {
    static func main() {
        let suite = "local.subtitlesreader.voice-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let original = VoiceSettings.load(from: defaults)
        precondition(original.speed == 1.12 && original.volume == 1 && original.speaker == nil)
        let custom = VoiceSettings(speed: 1.4, volume: 1.5, speaker: .xenia)
        custom.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults) == custom)
        precondition(custom.gainDecibels > 3.5 && custom.gainDecibels < 3.6)
        let muted = VoiceSettings(speed: 0, volume: 0)
        muted.save(to: defaults)
        let restored = VoiceSettings.load(from: defaults)
        precondition(restored.speed == VoiceSettings.speedRange.lowerBound && restored.volume == 0)
        precondition(VoiceSettings(speed: .nan, volume: .infinity) == original)
        defaults.set("milena", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults).speaker == nil)
        let english = VoiceSettings(speaker: .englishTwo)
        english.save(to: defaults)
        AppLanguage.russian.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .russian)
        precondition(VoiceSettings.load(from: defaults).speaker?.language == .english)
        AppLanguage.english.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .english)
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .russian }.count == 2)
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .english }.count == 2)
        print("Voice defaults, persistence, mute, boost, and bounds passed.")
    }
}
