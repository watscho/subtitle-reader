import Foundation

@main
struct PiperVoiceTests {
    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let model = root.appendingPathComponent("My voice.onnx")
        try Data("placeholder model".utf8).write(to: model)
        let config = model.appendingPathExtension("json")
        try Data(#"{"language":{"code":"ru_RU"},"audio":{"sample_rate":22050}}"#.utf8).write(to: config)

        let source = try PiperVoiceStore.source(for: model, language: .russian)
        precondition(source.voice.speaker.title == "My voice")
        precondition(source.voice.speaker.language == .russian)
        do {
            _ = try PiperVoiceStore.source(for: model, language: .english)
            preconditionFailure("A Russian model should not be imported as English.")
        } catch let error as BilingualText {
            precondition(error.english.contains("language"))
        }

        let suite = "local.subtitlesreader.piper-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = VoiceSettings()
        settings.select(source.voice.speaker)
        settings.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults, importedSpeakers: [source.voice.speaker]) == settings)
        precondition(VoiceSettings.load(from: defaults).speaker(for: .russian) == .voxFemaleRU)
        print("Piper language validation, voice identity, and persisted selection passed.")
    }
}
