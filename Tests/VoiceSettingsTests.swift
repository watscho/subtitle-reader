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
        print("Voice defaults, persistence, mute, boost, and bounds passed.")
    }
}
