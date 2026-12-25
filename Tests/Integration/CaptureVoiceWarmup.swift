import AppKit
import Foundation
@testable import ReaderCore

@main @MainActor
struct CaptureVoiceWarmup {
    static func main() async throws {
        _ = NSApplication.shared
        let files = FileManager.default
        let suite = "CaptureVoiceWarmup-" + UUID().uuidString
        let root = files.temporaryDirectory.appending(path: suite)
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? files.removeItem(at: root)
        }
        try files.createDirectory(at: root.appending(path: "venv/bin"), withIntermediateDirectories: true)
        try files.createDirectory(at: root.appending(path: "model"), withIntermediateDirectories: true)
        let python = root.appending(path: "venv/bin/python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        for path in ["model/config.json", "model/model.safetensors", "model/tokenizer.json", "v5_6_ru.pt", "v3_en.pt"] {
            try Data().write(to: root.appending(path: path))
        }
        let script = root.appending(path: "worker.py")
        try """
        import json, sys, time
        from pathlib import Path
        while (Path(__file__).parent / 'hold').exists():
            time.sleep(.01)
        print('{"ready":true}', flush=True)
        for line in sys.stdin:
            print(json.dumps({'id': json.loads(line)['id'], 'finished': True}), flush=True)
        """.write(to: script, atomically: true, encoding: .utf8)

        var idleChecks = 0
        var sileroIdleChecks = 0
        let vox = VoiceProcess(.voxcpm2, installedModels: nil, developmentRuntime: root, script: script,
                               scheduleIdleCheck: { _, _ in idleChecks += 1 })
        let silero = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script,
                                  scheduleIdleCheck: { _, _ in sileroIdleChecks += 1 })
        let voice = SubtitleVoice(processes: [.voxcpm2: vox, .silero: silero])
        // Start the two stub workers in the normal state before simulating a warning.
        voice.handleMemoryPressure(.normal)
        var workspace = GameWorkspace.load(from: defaults)
        var profile = GameProfile(name: "Warmup fixture", rosterKey: "", recognitionPreset: "Generic",
                                  settings: ProfileVoiceSettings(VoiceSettings()), mode: .game, prioritizeCast: false)
        profile.capture = .display(SavedRegion(displayID: "Fixture", displaySize: CGSize(width: 1000, height: 800),
                                               frame: CGRect(x: 100, y: 600, width: 800, height: 100)))
        profile.settings.russianVoiceID = SubtitleSpeaker.kseniya.rawValue
        profile.settings.englishVoiceID = SubtitleSpeaker.alex.rawValue
        let game = workspace.add(profile)
        workspace.select(game.id)
        for (language, male, female) in [(AppLanguage.russian, SubtitleSpeaker.aidar, SubtitleSpeaker.kseniya),
                                         (.english, .jamie, .alex)] {
            workspace.characters.setDefault(male, language: language, gender: .male)
            workspace.characters.setDefault(female, language: language, gender: .female)
        }
        func openReader() -> Reader {
            workspace.save(to: defaults)
            return Reader(defaults: defaults, libraryRoot: root.appending(path: "library"), voice: voice,
                          bundledCatalogue: nil)
        }

        let saved = workspace.active.capture
        workspace.active.capture = nil
        let selecting = openReader()
        precondition(silero.isWarming || silero.isReady, "Start selected Silero while choosing a source")
        precondition(!vox.isWarming && !vox.isReady)
        selecting.stop(prepareForNextStart: false)
        workspace.active.capture = saved

        let unused = openReader()
        precondition(!vox.isWarming && !vox.isReady, "An installed but unused VoxCPM2 should stay unloaded")
        unused.stop(prepareForNextStart: false)
        let actor = try workspace.characters.ensureCharacter(named: "Анна", language: .russian, in: game.rosterKey)
        precondition(workspace.characters.assign(.voxFemaleRU, id: actor))
        workspace.active.libraryOnly = true
        let library = openReader()
        precondition(!vox.isWarming && !vox.isReady, "Library-only capture should skip synthesis warmup")
        library.stop(prepareForNextStart: false)
        workspace.active.libraryOnly = nil

        let previous = workspace
        workspace.active.settings.russianVoiceID = SubtitleSpeaker.voxFemaleRU.rawValue
        workspace.active.settings.englishVoiceID = SubtitleSpeaker.voxMale.rawValue
        for (language, male, female) in [(AppLanguage.russian, SubtitleSpeaker.voxMaleRU, SubtitleSpeaker.voxFemaleRU),
                                         (.english, .voxMale, .voxFemale)] {
            workspace.characters.setDefault(male, language: language, gender: .male)
            workspace.characters.setDefault(female, language: language, gender: .female)
        }
        let voxOnly = openReader()
        precondition(!silero.isWarming && !silero.isReady, "An unused Silero pack should stay unloaded")
        voxOnly.stop(prepareForNextStart: false)
        workspace = previous

        let hold = root.appending(path: "hold")
        try Data().write(to: hold)
        let reader = openReader()
        defer { reader.stop(prepareForNextStart: false) }
        try await Task.sleep(for: .milliseconds(500))
        precondition(reader.warmupState == .warming && !silero.isReady && !vox.isReady)
        try files.removeItem(at: hold)
        let deadline = ContinuousClock.now + .seconds(65)
        while reader.warmupState == .warming && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        precondition(reader.warmupState == .ready)
        precondition(vox.isReady && !vox.isGenerating, "Warm an assigned VoxCPM2 voice before the first subtitle")
        precondition(silero.isReady && !silero.isGenerating, "Warm Silero before subtitles arrive")
        let priorChecks = idleChecks
        let priorSileroChecks = sileroIdleChecks
        let frame = SubtitleFrame(hasDialogue: true, subtitles: [SubtitleLine(text: "Готово.")!])
        reader.receive(frame, at: ProcessInfo.processInfo.systemUptime)
        reader.receive(frame, at: ProcessInfo.processInfo.systemUptime)
        precondition(idleChecks == priorChecks + 1, "Dialogue activity extends the warm model's idle deadline once")
        precondition(sileroIdleChecks == priorSileroChecks + 1,
                     "Confirmed dialogue keeps Silero ready even when saved recordings handle most lines")
        voice.handleMemoryPressure(.warning)
        precondition(!vox.isReady && !vox.isWarming, "Memory pressure releases the warm model")
        reader.stop(prepareForNextStart: false)
        try await keepTeraReady(root: root, script: script, workspace: workspace, defaults: defaults)
        print("Capture prewarmed Silero and VoxCPM2 and extended both idle deadlines during dialogue. TeraTTSv2 stayed ready too.")
    }

    /// Saved recordings can cover a minute of dialogue. The next new line must not wait for the model to load again.
    private static func keepTeraReady(root: URL, script: URL, workspace saved: GameWorkspace, defaults: UserDefaults) async throws {
        for line in try String(contentsOf: URL(fileURLWithPath: "Voice/terattsv2.files"), encoding: .utf8).split(separator: "\n") {
            let file = root.appending(path: String(line.split(separator: " ")[2]))
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: file)
        }
        var expiry: DispatchWorkItem?
        var extensions = 0
        let tera = VoiceProcess(.terattsv2, installedModels: nil, developmentRuntime: root, script: script,
                                scheduleIdleCheck: { _, work in expiry = work; extensions += 1 })
        let voice = SubtitleVoice(processes: [.terattsv2: tera])
        voice.handleMemoryPressure(.normal)
        var workspace = saved
        workspace.active.settings.russianVoiceID = SubtitleSpeaker.teraM1.rawValue
        for gender in CharacterGender.allCases { workspace.characters.setDefault(.teraM1, language: .russian, gender: gender) }
        workspace.save(to: defaults)
        let reader = Reader(defaults: defaults, libraryRoot: root.appending(path: "library"), voice: voice, bundledCatalogue: nil)
        defer { reader.stop(prepareForNextStart: false) }
        func ready() async throws {
            let deadline = ContinuousClock.now + .seconds(20)
            while !tera.isReady && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(15)) }
            precondition(tera.isReady, "TeraTTSv2 did not load")
        }
        // A sign that is not spoken, so nothing here generates speech.
        for text in ["Ну да, точно.", "Поехали.", "Давай!"] {
            reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [SubtitleLine(text: text)!]), at: 100)
        }
        try await ready()
        while voice.isSpeaking || reader.queue.hasPending { try await Task.sleep(for: .milliseconds(15)) }
        let sign = SubtitleFrame(hasDialogue: true, subtitles: [SubtitleLine(text: "LEONIDA AUTO")!])
        var before = extensions
        reader.receive(sign, at: 116)
        precondition(extensions == before + 1 && tera.isReady, "Dialogue has to extend the idle time of TeraTTSv2")
        precondition(!voice.isSpeaking && !reader.queue.hasPending, "A sign in a Russian dialogue is not spoken")
        // The model unloaded in a long pause. The first line of the next dialogue loads it again.
        expiry?.perform()
        precondition(!tera.isReady)
        reader.receive(sign, at: 200)
        try await ready()
        voice.setTeraGameSession(true)
        voice.handleMemoryPressure(.warning)
        precondition(tera.isReady)
        before = extensions
        reader.receive(sign, at: 216)
        precondition(extensions == before, "Under a memory warning only its own speech keeps TeraTTSv2 loaded")
    }
}
