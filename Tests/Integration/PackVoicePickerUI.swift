import AppKit
import SwiftUI
@testable import ReaderCore

@main @MainActor
struct PackVoicePickerCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            do { try await run(); exit(0) }
            catch { print(error); exit(1) }
        }
        app.run()
    }

    private static func attribute(_ e: AXUIElement, _ key: String) -> Any? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(e, key as CFString, &value)
        return value
    }

    private static func find(_ matches: (String) -> Bool) -> AXUIElement? {
        func walk(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            if ["AXIdentifier", "AXTitle", "AXValue", "AXDescription"].contains(where: { key in
                (attribute(e, key) as? String).map(matches) == true
            }) { return e }
            if depth < 22 {
                for child in attribute(e, "AXChildren") as? [AXUIElement] ?? [] {
                    if let hit = walk(child, depth + 1) { return hit }
                }
            }
            return nil
        }
        for window in attribute(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement] ?? [] {
            if let result = walk(window, 0) { return result }
        }
        return nil
    }

    private static func checkPackControls(_ reader: Reader) {
        for pack in VoiceBackend.downloadablePacks {
            let help = position("pack-help-" + pack.rawValue)
            let button = position(pack.rawValue + "-picker")
            precondition(button.x < help.x)
            if reader.isVoicePackInstalled(pack) {
                precondition(help.x - button.x <= 50)
            }
        }
    }

    private static func position(_ id: String) -> CGPoint {
        let element = find { $0 == id }!
        let value = attribute(element, "AXPosition") as! AXValue
        var point = CGPoint.zero
        precondition(AXValueGetValue(value, .cgPoint, &point))
        return point
    }

    private static func press(_ id: String) async throws {
        for _ in 0..<60 {
            if let button = find({ $0 == id }), AXUIElementPerformAction(button, "AXPress" as CFString) == .success {
                try await Task.sleep(for: .milliseconds(220))
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw NSError(domain: "SileroPicker", code: 1, userInfo: [NSLocalizedDescriptionKey: id])
    }

    private static func checkProfileOpen(_ reader: Reader, root: URL, ui: AppLanguage) async throws {
        reader.renameGame("Original profile")
        let original = reader.activeGame.id
        let store = try reader.dialogueStore(for: original)
        let text = ui.text("Look at the light.", "Посмотри на свет.")
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: text, finalText: text,
                         language: ui, characterID: nil)
        let phrase = try store.catalog().first!
        let sample = Bundle.main.url(forResource: ui == .english ? "en_0" : "kseniya", withExtension: "wav", subdirectory: "VoiceSamples")!
        try await reader.importAudio(from: sample, for: phrase, replacing: nil, profileID: original)
        let url = root.appending(path: "Transfer.srpack")
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 600, height: 550),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        var selected: ProfileExportOptions?
        window.contentView = NSHostingView(rootView: ProfileExportView(ui: ui, name: reader.activeGame.name) { selected = $0 })
        window.makeKeyAndOrderFront(nil)
        try await press("export-save")
        precondition(selected == ProfileExportOptions())
        try await press(ui.text("Select all", "Выбрать всё"))
        try await press("export-save")
        precondition(selected == .full)
        for id in ["export-history", "export-screen", "export-catalogue"] { try await press(id) }
        try await press("export-save")
        precondition(selected == ProfileExportOptions())
        try await reader.exportGamePackage(profileID: original, options: selected!, to: url)
        let other = Bundle.main.url(forResource: ui == .english ? "en_1" : "aidar", withExtension: "wav", subdirectory: "VoiceSamples")!
        let first = try store.importedTrack(for: text, language: ui)!
        try await reader.importAudio(from: other, for: phrase, replacing: first, profileID: original)
        let second = try store.importedTrack(for: text, language: ui)!
        precondition(second.key != first.key)
        window.contentView = NSHostingView(rootView: ProfileOpenView(reader: reader, request: ProfileOpenRequest(url: url)))
        window.makeKeyAndOrderFront(nil)
        for _ in 0..<80 {
            if find({ $0.contains(ui.text("Recordings · 1", "Записи · 1")) }) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(find({ $0.contains(ui.text("Recordings · 1", "Записи · 1")) }) != nil)
        try await press("import-catalogue")
        try await press("import-reading")
        try await press(ui.text("Import", "Импортировать"))
        for _ in 0..<80 {
            if reader.activeGame.id != original { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(reader.activeGame.id != original && reader.gameProfiles.count == 2)
        let copy = try reader.dialogueStore(for: reader.activeGame.id)
        let imported = try copy.importedTrack(for: text, language: ui)
        let history = try copy.history()
        precondition(imported?.isImported == true && history.isEmpty)
        window.contentView = NSHostingView(rootView: ProfileOpenView(reader: reader, request: ProfileOpenRequest(url: url)))
        window.makeKeyAndOrderFront(nil)
        try await press("import-destination")
        try await press("Original profile")
        try await press("compare-recordings")
        try await press("recordings-play-local")
        precondition(find { $0 == "recordings-stop-local" } != nil)
        try await press("recordings-play-file")
        precondition(find { $0 == "recordings-play-local" } != nil)
        try await press("recordings-stop-file")
        try await press("recordings-all-file")
        precondition(find { $0.contains(ui.text("From file · 1", "Из файла · 1")) } != nil)
        try await press("recordings-choose-local")
        precondition(find { $0.contains(ui.text("Mine · 1", "Мои · 1")) } != nil)
        try await press("recordings-choose-file")
        try await press("recordings-all-local")
        if ui == .russian { try await press("recordings-all-file") }
        let completion = ui.text("Incoming recordings skipped", "Реплик с новой озвучкой")
        try await press("recordings-done")
        try await press(ui.text("Import", "Импортировать"))
        for _ in 0..<80 {
            if find({ $0.contains(completion) }) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(find { $0.contains(completion) } != nil)
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        let kept = try store.importedTrack(for: text, language: ui)
        precondition(kept == (ui == .english ? second : first) && reader.gameProfiles.count == 2)
        try DialogueAudioFile.validate(reader.dialogueFiles.audio(for: original).appending(path: kept!.key + ".pcm"))
        print("PASS", ui.rawValue, "profile preview, selective copy, both comparison players, individual and bulk choices, selected audio validated")
    }

    private static func run() async throws {
        for ui in AppLanguage.allCases {
            let suite = UUID().uuidString
            let defaults = UserDefaults(suiteName: suite)!
            let root = URL.temporaryDirectory.appending(path: suite)
            defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
            let process = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: root)
            func makeReader() -> Reader {
                Reader(defaults: defaults, warmVoices: false, libraryRoot: root,
                       voice: SubtitleVoice(processes: [.silero: process]), bundledCatalogue: nil)
            }
            let reader = makeReader()
            reader.setVolume(0)
            reader.setInterfaceLanguage(ui)
            let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 540, height: 560),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: OfflineVoicePacks(reader: reader).frame(width: 497))
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(300))
            checkPackControls(reader)
            for pack in VoiceBackend.downloadablePacks {
                let size = pack.modelSize(in: ui)!
                precondition(find { $0.contains(size) } != nil)
                let help = "pack-help-" + pack.rawValue
                try await press(help)
                let expected = pack.packTip!.localized(in: ui)
                guard find({ $0 == expected }) != nil else {
                    throw NSError(domain: "Missing pack tip", code: 3, userInfo: [NSLocalizedDescriptionKey: expected])
                }
                try await press(help)
            }
            precondition(!reader.isChangingVoicePacks)
            print("PASS", ui.rawValue, "\(VoiceBackend.downloadablePacks.count) offline voice pack popovers")
            let voices = VoiceBackend.silero.packVoices.filter { $0.language == ui }
            precondition(reader.missingLanguages(for: .silero, selection: reader.initialSelection(for: .silero)) == [ui])
            for backend in VoiceBackend.downloadablePacks {
                try await press(backend.rawValue + "-picker")
                let local = backend.packVoices.filter { $0.language == ui }
                let size = backend.modelSize(in: ui, languages: [ui])!
                precondition(find { $0.hasSuffix(" · " + size) } != nil)
                try await press(ui.text("Deselect all", "Снять все"))
                guard let apply = find({ $0 == "pack-apply" }), attribute(apply, "AXEnabled") as? Bool == false else {
                    throw NSError(domain: "Empty selection enabled", code: 2)
                }
                for voice in local.isEmpty ? backend.packVoices : local {
                    let play = "pack-preview-" + voice.rawValue
                    try await press(play)
                    precondition(find { $0 == ui.text("Stop", "Остановить") + " · " + voice.title } != nil)
                    try await press(play)
                }
                try await press(ui.text("Cancel", "Отмена"))
            }
            precondition(!reader.isChangingVoicePacks && reader.packSelections.isEmpty)
            let python = root.appending(path: "venv/bin/python")
            try FileManager.default.createDirectory(at: python.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: python)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
            for file in ["v5_6_ru.pt", "v3_en.pt"] { try Data([1]).write(to: root.appending(path: file)) }
            let installed = makeReader()
            window.contentView = NSHostingView(rootView: OfflineVoicePacks(reader: installed).frame(width: 497))
            try await Task.sleep(for: .milliseconds(300))
            checkPackControls(installed)
            precondition(find { $0 == ui.text("Voice settings", "Настройки голосов") + " · Silero" } != nil)
            precondition(find { $0 == ui.text("Voices…", "Голоса…") } == nil)
            try await press("silero-picker")
            try await press(ui.text("Deselect all", "Снять все"))
            try await press("pack-toggle-" + voices[1].rawValue)
            try await press("pack-apply")
            precondition(installed.availableSpeakers(for: ui) == [voices[1]])
            precondition(find { $0.contains("5/8") && $0.contains(ui.text("205 MB", "205 МБ")) } != nil)
            let reopened = makeReader()
            precondition(reopened.availableSpeakers(for: ui) == [voices[1]])
            precondition(reopened.availableSpeakers(for: ui == .english ? .russian : .english).count == 4)
            precondition(reopened.selectedSpeaker(for: ui) == voices[1])
            print("PASS", ui.rawValue, "all pack previews, cancel, Silero selection, fallback and persistence")
            let tera = VoiceProcess(.terattsv2, installedModels: nil, developmentRuntime: root, script: root)
            let manifest = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appending(path: "Voice/terattsv2.files")
            for line in try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n") {
                let file = root.appending(path: String(line.split(separator: " ")[2]))
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data([1]).write(to: file)
            }
            let both = Reader(defaults: defaults, warmVoices: false, libraryRoot: root,
                              voice: SubtitleVoice(processes: [.silero: process, .terattsv2: tera]), bundledCatalogue: nil)
            precondition(both.availableSpeakers(for: .russian).prefix(4) == [.teraF1, .teraF2, .teraM1, .teraM5])
            precondition(both.selectedSpeaker(for: .russian) == .teraF1)
            window.contentView = NSHostingView(rootView: OfflineVoicePacks(reader: both).frame(width: 497))
            try await Task.sleep(for: .milliseconds(300))
            checkPackControls(both)
            precondition(position("terattsv2-picker").x < position("silero-picker").x)
            print("PASS", ui.rawValue, "installed TeraTTSv2 is first and Russian uses ru_f1")
            window.orderOut(nil)
            try await checkProfileOpen(reopened, root: root, ui: ui)
        }
    }
}
