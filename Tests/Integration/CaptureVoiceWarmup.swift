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
        import json, sys
        print('{"ready":true}', flush=True)
        for line in sys.stdin:
            print(json.dumps({'id': json.loads(line)['id'], 'finished': True}), flush=True)
        """.write(to: script, atomically: true, encoding: .utf8)

        var idleChecks = 0
        let vox = VoiceProcess(.voxcpm2, installedModels: nil, developmentRuntime: root, script: script,
                               scheduleIdleCheck: { _, _ in idleChecks += 1 })
        let silero = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script)
        let voice = SubtitleVoice(processes: [.voxcpm2: vox, .silero: silero])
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

        let reader = openReader()
        defer { reader.stop(prepareForNextStart: false) }
        let deadline = ContinuousClock.now + .seconds(3)
        while !vox.isReady && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        precondition(vox.isReady && !vox.isGenerating, "Warm an assigned VoxCPM2 voice before the first subtitle")
        let priorChecks = idleChecks
        let frame = SubtitleFrame(hasDialogue: true, subtitles: [SubtitleLine(text: "Готово.")!])
        reader.receive(frame, at: ProcessInfo.processInfo.systemUptime)
        reader.receive(frame, at: ProcessInfo.processInfo.systemUptime)
        precondition(idleChecks == priorChecks + 1, "Dialogue activity extends the warm model's idle deadline once")
        voice.handleMemoryPressure(.warning)
        precondition(!vox.isReady && !vox.isWarming, "Memory pressure releases the warm model")
        print("Capture prewarmed the assigned VoxCPM2, extended its idle deadline during dialogue and released it under pressure.")
    }
}
