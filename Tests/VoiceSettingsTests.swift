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
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .silero && $0.language == .russian }.count == 4)
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .silero && $0.language == .english }.count == 4)
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .kokoro } == [.heart, .bella])
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .qwen && $0.language == .russian } == [.qwenRussian])
        var experimental = original
        experimental.select(.qwenRussian)
        experimental.select(.heart)
        experimental.save(to: defaults)
        let restoredExperimental = VoiceSettings.load(from: defaults)
        precondition(restoredExperimental == experimental)
        precondition(restoredExperimental.speaker(for: .russian, available: [.qwenRussian, .kseniya]) == .qwenRussian)
        precondition(restoredExperimental.speaker(for: .english, available: [.heart, .alex]) == .heart)
        precondition(restoredExperimental.speaker(for: .russian, available: [.xenia, .kseniya]) == .kseniya)
        precondition(restoredExperimental.speaker(for: .english, available: [.bella, .heart]) == .heart)
        precondition(restoredExperimental.speaker(for: .english, available: [.qwenRussian]) == nil)

        experimental.select(.qwenDesignRussian)
        experimental.save(to: defaults)
        let restoredDesign = VoiceSettings.load(from: defaults)
        precondition(VoiceBackend.downloadablePacks.contains(.qwenDesign))
        precondition(restoredDesign.speaker(for: .russian, available: [.qwenRussian, .qwenDesignRussian]) == .qwenDesignRussian)
        precondition(restoredDesign.speaker(for: .russian, available: [.qwenRussian]) == .qwenRussian)
        precondition(restoredDesign.speaker(for: .english) == .heart)
        print("Voice selection, legacy migration, interface language, and audio settings passed.")
    }
}
