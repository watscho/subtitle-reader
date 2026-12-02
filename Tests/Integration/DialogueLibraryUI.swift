import AppKit
import SwiftUI
@testable import ReaderCore

private struct ImportFixture: View {
    let reader: Reader
    let url: URL
    let imported: (Int) -> Void
    @State private var showsImport = true

    var body: some View {
        CharacterSettingsView(reader: reader)
            .sheet(isPresented: $showsImport) {
                DialogueImportView(reader: reader, file: DialogueImportFile(url: url),
                                   profileID: reader.activeGame.id, onImported: imported)
            }
    }
}

/// Drives only this process's windows and stores all fixtures and preferences in a temporary profile.
@main
@MainActor
struct DialogueLibraryUICheck {
    private static let appAX = AXUIElementCreateApplication(getpid())

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            do {
                for ui in AppLanguage.allCases { try await check(ui) }
                print("PASS English and Russian GTA VI first launch, dialogue UI, character reset, named TSV sync and empty-source feedback")
                exit(EXIT_SUCCESS)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(EXIT_FAILURE)
            }
        }
        app.run()
        exit(EXIT_FAILURE)
    }

    private static func check(_ ui: AppLanguage) async throws {
        let suite = "DialogueLibraryUI-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let process = try voiceWorker(in: root)
        defer { process.unload() }
        let voice = SubtitleVoice(processes: [.silero: process])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        reader.setInterfaceLanguage(ui)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 800, height: 600),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        show(CharacterSettingsView(reader: reader), in: window)
        try await waitFor("built-in GTA VI profile") { named("GTA VI") != nil }
        try await press(ui.text("Settings", "Настройки"))
        let remotePlay = ui.text("PS Remote Play OCR", "Улучшать распознавание в PS Remote Play")
        try await waitFor(remotePlay) {
            guard let toggle = named(remotePlay) else { return false }
            return (attribute(toggle, "AXValue") as? NSNumber)?.boolValue == true
        }
        try await press(ui.text("Cancel", "Отмена"))
        try await waitFor { named(remotePlay) == nil }
        reader.createGame("Orion")
        let profileID = reader.activeGame.id
        let store = try reader.dialogueStore(for: profileID)
        let pilot = ui.text("Pilot", "Пилот")
        let line = ui.text("Engines ready.", "Двигатели готовы.")
        let second = ui.text("Starting the countdown.", "Начинаю отсчёт.")
        let file = root.appending(path: "orion.tsv")
        let tsv = "id\ttext\tlanguage\tspeaker\tcategory\nA\t\(line)\t\(ui.rawValue)\t\(pilot)\tdialogue\nB\t\(second)\t\(ui.rawValue)\t\tdialogue\nC\tMenu\t\(ui.rawValue)\t\tmenu\n"
        try Data(tsv.utf8).write(to: file)
        var imported = -1
        show(ImportFixture(reader: reader, url: file) { imported = $0 }, in: window)
        try await waitFor { named(ui.text("File preview", "Предпросмотр файла")) != nil }
        try await press(ui.text("Import", "Импортировать"))
        try await waitFor { imported == 2 }
        let importedRows = try store.catalog()
        precondition(importedRows.count == 2 && importedRows[0].speakers.count == 1)
        let speakerID = importedRows[0].speakers[0].characterID
        let emptyHistory = try store.history()
        precondition(emptyHistory.isEmpty)

        try await press(ui.text("Dialogue library", "Библиотека реплик"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) != nil }
        try await select(rows: [1], count: 2)
        try await press(ui.text("Add to character…", "Добавить персонажу…"))
        try await select(rows: [0], count: 1)
        try await press(ui.text("Assign", "Назначить"))
        try await waitFor { (try? store.catalog(search: second).first?.speakers.first?.characterID) == speakerID }
        let counts = try store.characterCounts()
        precondition(counts[speakerID]?.phrases == 2 && counts[speakerID]?.occurrences == 0)

        let session = UUID()
        let raw = "OCX " + line
        for _ in 0..<3 {
            try store.record(sessionID: session, occurrenceID: UUID(), date: .now, rawText: raw, finalText: line,
                             language: ui, characterID: nil, rawCaption: "[raw] " + raw)
        }
        reader.dialogueLibraryDidChange(profileID: profileID)
        try await press(ui.text("Session history", "История сеансов"))
        try await select(rows: [0], count: 3)
        try await waitFor { named("[raw] " + raw) != nil && named(ui.text("Corrected from TSV", "Исправлено по TSV")) != nil }
        try await waitFor { named(ui.text("Assign ", "Назначить · ") + pilot) != nil }
        try await select(rows: [0, 1], count: 3)
        try await press(ui.text("Assign speaker…", "Назначить говорящего…"))
        try await select(rows: [0], count: 1)
        try await press(ui.text("Assign", "Назначить"))
        try await waitFor { (try? store.characterCounts()[speakerID]?.occurrences) == 2 }
        let history = try store.history(sessionID: session)
        precondition(history.map(\.characterID) == [speakerID, speakerID, nil])
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) == nil }
        let card = ui.text("Lines · 2    Appearances · 2", "Реплики · 2    Появления · 2")
        try await press(card)
        let prepare = ui.text("Prepare character’s lines", "Подготовить реплики персонажа")
        let requestLog = root.appending(path: "requests")
        try await press(prepare)
        try await waitFor { FileManager.default.fileExists(atPath: requestLog.path) }
        try await press(ui.text("Cancel preparation", "Отменить подготовку"))
        try await waitFor { named(ui.text("Preparation stopped · \(pilot)", "Подготовка остановлена · \(pilot)")) != nil }
        try await press(prepare)
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) == nil }
        try await press(card)
        let ready = ui.text("Ready · \(pilot) · 2", "Готово · \(pilot) · 2")
        try await waitFor { named(ready) != nil }
        let requests = try String(contentsOf: requestLog, encoding: .utf8)
        precondition(requests.contains(line) && requests.contains(second))
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) == nil }

        let reopened = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        precondition(reopened.activeGame.id == profileID && reopened.interfaceLanguage == ui)
        show(CharacterSettingsView(reader: reopened), in: window)
        try await press(card)
        try await press(prepare)
        try await waitFor { named(ready) != nil }
        let afterRestart = try String(contentsOf: requestLog, encoding: .utf8)
        precondition(afterRestart == requests)
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) == nil }

        try Data("id\ttext\tlanguage\nA\tBroken\t??\n".utf8).write(to: file)
        show(ImportFixture(reader: reopened, url: file) { _ in preconditionFailure("Invalid import committed") }, in: window)
        try await waitFor { named(ui.text("File preview", "Предпросмотр файла")) != nil }
        try await press(ui.text("Import", "Импортировать"))
        try await waitFor {
            named(ui.text("TSV row 2: Missing or unsupported language.", "Строка TSV 2: Неизвестный или пустой язык.")) != nil
        }
        let retained = try store.characterCounts()[speakerID]
        precondition(retained?.phrases == 2 && retained?.occurrences == 2)
        try await press(ui.text("Cancel", "Отмена"))
        let reset = ui.text("Reset settings…", "Сбросить настройки…")
        let sync = ui.text("Sync with TSV", "Синхронизировать с TSV")
        let oldVoice: SubtitleSpeaker = ui == .russian ? .xenia : .emma
        reopened.assignCharacterVoice(oldVoice, id: speakerID)
        reopened.setCharacterPlayback(.foreground, id: speakerID)
        try await press(reset)
        try await press(ui.text("Cancel", "Отмена"))
        precondition(reopened.characters.games[reopened.activeGame.rosterKey]?[speakerID]?.voiceID == oldVoice.rawValue)
        try await press(reset)
        try await press(ui.text("Reset settings", "Сбросить настройки"))
        try await waitFor {
            named(ui.text("Character settings reset · 1", "Настройки персонажей сброшены · 1")) != nil &&
                named(ui.text("Approved · 1", "Одобренные · 1")) != nil
        }
        let sameSpeaker = reopened.characters.games[reopened.activeGame.rosterKey]?[speakerID]
        precondition(sameSpeaker?.status == .approved && sameSpeaker?.voiceID == nil && sameSpeaker?.playback == nil)
        try await press(sync)
        try await waitFor {
            named(ui.text("All TSV names are already in the list.", "Все имена из TSV уже в списке.")) != nil
        }
        try await press(ui.text("Dialogue library", "Библиотека реплик"))
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) != nil }
        reopened.createGame("Other test game")
        try await waitFor { named(ui.text("Import TSV…", "Импорт TSV…")) == nil }
        let otherRows = try reopened.dialogueStore(for: reopened.activeGame.id).catalog()
        precondition(reopened.activeGame.id != profileID && otherRows.isEmpty)
        try await press(sync)
        try await waitFor {
            named(ui.text("The imported TSV files have no speaker names.", "В загруженных TSV нет имён говорящих.")) != nil
        }
    }

    private static func voiceWorker(in root: URL) throws -> VoiceProcess {
        let bin = root.appending(path: "venv/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appending(path: "python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        for name in ["v5_6_ru.pt", "v3_en.pt"] { try Data([1]).write(to: root.appending(path: name)) }
        let script = root.appending(path: "worker.py")
        try #"""
import base64, json, sys, time
from pathlib import Path
print('{"ready":true}', flush=True)
for raw in sys.stdin:
    request = json.loads(raw)
    with (Path(sys.argv[1]) / "requests").open("a") as log:
        print(request["text"], file=log)
    time.sleep(0.5)
    pcm = base64.b64encode(bytes(1024)).decode()
    print(json.dumps({"id": request["id"], "pcm": pcm, "finished": False}), flush=True)
    print(json.dumps({"id": request["id"], "finished": True}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)
        return VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script)
    }

    private static func show(_ view: some View, in window: NSWindow) {
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> Any? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func elements() -> [AXUIElement] {
        func children(_ parent: AXUIElement, _ depth: Int) -> [AXUIElement] {
            guard depth < 22 else { return [] }
            return [parent] + (attribute(parent, "AXChildren") as? [AXUIElement] ?? []).flatMap { children($0, depth + 1) }
        }
        let all = (attribute(appAX, "AXWindows") as? [AXUIElement] ?? []).flatMap { children($0, 0) }
        if let sheet = all.last(where: { attribute($0, "AXRole") as? String == "AXSheet" }) {
            return children(sheet, 0)
        }
        return all
    }

    private static func named(_ name: String, actionable: Bool = false) -> AXUIElement? {
        elements().first { element in
            if actionable, attribute(element, "AXEnabled") as? Bool == false { return false }
            return ["AXTitle", "AXDescription", "AXValue"].contains { attribute(element, $0) as? String == name }
        }
    }

    private static func press(_ name: String) async throws {
        try await waitFor(name) {
            guard let element = named(name, actionable: true) else { return false }
            return AXUIElementPerformAction(element, "AXPress" as CFString) == .success
        }
    }

    private static func select(rows: [Int], count: Int) async throws {
        try await waitFor("select \(rows) in \(count) rows") {
            guard let table = elements().first(where: {
                (attribute($0, "AXRows") as? [AXUIElement])?.count == count
            }), let available = attribute(table, "AXRows") as? [AXUIElement] else { return false }
            return AXUIElementSetAttributeValue(table, "AXSelectedRows" as CFString, rows.map { available[$0] } as CFArray) == .success
        }
    }

    private static func waitFor(_ operation: String = #function, _ test: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(6)
        repeat {
            if test() { return }
            try await Task.sleep(for: .milliseconds(50))
        } while Date.now < deadline
        let visible = elements().compactMap { element -> String? in
            (attribute(element, "AXDescription") ?? attribute(element, "AXTitle") ?? attribute(element, "AXValue")) as? String
        }.filter { !$0.isEmpty }
        throw NSError(domain: "DialogueLibraryUI", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "\(operation). Visible controls: \(visible.joined(separator: " | "))"])
    }
}
