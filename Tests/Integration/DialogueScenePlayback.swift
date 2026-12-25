import AppKit
@testable import ReaderCore

/// The same short line plays with the recording of the scene that the preceding subtitles belong to.
@main
struct DialogueScenePlaybackCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = "DialogueScenePlayback-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let voice = SubtitleVoice(processes: [:])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root.appendingPathComponent("library"),
                            voice: voice, bundledCatalogue: nil)
        reader.setReadingMode(.game)
        reader.setVolume(0)
        let gameID = reader.activeGame.id
        let store = try reader.dialogueStore(for: gameID)
        let file = root.appendingPathComponent("test.tsv")
        try """
        id\ttext\tlanguage
        story/0567/01\tДавай!\tru
        story/0567/02\tНаграду, да, но не всю.\tru
        core/0298/01\tДавай!\tru
        core/0298/02\tТы на что пялишься?\tru
        core/0300/01\tДавай!\tru
        core/0300/02\tПогода сегодня отличная.\tru
        """.write(to: file, atomically: true, encoding: .utf8)
        try store.importTSV(url: file, source: "fixture", mapping: DialogueTSVMapping(text: 1, language: 2, rowID: 0)) { name, _ in name }
        let audio = reader.dialogueFiles.audio(for: gameID)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        func save(_ digit: String, _ text: String, _ route: String) throws -> String {
            let key = String(repeating: digit, count: 64)
            let saved = try store.saveTrack(DialogueCachedTrack(
                key: key, routeKey: route, catalogueText: text, spokenText: text, speaker: .kseniya, previousDialogue: nil,
                compactPauses: false, tuning: VoiceTuning(), originalSpeakerID: SubtitleSpeaker.kseniya.rawValue, importedFilename: digit + ".wav"))
            precondition(saved)
            let writer = try DialogueAudioFile.Writer(audio.appendingPathComponent(key + ".pcm"))
            try writer.append(Data(repeating: 0, count: 48_000 / 5), rate: 48_000)
            try writer.finish()
            return key
        }
        let general = try save("a", "Давай!", DialogueCachedTrack.importRoute)
        let story = try save("b", "Давай!", DialogueScene.route(for: "story/0567"))
        let core = try save("c", "Давай!", DialogueScene.route(for: "core/0298"))
        for (digit, text) in [("1", "Награду, да, но не всю."), ("2", "Ты на что пялишься?"), ("3", "Погода сегодня отличная.")] {
            _ = try save(digit, text, DialogueCachedTrack.importRoute)
        }

        var gate = SubtitleGate(characterProfile: "GTA VI", characterAliases: reader.characters.speakerAliases())
        /// Shows a caption as the recognizer reports it and returns the recording that the reader has played for it.
        func play(_ text: String) async throws -> String? {
            for _ in 0..<2 { reader.receive(gate.readFrame(text, detectSpeakers: true, remotePlay: true), at: ProcessInfo.processInfo.systemUptime) }
            precondition(voice.isSpeaking, "Nothing plays for \(text)")
            let deadline = ContinuousClock.now + .seconds(5)
            while (voice.isSpeaking || reader.queue.hasPending) && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            for _ in 0..<8 { reader.receive(gate.readFrame("", detectSpeakers: true, remotePlay: true), at: ProcessInfo.processInfo.systemUptime) }
            guard let line = reader.queue.lastCompleted, line.text == text else { return nil }
            return reader.savedAudio(for: line)?.key
        }
        func check(_ text: String, _ expected: String, _ message: String) async throws {
            let played = try await play(text)
            precondition(played == expected, "\(message). Played \(played?.prefix(1) ?? "nothing")")
        }
        try await check("Давай!", general, "The first line of a session has no known scene")
        _ = try await play("Награду, да, но не всю.")
        try await check("Давай!", story, "The story scene needs its own recording")
        _ = try await play("Ты на что пялишься?")
        try await check("Давай!", core, "The reader has to follow a change of scene")
        try FileManager.default.removeItem(at: audio.appendingPathComponent(core + ".pcm"))
        try await check("Давай!", story, "A missing file gives way to the next scene")
        _ = try await play("Погода сегодня отличная.")
        try FileManager.default.removeItem(at: audio.appendingPathComponent(story + ".pcm"))
        try await check("Давай!", general, "The general recording covers everything else")
        reader.stop(prepareForNextStart: false)
        print("PASS scene recordings: unknown scene, story, change of scene, missing files and the general recording")
    }
}
