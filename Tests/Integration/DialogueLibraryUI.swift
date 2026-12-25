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
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // This driver edits through AX and the field editor. A key addressed to
        // a focused test field must not change the search or the voice preset.
        // Leave other applications' events and the user's active app alone.
        let keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            event.modifierFlags.contains(.command) ? event : nil
        }
        precondition(keyboardMonitor != nil)
        Task {
            do {
                for ui in AppLanguage.allCases { try await check(ui) }
                print("PASS English and Russian voice editor, catalogue and session audio, GTA VI import controls and character sync")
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
        let vox = VoiceProcess(.voxcpm2, installedModels: nil, developmentRuntime: root, script: root.appending(path: "worker.py"))
        defer { process.unload(); vox.unload() }
        let voice = SubtitleVoice(processes: [.silero: process, .voxcpm2: vox])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        reader.setInterfaceLanguage(ui)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 800, height: 600),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        try await checkProfileDeletion(ui, reader: reader, defaults: defaults, window: window)
        show(ReaderAboutView(language: ui), in: window)
        try await waitFor("localized minimum system requirements") {
            named(ui.text("Minimum system requirements", "Минимальные системные требования")) != nil
                && named(ui.text("Mac with Apple silicon (arm64), macOS 15.0 or later.",
                                 "Mac с чипом Apple (arm64) и macOS 15.0 или новее.")) != nil
        }
        show(ReaderVoiceGroup(reader: reader), in: window)
        for language in [ui, ui == .english ? AppLanguage.russian : .english, ui] {
            reader.setInterfaceLanguage(language)
            try await waitFor("only the active language has voice controls") {
                let heading = language.text("Subtitle voices", "Голоса субтитров")
                guard let headingElement = named(heading), attribute(headingElement, "AXRole") as? String == "AXHeading" else { return false }
                return [language.text("English voice", "Русский голос"),
                        language.text("Test English voice", "Проверить русский голос"),
                        language.text("Import English voice", "Добавить русский голос")].allSatisfy { named($0) != nil }
                    && [language.text("Russian voice", "Английский голос"),
                        language.text("Test Russian voice", "Проверить английский голос"),
                        language.text("Import Russian voice", "Добавить английский голос")].allSatisfy { named($0) == nil }
            }
        }
        show(VStack(alignment: .leading) {
            ReaderVoiceGroup(reader: reader)
            ReaderVoiceStatus(reader: reader)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading), in: window)
        let holdReady = root.appending(path: "hold-voice-ready")
        let holdPCM = root.appending(path: "hold-voice-pcm")
        try Data().write(to: holdReady)
        try Data().write(to: holdPCM)
        let phaseTitle = { (phase: VoiceProcess.StartupPhase) in
            VoiceStartup(backend: .silero, phase: phase).message.localized(in: ui)
        }
        let voiceReady = ui.text("Ready", "Готово")
        let captureMessage = reader.status.localized(in: ui)
        try await waitFor("idle main window status") { named(voiceReady) != nil && named(captureMessage) != nil }
        func captureFrameNow() -> CGRect? {
            frame(elements().first { attribute($0, "AXRole") as? String == "AXStaticText" && attribute($0, "AXValue") as? String == captureMessage })
        }
        try await waitFor("capture text has a native frame") { captureFrameNow() != nil }
        // Allow AppKit to finish installing the replacement hosting view before sampling screen coordinates.
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(350))
        let captureFrame = captureFrameNow()
        reader.previewVoice(ui, speaker: reader.availableSpeakers(for: ui).first { $0.backend == .silero }, sample: "Test")
        for (message, gate) in [(phaseTitle(.loading), holdReady), (phaseTitle(.generating), holdPCM)] {
            try await waitFor("main window keeps capture instructions in place during " + message) {
                named(message) != nil && captureFrame != nil && captureFrameNow() == captureFrame
            }
            try FileManager.default.removeItem(at: gate)
        }
        try await waitFor("main window returns to Ready in place") {
            !voice.isSpeaking && named(voiceReady) != nil && captureFrameNow() == captureFrame
        }
        process.unload()
        show(CharacterSettingsView(reader: reader), in: window)
        try await waitFor("built-in GTA VI profile") { named("GTA VI") != nil }
        try await waitFor("voice settings next to a voice") {
            named(ui.text("Voice settings", "Настроить голос"), actionable: true) != nil
        }
        for width in [700, 740, 800, 880, 1100] {
            window.setContentSize(NSSize(width: width, height: 775))
            try await checkRosterRows(ui, width: width)
            try await waitFor("single-line selection count at width \(width)") {
                guard let count = named(ui.text("0 selected", "Выбрано 0")),
                      let raw = attribute(count, "AXSize") else { return false }
                var size = CGSize.zero
                AXValueGetValue(raw as! AXValue, .cgSize, &size)
                return size.width > 45 && size.height <= 20
            }
        }
        try await press(ui.text("Ignored names · 0", "Игнорируемые имена · 0"))
        try await waitFor("no group assignment on ignored tab") { named(ui.text("0 selected", "Выбрано 0")) == nil }
        try await checkRosterRows(ui, width: 1100)
        let listTitle = ui.text("Character list", "Список персонажей")
        try await waitFor("empty roster still has a group heading") { named(listTitle) != nil }
        let approvedCount = reader.characters.roster(for: reader.activeGame.rosterKey).characters.filter {
            $0.language == ui && $0.status == .approved && !$0.isHidden
        }.count
        try await press(ui.text("Approved · ", "Одобренные · ") + String(approvedCount))
        try await checkRosterScroll(ui, window: window, title: listTitle)
        try await press(ui.text("New · 0", "Новые · 0"))
        window.setContentSize(NSSize(width: 820, height: 775))
        try await checkVoiceEditor(ui, reader: reader, voice: voice, root: root)
        try await checkCharacterTuning(ui, reader: reader, voice: voice, defaults: defaults)
        try FileManager.default.removeItem(at: root.appending(path: "requests"))
        let readyProfiles = ui.text("Ready-made profiles", "Готовые профили")
        let gtaProfile = ReadyGameProfile.gtaRussian.title.localized(in: ui)
        let newProfile = ReadyGameProfile.gtaRussianNew.title.localized(in: ui)
        let install = ui.text("Download and install", "Скачать и установить")
        let resume = ui.text("Resume", "Продолжить")
        let cancelDownload = ui.text("Cancel download", "Отменить загрузку")
        let profileBeforePreview = reader.activeGame.id
        try await press(readyProfiles)
        try await waitFor("ready-made profile and install action") {
            named(gtaProfile) != nil && named(newProfile) != nil && named(install, actionable: true) != nil
        }
        try await press(ui.text("Close", "Закрыть"))
        try await waitFor("close ready-made profiles") { named(gtaProfile) == nil }
        let checkpoint = ReadyProfileDownload.archive(for: .gtaRussian, in: reader.dialogueFiles.root)
        try FileManager.default.createDirectory(at: checkpoint.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 65_536).write(to: checkpoint)
        try await press(readyProfiles)
        try await waitFor("a saved download can be resumed or canceled") {
            named(resume, actionable: true) != nil && named(cancelDownload, actionable: true) != nil
        }
        try await press(cancelDownload)
        try await waitFor("cancel removes the saved download") {
            named(install, actionable: true) != nil && !FileManager.default.fileExists(atPath: checkpoint.path)
        }
        try await press(ui.text("Close", "Закрыть"))
        try await waitFor("close ready-made profiles after cancel") { named(gtaProfile) == nil }
        precondition(reader.activeGame.id == profileBeforePreview)
        let gtaSource = ui.text("GTA VI subtitles on GitHub", "Субтитры GTA VI на GitHub")
        func hasDownloadHint() -> Bool {
            named(gtaSource) != nil || elements().contains {
                (attribute($0, "AXValue") as? String)?.contains("Download ZIP") == true
            }
        }
        let gtaImport = ui.text("Import subtitles…", "Импорт субтитров…")
        let oldArchiveImport = ui.text("Import Russian and English…", "Импорт русского и английского…")
        precondition(named(gtaSource) == nil && named(gtaImport) == nil)
        try await press(ui.text("Dialogue library", "Библиотека реплик"))
        try await waitFor("subtitle import and catalogue without the GitHub download hint") {
            !hasDownloadHint() && named(gtaImport, actionable: true) != nil && named(oldArchiveImport) == nil
                && named(ui.text("Lines", "Список реплик")) != nil
        }
        try await openLibraryTab(ui, history: true)
        try await waitFor("history frame and unified import") {
            !hasDownloadHint() && named(ui.text("Lines", "Список реплик")) != nil && named(gtaImport, actionable: true) != nil
        }
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(gtaImport) == nil }
        try await press(ui.text("Settings", "Настройки"))
        let remotePlay = ui.text("PS Remote Play OCR", "Улучшать распознавание в PS Remote Play")
        try await waitFor(remotePlay) {
            guard let toggle = named(remotePlay) else { return false }
            return (attribute(toggle, "AXValue") as? NSNumber)?.boolValue == true
        }
        let exampleName = ui.text("Jason", "Джейсон")
        let exampleSpeech = ui.text("Over here!", "Сюда!")
        let exampleCaption = exampleName + ": " + exampleSpeech
        try await waitFor("speaker format, sample and parsed preview agree") {
            let captions = elements().filter { attribute($0, "AXValue") as? String == exampleCaption }
            return captions.count >= 2 && named(exampleName) != nil && named(exampleSpeech) != nil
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
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) != nil }
        try await select(rows: [1], count: 2)
        try await press(ui.text("Add to character…", "Добавить персонажу…"))
        try await select(rows: [0], count: 1)
        try await press(ui.text("Assign", "Назначить"))
        try await waitFor { (try? store.catalog(search: second).first?.speakers.first?.characterID) == speakerID }
        let counts = try store.characterCounts()
        precondition(counts[speakerID]?.phrases == 2 && counts[speakerID]?.occurrences == 0)

        let session = UUID()
        let raw = "OCX " + line
        for finalText in [line, line, second] {
            let rawText = "OCX " + finalText
            try store.record(sessionID: session, occurrenceID: UUID(), date: .now, rawText: rawText, finalText: finalText,
                             language: ui, characterID: nil, rawCaption: "[raw] " + rawText)
        }
        reader.dialogueLibraryDidChange(profileID: profileID)
        try await openLibraryTab(ui, history: true)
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
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) == nil }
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
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) == nil }
        try await press(card)
        let ready = ui.text("Ready · \(pilot) · 2", "Готово · \(pilot) · 2")
        try await waitFor { named(ready) != nil }
        let requests = try String(contentsOf: requestLog, encoding: .utf8)
        precondition(requests.contains(line) && requests.contains(second))
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) == nil }

        let reopened = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        precondition(reopened.activeGame.id == profileID && reopened.interfaceLanguage == ui)
        show(CharacterSettingsView(reader: reopened), in: window)
        try await press(card)
        try await press(prepare)
        try await waitFor { named(ready) != nil }
        let afterRestart = try String(contentsOf: requestLog, encoding: .utf8)
        precondition(afterRestart == requests)
        try await checkCachedTracks(ui, reader: reopened, store: store, phrase: importedRows[0], root: root)
        try await press(ui.text("Done", "Готово"))
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) == nil }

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
        let deleteNames = ui.text("Delete all names…", "Удалить все имена…")
        let cancel = ui.text("Cancel", "Отмена")
        let delete = ui.text("Delete", "Удалить")
        try await press(deleteNames)
        try await press(cancel)
        try await waitFor { named(ui.text("Delete names", "Удалить имена")) == nil }
        precondition(reopened.characters.games[reopened.activeGame.rosterKey]?[speakerID]?.isHidden == false)
        try await press(deleteNames)
        try await press(ui.text("Delete names", "Удалить имена"))
        try await waitFor { reopened.characters.games[reopened.activeGame.rosterKey]?[speakerID]?.isHidden == true }
        let afterRemoval = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        precondition(afterRemoval.characters.games[afterRemoval.activeGame.rosterKey]?[speakerID]?.isHidden == true)
        try await press(sync)
        try await waitFor { reopened.characters.games[reopened.activeGame.rosterKey]?[speakerID]?.isHidden == false }
        try await press(ui.text("Dialogue library", "Библиотека реплик"))
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) != nil }
        try await select(rows: [1], count: 2)
        try await press(ui.text("Delete line…", "Удалить реплику…"))
        try await confirmDeletion(delete) { (try? store.catalog().count) == 1 }
        let deleteAll = ui.text("Delete entire catalogue…", "Удалить весь каталог…")
        try await press(deleteAll)
        try await press(cancel)
        try await waitFor { named(delete) == nil && named(deleteAll, actionable: true) != nil }
        let afterCancel = try store.catalog()
        precondition(afterCancel.count == 1)
        try await press(deleteAll)
        try await confirmDeletion(delete) { (try? store.catalog().isEmpty) == true }
        try await openLibraryTab(ui, history: true)
        try await checkHistoryAudio(ui, reader: reopened, store: store, session: session, root: root, vox: vox)
        try await checkSelectAllPages(ui, reader: reopened, store: store, session: session, root: root)
        try await select(rows: [0,1], count: 3)
        try await press(ui.text("Delete selected…", "Удалить выбранные…"))
        try await confirmDeletion(delete) { (try? store.history(sessionID: session).count) == 1 }
        try await press(ui.text("Delete session…", "Удалить сеанс…"))
        try await press(cancel)
        try await waitFor { named(delete) == nil && named(ui.text("Delete session…", "Удалить сеанс…"), actionable: true) != nil }
        try await press(ui.text("Delete session…", "Удалить сеанс…"))
        try await confirmDeletion(delete) { (try? store.sessions().isEmpty) == true }
        reopened.createGame("Other test game")
        try await waitFor { named(ui.text("Import subtitles…", "Импорт субтитров…")) == nil }
        let otherRows = try reopened.dialogueStore(for: reopened.activeGame.id).catalog()
        precondition(reopened.activeGame.id != profileID && otherRows.isEmpty)
        try await press(sync)
        try await waitFor {
            named(ui.text("The imported TSV files have no speaker names.", "В загруженных TSV нет имён говорящих.")) != nil
        }
        try await checkCatalogueSelection(ui, reader: reopened, window: window, root: root)
        try await checkMixedRecordingModels(ui, reader: reopened, window: window, root: root)
        let relaunched = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice)
        let bilingualID = reopened.activeGame.id
        precondition(relaunched.activeGame.id == bilingualID)
        show(DialogueLibraryView(reader: relaunched, selection: DialogueLibrarySelection(profileID: bilingualID)), in: window)
        try await press(ui.text("Without audio", "Без аудио"))
        try await expectRecordingModel("VoxCPM2")
        try await openLibraryTab(ui, history: true)
        try await press(ui.text("Without audio", "Без аудио"))
        try await expectRecordingModel("VoxCPM2")
        let auto = ui.text("Auto", "Авто")
        try await chooseMenuItem(auto, current: "VoxCPM2", inViewWith: ui.text("Record selected", "Озвучить выбранные"))
        try await openLibraryTab(ui, history: false)
        try await press(ui.text("Without audio", "Без аудио"))
        try await expectRecordingModel(auto)
        let saved = GameWorkspace.load(from: defaults)
        precondition(saved.active.id == bilingualID && saved.active.missingRecordingModel == nil)
        relaunched.selectGame(profileID)
        show(DialogueLibraryView(reader: relaunched, selection: DialogueLibrarySelection(profileID: profileID)), in: window)
        try await press(ui.text("Without audio", "Без аудио"))
        try await expectRecordingModel("Silero")
        let speaker = SubtitleSpeaker.qwenDesignRussian
        show(VoiceTuningButton(reader: relaunched, speaker: speaker), in: window)
        try await press(ui.text("Voice settings", "Настроить голос"))
        try await waitFor("untouched voice starts in Auto") {
            named(ui.text("For this line · Calm", "Для этой реплики · Спокойно")) != nil
                && directionText() == VoiceDirectionPreset.calm.prompt
        }
        try await chooseMenuItem(ui.text("No instruction", "Без инструкции"), current: auto, inViewWith: ui.text("Save", "Сохранить"))
        try await press(ui.text("Save", "Сохранить"))
        try await waitFor("explicitly disabled direction survives save") {
            !GameWorkspace.load(from: defaults).active.tuning(for: speaker).usesAutomaticDirection
                && window.attachedSheet == nil && named(ui.text("Save", "Сохранить")) == nil
        }
        let oldTuning = VoiceTuning(pitch: 2, gain: -3, direction: "An existing custom direction.")
        relaunched.setVoiceTuning(oldTuning, for: speaker, profileID: profileID)
        precondition(relaunched.activeGame.tuning(for: speaker) == oldTuning)
        show(VoiceTuningButton(reader: relaunched, speaker: speaker), in: window)
        let open = ui.text("Voice settings", "Настроить голос")
        let save = ui.text("Save", "Сохранить")
        let preset = VoiceDirectionPreset.all[1]
        try await press(open)
        try await chooseMenuItem(preset.title.localized(in: ui), current: ui.text("Custom text", "Свой текст"), inViewWith: save)
        try await waitFor("preset replaces custom direction") { directionText() == preset.prompt }
        try await press(ui.text("Cancel", "Отмена"))
        try await waitFor("voice editor cancelled") { named(save) == nil }
        precondition(relaunched.activeGame.tuning(for: speaker) == oldTuning)
        try await press(open)
        try await chooseMenuItem(preset.title.localized(in: ui), current: ui.text("Custom text", "Свой текст"), inViewWith: save)
        try await chooseMenuItem(auto, current: preset.title.localized(in: ui), inViewWith: save)
        for (line, tone) in [(ui.text("Hands up!", "Руки вверх!"), VoiceDirectionPreset.stern),
                             (ui.text("I'm scared.", "Мне страшно."), .frightened)] {
            try await waitFor("change the Auto sample") {
                guard let field = elements().first(where: { attribute($0, "AXIdentifier") as? String == "voice-preview-text" })
                else { return false }
                _ = AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
                return AXUIElementSetAttributeValue(field, "AXValue" as CFString, line as CFString) == .success
            }
            try await waitFor("Auto follows the sample text") { directionText() == tone.prompt }
        }
        try await press(save)
        try await waitFor("persist Auto without saving the sample's specific emotion") {
            let saved = GameWorkspace.load(from: defaults).active.tuning(for: speaker)
            return saved.usesAutomaticDirection && saved.direction.isEmpty && named(save) == nil
        }
        try await press(open)
        try await waitFor("restored Auto in the voice editor") { directionText() == VoiceDirectionPreset.calm.prompt }
        let edited = preset.prompt + " Pause briefly."
        try await waitFor("edit the inserted instruction") {
            guard let field = directionField() else { return false }
            _ = AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
            return AXUIElementSetAttributeValue(field, "AXValue" as CFString, edited as CFString) == .success
        }
        try await press(save)
        var expected = oldTuning
        expected.direction = edited
        try await waitFor("only the edited instruction is saved") {
            GameWorkspace.load(from: defaults).active.tuning(for: speaker) == expected
        }
    }

    private static func checkRosterScroll(_ ui: AppLanguage, window: NSWindow, title: String) async throws {
        @MainActor func findScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, let doc = scroll.documentView,
               doc.frame.height - scroll.contentView.bounds.height > 100 { return scroll }
            return view.subviews.lazy.compactMap { findScroll($0) }.first
        }
        @MainActor func fixedPositions() -> [CGPoint] {
            let search = elements().first { attribute($0, "AXIdentifier") as? String == "roster-search" }
            return [search, named(title)].compactMap {
                guard let element = $0, let raw = attribute(element, "AXPosition") else { return nil }
                var p = CGPoint.zero
                return AXValueGetValue(raw as! AXValue, .cgPoint, &p) ? p : nil
            }
        }
        try await waitFor("roster can scroll beneath its fixed heading") {
            guard let content = window.contentView, let scroll = findScroll(content), named(title) != nil else { return false }
            let positions = fixedPositions()
            guard positions.count == 2, positions[1].y > positions[0].y else { return false }
            let clip = scroll.contentView
            let start = clip.bounds.origin
            clip.scroll(to: CGPoint(x: start.x, y: start.y + 80))
            scroll.reflectScrolledClipView(clip)
            return abs(clip.bounds.origin.y - start.y) > 60 && fixedPositions() == positions
        }
    }

    private static func frame(_ element: AXUIElement?) -> CGRect? {
        guard let element, let rawPosition = attribute(element, "AXPosition"), let rawSize = attribute(element, "AXSize") else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(rawPosition as! AXValue, .cgPoint, &origin)
        AXValueGetValue(rawSize as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    private static func checkRosterRows(_ ui: AppLanguage, width: Int) async throws {
        try await waitFor("four filters above search and three actions at width \(width)") {
            let all = elements()
            @MainActor func byID(_ id: String) -> AXUIElement? { all.first { attribute($0, "AXIdentifier") as? String == "roster-" + id } }
            let filters = ["name", "gender", "voice", "playback"].compactMap { frame(byID($0)) }
            guard let search = frame(byID("search")) else { return false }
            let actions = [ui.text("Delete all names…", "Удалить все имена…"), ui.text("Reset settings…", "Сбросить настройки…"),
                           ui.text("Sync with TSV", "Синхронизировать с TSV")].compactMap { frame(named($0)) }
            func row(_ frames: [CGRect]) -> Bool {
                frames.count == 4 && frames.allSatisfy { abs($0.midY - frames[0].midY) < 5 && $0.width > 45 }
                    && zip(frames, frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX + 1 }
            }
            return row(filters) && row([search] + actions) && search.minY > filters[0].maxY && search.width >= 95
        }
    }

    private static func directionField() -> AXUIElement? {
        elements().first { attribute($0, "AXIdentifier") as? String == "voice-direction-text" }
    }

    private static func directionText() -> String? {
        directionField().flatMap { attribute($0, "AXValue") as? String }
    }

    private static func checkCatalogueSelection(_ ui: AppLanguage, reader: Reader, window: NSWindow, root: URL) async throws {
        let id = reader.activeGame.id, store = try reader.dialogueStore(for: id), session = UUID()
        let cast = try reader.ensureDialogueCharacter(named: ui.text("Test pilot", "Пилот теста"), language: ui, profileID: id)
        let prefix = ui.text("Flight", "Полёт"), original: SubtitleSpeaker = ui == .russian ? .xenia : .emma
        let key = String(repeating: "a", count: 64), otherRoute = String(repeating: "b", count: 64)
        let pcm = reader.dialogueFiles.audio(for: id).appendingPathComponent(key + ".pcm")
        let writer = try DialogueAudioFile.Writer(pcm)
        try writer.append(Data(repeating: 0, count: 512), rate: 24_000)
        try writer.finish()
        let tuning = VoiceTuning(pitch: -1, tempo: 1.1, gain: 2)
        for index in 0..<55 {
            let line = index == 52 ? ui.text("Landing", "Посадка") : "\(prefix) \(index)"
            try store.record(sessionID: session, occurrenceID: UUID(), date: .now, rawText: line,
                             finalText: line, language: ui, characterID: index == 53 ? nil : cast)
            if index == 54 { continue }
            for route in (index == 0 ? [key, otherRoute] : [key]) {
                let track = DialogueCachedTrack(key: key, routeKey: route, catalogueText: line, spokenText: line,
                                               speaker: original, previousDialogue: route == key ? nil : "Intro",
                                               compactPauses: false, tuning: tuning, originalSpeakerID: original.rawValue)
                try store.saveTrack(track)
            }
        }
        try Data().write(to: root.appending(path: "fast-worker"))
        reader.dialogueLibraryDidChange(profileID: id)
        show(DialogueLibraryView(reader: reader, selection: DialogueLibrarySelection(profileID: id, characterID: cast)), in: window)
        let all = ui.text("Select all", "Выбрать все"), toggle = ui.text("With audio", "С аудио")
        func selected(_ count: Int) -> String { ui.text("Selected · \(count)", "Выбрано · \(count)") }
        try await press(toggle)
        try await press(all)
        try await waitFor("select the character's 53 recorded lines") { named(selected(53)) != nil }
        try await setSearch(prefix)
        try await waitFor("search clears catalogue selection") { named(selected(0)) != nil }
        // Reproduce a stray keystroke locally, without posting to the desktop.
        let strayKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil,
                                   characters: "о", charactersIgnoringModifiers: "о",
                                   isARepeat: false, keyCode: 31)!
        NSApp.sendEvent(strayKey)
        precondition(named(prefix) != nil, "Keyboard input changed the catalogue filter")
        try await press(ui.text("Next page", "Следующая страница"))
        try await press(all)
        try await waitFor("both pages selected from page two") {
            named(selected(52)) != nil && elements().contains { (attribute($0, "AXSelectedRows") as? [AXUIElement])?.count == 2 }
        }
        try await select(rows: [0], count: 2)
        try await waitFor("keep previous page selected") { named(selected(51)) != nil }
        try await press(ui.text("Clear selection", "Снять выбор"))
        try await press(all)
        try await press(ui.text("Regenerate tracks…", "Пересоздать дорожки…"))
        let phraseIDs = try store.catalogueSelection(search: prefix, characterID: cast, audio: .withAudio).ids
        let phrases = try store.catalogueAudioPhrases(ids: phraseIDs.sorted()[...], characterID: cast)
        let first = phraseIDs.min()!
        try await waitFor("all matching takes in the catalogue review") { named(ui.text("Selected tracks · 53", "Выбрано дорожек · 53")) != nil }
        try await waitFor("leave a second take untouched") {
            guard let box = elements().first(where: { attribute($0, "AXIdentifier") as? String == "batch-track-\(first)-\(otherRoute)" &&
                attribute($0, "AXRole") as? String == "AXCheckBox" }) else { return false }
            return AXUIElementPerformAction(box, "AXPress" as CFString) == .success
        }
        try await chooseMenuItem("VoxCPM2", current: ui.text("Choose a model", "Выберите модель"),
                                 inViewWith: ui.text("Regenerate tracks", "Пересоздать дорожки"))
        try await press(ui.text("Regenerate tracks · 52", "Пересоздать дорожки · 52"))
        try await waitFor("regenerate 52 catalogue lines", timeout: 60) {
            named(ui.text("Tracks regenerated · 52", "Пересоздано дорожек · 52")) != nil
        }
        let updated = try store.cachedTracks(for: phrases).values.flatMap { $0 }
        precondition(updated.count == 53 && updated.filter { $0.speaker.backend == .voxcpm2 && $0.tuning == tuning }.count == 52)
        precondition(updated.contains { $0.key == key && $0.routeKey == otherRoute })
        try await press(all)
        let delete = ui.text("Delete tracks…", "Удалить дорожки…")
        try await press(delete)
        try await press(ui.text("Cancel", "Отмена"))
        try await press(delete)
        try await press(ui.text("Delete tracks · 53", "Удалить дорожки · 53"))
        try await waitFor("delete 53 catalogue tracks", timeout: 30) { named(ui.text("Tracks deleted · 53", "Удалено дорожек · 53")) != nil }
        let retained = try store.catalog(audio: .withAudio)
        let surviving = try store.catalog()
        let events = try store.history(sessionID: session)
        precondition(retained.count == 2 && surviving.count == 55 && events.count == 55)
        precondition(Set(retained.map(\.text)) == [ui.text("Landing", "Посадка"), "\(prefix) 53"])
        try DialogueAudioFile.validate(pcm)

        let ready = "\(prefix) ready", imported = "\(prefix) imported"
        let tsv = root.appending(path: "additional.tsv")
        try "text\tspeaker\n\(ready)\tPilot\n\(imported)\tPilot\nHangar\tPilot\n\(prefix) ground\t\n"
            .write(to: tsv, atomically: true, encoding: .utf8)
        try store.importTSV(url: tsv, source: "Additional", mapping: DialogueTSVMapping(text: 0, fixedLanguage: ui, speaker: 1)) { _,_ in cast }
        let other = try reader.ensureDialogueCharacter(named: "Ground", language: ui, profileID: id)
        let importedPhrase = try store.catalog(search: imported)[0]
        try store.link(phraseID: importedPhrase.id, characterID: other)
        let missingFile = String(repeating: "d", count: 64)
        for (text, fileKey) in [(ready, key), (imported, missingFile)] {
            try store.saveTrack(DialogueCachedTrack(key: fileKey, routeKey: fileKey, catalogueText: text, spokenText: text,
                speaker: original, previousDialogue: nil, compactPauses: false, tuning: nil, originalSpeakerID: original.rawValue))
        }
        reader.setSpeaker(ui == .russian ? .voxFemaleRU : .voxFemale)
        reader.assignCharacterVoice(original, id: cast)
        reader.setVoiceTuning(tuning, for: original, profileID: id)
        reader.dialogueLibraryDidChange(profileID: id)
        try await press(ui.text("Without audio", "Без аудио"))
        try await press(ui.text("Next page", "Следующая страница"))
        try await press(all)
        try await waitFor("select all 54 missing matches from the last page") {
            named(selected(54)) != nil && elements().contains { (attribute($0, "AXSelectedRows") as? [AXUIElement])?.count == 4 }
        }
        let record = ui.text("Record selected", "Озвучить выбранные")
        let override: SubtitleSpeaker = ui == .russian ? .voxFemaleRU : .voxFemale
        let overrideTuning = VoiceTuning(pitch: 2, tempo: 0.95, gain: -1, direction: "Calm")
        reader.setVoiceTuning(overrideTuning, for: override, profileID: id)
        try await chooseMenuItem("VoxCPM2", current: ui.text("Auto", "Авто"), inViewWith: record)
        try await press(record)
        try await waitFor("finish recording both catalogue pages", timeout: 60) {
            named(ui.text("Recordings created · 54", "Создано дорожек · 54")) != nil &&
                named(ui.text("No lines found", "Реплики не найдены")) != nil && named(record, actionable: true) == nil
        }
        let recorded = try store.catalog(search: prefix, characterID: cast, audio: .withAudio)
        let takes = try store.cachedTracks(for: recorded).values.flatMap { $0 }
        precondition(takes.count == 55 && takes.filter { $0.speaker == override && $0.tuning == overrideTuning && $0.originalSpeakerID == original.rawValue }.count == 54)
        precondition(takes.contains { $0.catalogueText == ready && $0.key == key })
        let excluded = try store.catalog(audio: .withoutAudio)
        let finalHistory = try store.history(sessionID: session)
        precondition(Set(excluded.map(\.text)) == ["Hangar", "\(prefix) ground"] && finalHistory.count == events.count)
        try await press(ui.text("With audio", "С аудио"))
        try await press(all)
        try await waitFor("completed recordings move into With audio") { named(selected(55)) != nil }
    }

    private static func checkMixedRecordingModels(_ ui: AppLanguage, reader: Reader, window: NSWindow, root: URL) async throws {
        // This temporary Silero runtime has English only. VoxCPM2 supports both selected languages.
        try FileManager.default.removeItem(at: root.appending(path: "v5_6_ru.pt"))
        reader.createGame("Bilingual model selection")
        let id = reader.activeGame.id, store = try reader.dialogueStore(for: id), session = UUID()
        for i in 0..<51 {
            let line = i == 50 ? "Готово." : "Ready \(i)."
            try store.record(sessionID: session, occurrenceID: UUID(), date: .now, rawText: line, finalText: line,
                             language: i == 50 ? .russian : .english, characterID: nil)
        }
        reader.dialogueLibraryDidChange(profileID: id)
        show(DialogueLibraryView(reader: reader, selection: DialogueLibrarySelection(profileID: id)), in: window)
        let record = ui.text("Record selected", "Озвучить выбранные")
        for history in [false, true] {
            if history { try await openLibraryTab(ui, history: true) }
            try await press(ui.text("Without audio", "Без аудио"))
            if history {
                try await expectRecordingModel("Silero")
            } else {
                try await expectRecordingModel(ui.text("Auto", "Авто"))
                try await chooseMenuItem("Silero", current: ui.text("Auto", "Авто"), inViewWith: record)
            }
            try await press(ui.text("Select all", "Выбрать все"))
            try await waitFor("the off-page Russian line blocks the English-only model") {
                named(ui.text("Selected · 51", "Выбрано · 51")) != nil &&
                named(ui.text("No installed Silero voice for RU.", "У модели Silero нет установленного голоса для RU.")) != nil &&
                named(record, actionable: true) == nil
            }
        }
        try await chooseMenuItem("VoxCPM2", current: "Silero", inViewWith: record)
        try await press(record)
        try await waitFor("bilingual model covers the complete selection", timeout: 60) {
            named(ui.text("Recordings created · 51", "Создано дорожек · 51")) != nil
        }
        let lines = try store.catalog(audio: .withAudio)
        let tracks = try store.cachedTracks(for: lines)
        precondition(lines.count == 51 && lines.allSatisfy {
            guard let take = tracks[$0.id]?.first else { return false }
            return take.speaker.backend == .voxcpm2 && take.speaker.language == $0.language
        })
    }

    private static func checkHistoryAudio(_ ui: AppLanguage, reader: Reader, store: DialogueStore,
                                          session: UUID, root: URL, vox: VoiceProcess) async throws {
        let events = try store.history(sessionID: session)
        let phrase = events[0].audioPhrase
        let original = try store.tracks(for: phrase)[0]
        let log = root.appending(path: "requests")
        func checkBadges(_ count: Int) async throws {
            let expected = Dictionary(uniqueKeysWithValues: events.map { event in
                let n = event.phraseID == phrase.id ? count : 1
                return ("history-audio-" + event.id.uuidString, n == 0 ? ui.text("No audio", "Нет аудио") : ui.text("Audio · \(n)", "Аудио · \(n)"))
            })
            try await waitFor("audio status on repeated and unrelated history rows") {
                let matching = elements().compactMap { element -> String? in
                    guard let id = attribute(element, "AXIdentifier") as? String, let label = expected[id],
                          ["AXTitle", "AXDescription", "AXValue"].contains(where: { attribute(element, $0) as? String == label })
                    else { return nil }
                    return id
                }
                return Set(matching) == Set(expected.keys)
            }
        }
        try await checkBadges(1)
        let allCharacters = ui.text("All characters", "Все персонажи")
        let unknown = ui.text("Unknown speaker", "Говорящий неизвестен")
        let historyTitle = ui.text("Session history", "История сеансов")
        let characterIDs = Set(events.filter { $0.characterID != nil }.map(\.id))
        let unknownIDs = Set(events.filter { $0.characterID == nil }.map(\.id))
        let characterID = events[0].characterID!
        let characterName = reader.characters.games[reader.characters.profile]?[characterID]?.label ?? characterID
        func visibleHistoryIDs() -> Set<UUID> {
            Set(elements().compactMap { element in
                guard let id = attribute(element, "AXIdentifier") as? String, id.hasPrefix("history-audio-") else { return nil }
                return UUID(uuidString: String(id.dropFirst("history-audio-".count)))
            })
        }
        try await chooseMenuItem(characterName, current: allCharacters, inViewWith: historyTitle)
        try await waitFor("only the selected character appears") { visibleHistoryIDs() == characterIDs }
        try await press(ui.text("With audio", "С аудио"))
        try await waitFor("character and audio filters combine") { visibleHistoryIDs() == characterIDs }
        try await press(ui.text("Select all", "Выбрать все"))
        try await waitFor("bulk history selection respects the character filter") {
            named(ui.text("Selected · \(characterIDs.count)", "Выбрано · \(characterIDs.count)")) != nil
        }
        try await chooseMenuItem(unknown, current: characterName, inViewWith: historyTitle)
        try await waitFor("unknown filter clears the old selection") {
            visibleHistoryIDs() == unknownIDs && named(ui.text("Selected · 0", "Выбрано · 0")) != nil
        }
        try await chooseMenuItem(allCharacters, current: unknown, inViewWith: historyTitle)
        // All three rows have audio. Their badges alone cannot distinguish
        // the outgoing filtered list from the new list after selection resets.
        try await waitFor("history has reloaded all characters with recordings") {
            visibleHistoryIDs() == characterIDs.union(unknownIDs)
                && named(ui.text("Select all", "Выбрать все"), actionable: true) != nil
        }
        try await press(ui.text("All", "Все"))
        try await waitFor("history shows the unfiltered recording controls") {
            named(ui.text("Record selected", "Озвучить выбранные")) != nil
                && named(ui.text("Select all", "Выбрать все")) == nil
        }
        try await checkBadges(1)
        try await select(rows: [0], count: events.count)
        try await waitFor("one history entry selected before playback") {
            named(ui.text("Selected · 1", "Выбрано · 1")) != nil
        }
        let before = try Data(contentsOf: log)
        try await press(ui.text("Play track", "Воспроизвести дорожку"))
        try await waitFor("play cached history track") { reader.playingTrackKey == nil }
        let after = try Data(contentsOf: log)
        precondition(before == after && reader.cachedPlaybackError == nil)

        try await waitFor("history recording import and export actions") {
            named(ui.text("Replace track with file…", "Заменить дорожку файлом…"), actionable: true) != nil
                && named(ui.text("Export WAV…", "Экспорт в WAV…"), actionable: true) != nil
        }

        let model = root.appending(path: "model")
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        for name in ["config.json", "model.safetensors", "tokenizer.json"] { try Data([1]).write(to: model.appending(path: name)) }
        let alternate: SubtitleSpeaker = ui == .russian ? .voxFemaleRU : .voxFemale
        precondition(reader.availableSpeakers(for: ui).contains(alternate))
        try await press(ui.text("Regenerate…", "Пересоздать…"))
        try await chooseMenuItem(alternate.title, current: original.speaker.title,
                                 inViewWith: ui.text("Track settings", "Настройки дорожки"))
        try await waitFor("delivery help in the track editor") {
            named(ui.text("How to describe delivery", "Как описать подачу"), actionable: true) != nil
        }
        let presets = VoiceDirectionPreset.all
        precondition(presets.count == 10 && Set(presets.map(\.prompt)).count == 10)
        var currentPreset = ui.text("Auto", "Авто")
        try await waitFor("track starts with automatic delivery") {
            directionText() == VoiceDirectionPreset.inferred(from: original.spokenText).prompt
        }
        for preset in presets {
            let title = preset.title.localized(in: ui)
            try await chooseMenuItem(title, current: currentPreset, inViewWith: ui.text("Track settings", "Настройки дорожки"))
            try await waitFor("English delivery instruction for " + title) { directionText() == preset.prompt }
            currentPreset = title
        }
        try await chooseMenuItem(ui.text("Auto", "Авто"), current: currentPreset,
                                 inViewWith: ui.text("Track settings", "Настройки дорожки"))
        let inferred = VoiceDirectionPreset.inferred(from: original.spokenText)
        try await waitFor("automatic delivery for this track") { directionText() == inferred.prompt }
        let audioDirectory = reader.dialogueFiles.audio(for: reader.activeGame.id)
        let originalURL = audioDirectory.appending(path: original.key).appendingPathExtension("pcm")
        let originalPCM = try Data(contentsOf: originalURL)
        let filesBefore = try Set(FileManager.default.contentsOfDirectory(atPath: audioDirectory.path))
        let beforePreview = try String(contentsOf: log, encoding: .utf8)
        vox.unload()
        let holdReady = root.appending(path: "hold-voice-ready")
        let holdPCM = root.appending(path: "hold-voice-pcm")
        try Data().write(to: holdReady)
        try Data().write(to: holdPCM)
        let loading = ui.text("Loading voice model · VoxCPM2…", "Загрузка модели · VoxCPM2…")
        let generating = ui.text("Generating speech · VoxCPM2…", "Генерация озвучки · VoxCPM2…")
        let previewButton = ui.text("Preview", "Прослушать")
        try await press(previewButton)
        try await waitFor("model loading status in the track editor") { named(loading) != nil }
        try await press(ui.text("Stop preview", "Остановить прослушивание"))
        try await waitFor("cancellation clears the startup status") {
            named(previewButton, actionable: true) != nil && reader.voiceStartup == nil
        }
        try await press(previewButton)
        try await waitFor("model loads again after cancelling startup") { named(loading) != nil }
        try FileManager.default.removeItem(at: holdReady)
        try await waitFor("generating status replaces loading when the worker is ready") {
            named(generating) != nil && named(loading) == nil
        }
        try FileManager.default.removeItem(at: holdPCM)
        try await waitFor("track preview speaks the recording text and completes") {
            (try? String(contentsOf: log, encoding: .utf8)) == beforePreview + original.spokenText + "\n"
                && reader.voiceAudition == nil && reader.voiceStartup == nil
        }
        let previewDirection = try String(contentsOf: root.appending(path: "last-direction"), encoding: .utf8)
        let previewTracks = try store.tracks(for: phrase)
        let previewPCM = try Data(contentsOf: originalURL)
        let filesAfter = try Set(FileManager.default.contentsOfDirectory(atPath: audioDirectory.path))
        precondition(previewDirection == inferred.prompt && previewTracks.first?.key == original.key
                     && previewPCM == originalPCM && filesBefore == filesAfter)
        try await press(ui.text("Regenerate track", "Пересоздать дорожку"))
        try await waitFor("history recording uses the selected model") {
            guard let track = try? store.tracks(for: phrase).first, track.speaker == alternate, track.key != original.key,
                  track.tuning?.usesAutomaticDirection == true else { return false }
            return elements().contains { attribute($0, "AXIdentifier") as? String == "delete-track-" + track.key &&
                attribute($0, "AXEnabled") as? Bool == true }
        }
        let heardDirection = try String(contentsOf: root.appending(path: "last-direction"), encoding: .utf8)
        precondition(heardDirection == inferred.prompt)
        try await press(ui.text("Regenerate…", "Пересоздать…"))
        try await chooseMenuItem(VoiceDirectionPreset.sarcastic.title.localized(in: ui), current: ui.text("Auto", "Авто"),
                                 inViewWith: ui.text("Track settings", "Настройки дорожки"))
        try await press(ui.text("Regenerate track", "Пересоздать дорожку"))
        try await waitFor("manual track delivery overrides Auto") {
            (try? store.tracks(for: phrase).first?.tuning?.direction) == VoiceDirectionPreset.sarcastic.prompt
        }
        let manualDirection = try String(contentsOf: root.appending(path: "last-direction"), encoding: .utf8)
        precondition(manualDirection == VoiceDirectionPreset.sarcastic.prompt)
        try await press(ui.text("Delete track…", "Удалить дорожку…"))
        try await confirmDeletion(ui.text("Delete track", "Удалить дорожку")) { (try? store.tracks(for: phrase).isEmpty) == true }
        try await checkBadges(0)
        try await select(rows: [1], count: events.count)
        try await press(ui.text("Generate audio…", "Создать озвучку…"))
        let beforeGeneration = try String(contentsOf: log, encoding: .utf8)
        try await press(ui.text("Generate track", "Создать дорожку"))
        try await checkBadges(1)
        let afterGeneration = try String(contentsOf: log, encoding: .utf8)
        precondition(afterGeneration == beforeGeneration + phrase.text + "\n")
        let history = try store.history(sessionID: session)
        let catalogue = try store.catalog()
        precondition(history.map(\.id) == events.map(\.id) && catalogue.isEmpty)

        let withAudio = ui.text("With audio", "С аудио")
        let withoutAudio = ui.text("Without audio", "Без аудио")
        let recordSelected = ui.text("Record selected", "Озвучить выбранные")
        let empty = ui.text("No appearances found", "Появления не найдены")
        try await press(withAudio)
        try await select(rows: [0, 1, 2], count: 3)
        try await waitFor("already recorded rows cannot be generated again") { named(recordSelected, actionable: true) == nil }
        try await press(withoutAudio)
        try await waitFor("all appearances have cached audio") { named(empty) != nil }
        for event in [events[0], events[2]] {
            let existing = try store.tracks(for: event.audioPhrase)[0]
            try await reader.deleteCachedAudio(existing, profileID: reader.activeGame.id)
        }
        try await select(rows: [0, 1, 2], count: 3)
        let beforeBatch = try String(contentsOf: log, encoding: .utf8)
        try await press(recordSelected)
        try await waitFor("successful batch empties the missing-audio filter") {
            named(empty) != nil && named(ui.text("Recordings created · 2", "Создано дорожек · 2")) != nil
        }
        let afterBatch = try String(contentsOf: log, encoding: .utf8)
        precondition(afterBatch == beforeBatch + events[0].finalText + "\n" + events[2].finalText + "\n")
        try await press(withAudio)
        try await checkBadges(1)
        try await press(ui.text("All", "Все"))
        try await checkBadges(1)
        let afterBatchHistory = try store.history(sessionID: session)
        precondition(afterBatchHistory.map(\.id) == events.map(\.id))
    }

    private static func checkSelectAllPages(_ ui: AppLanguage, reader: Reader, store: DialogueStore,
                                            session: UUID, root: URL) async throws {
        let lines = [ui.text("First page.", "Первая страница."), ui.text("Second page.", "Вторая страница.")]
        reader.setSpeaker(ui == .russian ? .voxFemaleRU : .voxFemale)
        var ids = Set<UUID>()
        for index in 0..<54 {
            let id = UUID(), text = lines[index < 50 ? 0 : 1]
            ids.insert(id)
            try store.record(sessionID: session, occurrenceID: id, date: .now, rawText: text, finalText: text,
                             language: ui, characterID: nil)
        }
        reader.dialogueLibraryDidChange(profileID: reader.activeGame.id)
        let selectAll = ui.text("Select all", "Выбрать все")
        try await press(ui.text("Without audio", "Без аудио"))
        try await setSearch(lines[1])
        try await waitFor("four search matches") {
            elements().contains { (attribute($0, "AXRows") as? [AXUIElement])?.count == 4 }
        }
        try await press(selectAll)
        try await waitFor("select all matches of the current search") { named(ui.text("Selected · 4", "Выбрано · 4")) != nil }
        try await setSearch("")
        try await waitFor("changing the search clears the previous selection") {
            named(ui.text("Selected · 0", "Выбрано · 0")) != nil && named(ui.text("Next page", "Следующая страница"), actionable: true) != nil
        }
        try await press(selectAll)
        let count = ui.text("Selected · 54", "Выбрано · 54")
        try await waitFor("select missing lines across both pages") { named(count) != nil }
        try await press(ui.text("Next page", "Следующая страница"))
        try await waitFor("all four rows are selected on the second page") {
            named(count) != nil && elements().contains {
                (attribute($0, "AXRows") as? [AXUIElement])?.count == 4 &&
                    (attribute($0, "AXSelectedRows") as? [AXUIElement])?.count == 4
            }
        }
        try await select(rows: [0, 1, 2], count: 4)
        try await waitFor("deselecting on this page retains the first page") { named(ui.text("Selected · 53", "Выбрано · 53")) != nil }
        try await press(ui.text("Clear selection", "Снять выбор"))
        try await waitFor("clear the entire selection") { named(ui.text("Selected · 0", "Выбрано · 0")) != nil }
        try await press(selectAll)
        try await waitFor("select all from the last page") { named(count) != nil }
        let log = root.appending(path: "requests")
        let before = try String(contentsOf: log, encoding: .utf8)
        let record = ui.text("Record selected", "Озвучить выбранные")
        try await chooseMenuItem("Silero", current: ui.text("Auto", "Авто"), inViewWith: record)
        try await press(record)
        try await waitFor("batch covers both pages") {
            named(ui.text("No appearances found", "Появления не найдены")) != nil &&
                named(ui.text("Recordings created · 2", "Создано дорожек · 2")) != nil
        }
        let after = try String(contentsOf: log, encoding: .utf8)
        precondition(after == before + lines.joined(separator: "\n") + "\n")
        let missing = try store.historySelection(sessionID: session, search: "", audio: .withoutAudio)
        precondition(missing.isEmpty)
        try await press(ui.text("With audio", "С аудио"))
        let search = ui.text("page", "страниц")
        try await setSearch(search)
        try await checkBulkTrackActions(ui, reader: reader, store: store, session: session, search: search, log: log)
        try await setSearch("")
        try await reader.removeHistory(.entries(session: session, ids: ids), profileID: reader.activeGame.id)
        try await press(ui.text("All", "Все"))
    }

    private static func checkBulkTrackActions(_ ui: AppLanguage, reader: Reader, store: DialogueStore,
                                             session: UUID, search: String, log: URL) async throws {
        let id = reader.activeGame.id
        let entries = try store.historySelection(sessionID: session, search: search, audio: .withAudio)
        let targets = try await reader.trackTargets(.history(entries), profileID: id)
        precondition(entries.count == 54 && targets.count == 2 && targets.allSatisfy { $0.track.speaker.backend == .silero })
        let first = targets[0]
        let variant = DialogueCachedTrack(key: first.track.key, routeKey: String(repeating: "c", count: 64),
                                          catalogueText: first.track.catalogueText, spokenText: first.track.spokenText,
                                          speaker: first.track.speaker, previousDialogue: "Another context",
                                          compactPauses: false, tuning: first.track.tuning, originalSpeakerID: first.track.originalSpeakerID)
        try store.saveTrack(variant)
        reader.dialogueLibraryDidChange(profileID: id)
        let checkedThree = ui.text("Selected tracks · 3", "Выбрано дорожек · 3")
        let checkedTwo = ui.text("Selected tracks · 2", "Выбрано дорожек · 2")
        let oldFile = reader.dialogueFiles.audio(for: id).appendingPathComponent(variant.key + ".pcm")
        func leaveVariantUnchecked() async throws {
            try await waitFor("review the three distinct tracks") { named(checkedThree) != nil }
            try await waitFor("uncheck the context variant") {
                guard let box = elements().first(where: { attribute($0, "AXIdentifier") as? String ==
                    "batch-track-\(first.phrase.id)-\(variant.routeKey)" && attribute($0, "AXRole") as? String == "AXCheckBox" })
                else { return false }
                return AXUIElementPerformAction(box, "AXPress" as CFString) == .success
            }
            try await waitFor("two checked tracks") { named(checkedTwo) != nil }
        }
        let all = ui.text("Select all", "Выбрать все")
        try await press(ui.text("Next page", "Следующая страница"))
        try await press(all)
        try await waitFor("select recordings on both pages") { named(ui.text("Selected · 54", "Выбрано · 54")) != nil }
        try await press(ui.text("Regenerate tracks…", "Пересоздать дорожки…"))
        try await leaveVariantUnchecked()
        try await chooseMenuItem("VoxCPM2", current: ui.text("Choose a model", "Выберите модель"),
                                 inViewWith: ui.text("Regenerate tracks", "Пересоздать дорожки"))
        let before = try String(contentsOf: log, encoding: .utf8)
        try await press(ui.text("Regenerate tracks · 2", "Пересоздать дорожки · 2"))
        try await waitFor("two regenerated tracks") { named(ui.text("Tracks regenerated · 2", "Пересоздано дорожек · 2")) != nil }
        let after = try String(contentsOf: log, encoding: .utf8)
        precondition(after == before + targets.map(\.track.spokenText).joined(separator: "\n") + "\n")
        let updated = try await reader.trackTargets(.history(entries), profileID: id)
        precondition(updated.count == 3 && updated.contains { $0.track == variant })
        for target in targets {
            let replacement = updated.first { $0.id == target.id }!.track
            precondition(replacement.speaker.backend == .voxcpm2 && replacement.speaker.language == target.phrase.language &&
                         replacement.key != target.track.key && replacement.tuning == target.track.tuning)
        }
        precondition(FileManager.default.fileExists(atPath: oldFile.path))
        try await press(all)
        let delete = ui.text("Delete tracks…", "Удалить дорожки…")
        try await press(delete)
        try await waitFor("deletion review") { named(checkedThree) != nil }
        try await press(ui.text("Cancel", "Отмена"))
        let afterCancel = try await reader.trackTargets(.history(entries), profileID: id)
        precondition(afterCancel.map(\.track) == updated.map(\.track))
        try await press(delete)
        try await leaveVariantUnchecked()
        try await press(ui.text("Delete tracks · 2", "Удалить дорожки · 2"))
        try await waitFor("two deleted tracks") { named(ui.text("Tracks deleted · 2", "Удалено дорожек · 2")) != nil }
        let remaining = try await reader.trackTargets(.history(entries), profileID: id)
        let history = try store.history(sessionID: session, search: search)
        precondition(remaining.map(\.track) == [variant] && history.count == 54 && FileManager.default.fileExists(atPath: oldFile.path))
    }

    private static func checkCachedTracks(_ ui: AppLanguage, reader: Reader, store: DialogueStore,
                                          phrase: DialoguePhrase, root: URL) async throws {
        let profileID = reader.activeGame.id
        try await press(ui.text("With audio", "С аудио"))
        try await select(rows: [0], count: 2)
        try await waitFor("saved track badge") { named(ui.text("Cached tracks · 1", "Аудиодорожки · 1")) != nil }
        let original = try store.tracks(for: phrase)[0]
        let log = root.appending(path: "requests")
        let before = try Data(contentsOf: log)
        try await press(ui.text("Play track", "Воспроизвести дорожку"))
        try await waitFor("cached playback finished") { reader.playingTrackKey == nil }
        let afterPlayback = try Data(contentsOf: log)
        precondition(before == afterPlayback && reader.cachedPlaybackError == nil)
        let upload = ui.text("Replace track with file…", "Заменить дорожку файлом…")
        let export = ui.text("Export WAV…", "Экспорт в WAV…")
        try await press(export)
        var save: NSSavePanel?
        try await waitFor("WAV export panel") {
            save = NSApp.windows.compactMap { $0 as? NSSavePanel }.first { $0.isVisible && !($0 is NSOpenPanel) }
            return save != nil
        }
        precondition(save?.allowedContentTypes == [.wav] && save?.nameFieldStringValue.hasSuffix(".wav") == true)
        save?.cancel(nil)
        try await press(upload)
        var open: NSOpenPanel?
        try await waitFor("manual recording file chooser") {
            open = NSApp.windows.compactMap { $0 as? NSOpenPanel }.first { $0.isVisible }
            return open != nil
        }
        precondition(open?.allowedContentTypes.contains(.mp3) == true && open?.allowedContentTypes.contains(.mpeg4Audio) == true)
        open?.cancel(nil)
        let recording = root.appendingPathComponent("Recording.wav")
        try await reader.exportAudio(original, profileID: profileID, to: recording)
        try await reader.importAudio(from: recording, for: phrase, replacing: nil, profileID: profileID)
        try await waitFor("imported recording is available beside the generated track") {
            named(ui.text("Imported · Recording.wav", "Из файла · Recording.wav")) != nil
                && named(upload, actionable: true) != nil
        }
        let imported = try store.tracks(for: phrase).first { $0.isImported }!
        try await reader.deleteCachedAudio(imported, for: phrase, profileID: profileID)
        try await waitFor("remove only the imported copy") {
            named(ui.text("Imported · Recording.wav", "Из файла · Recording.wav")) == nil
                && named(upload, actionable: true) != nil
        }
        try await press(ui.text("Regenerate…", "Пересоздать…"))
        try await waitFor("per-track voice model and settings") {
            named(ui.text("Model and voice", "Модель и голос")) != nil && named(ui.text("Pitch", "Высота")) != nil
        }
        try await waitFor("edit track pitch") {
            guard let slider = named(ui.text("Pitch", "Высота")) else { return false }
            return AXUIElementPerformAction(slider, "AXIncrement" as CFString) == .success
        }
        try await press(ui.text("Regenerate track", "Пересоздать дорожку"))
        try await waitFor("regenerated recording saved") {
            guard let track = try? store.tracks(for: phrase).first else { return false }
            return track.key != original.key && track.tuning?.pitch == 1
        }
        let track = try store.tracks(for: phrase)[0]
        let directory = reader.dialogueFiles.audio(for: profileID)
        precondition(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(original.key + ".pcm").path))
        precondition(reader.activeGame.tuning(for: track.speaker).pitch == 0)
        try await waitFor("updated track controls") {
            elements().contains { attribute($0, "AXIdentifier") as? String == "delete-track-" + track.key
                && attribute($0, "AXEnabled") as? Bool == true }
        }
        try await press(ui.text("Delete track…", "Удалить дорожку…"))
        try await confirmDeletion(ui.text("Delete track", "Удалить дорожку")) { (try? store.tracks(for: phrase).isEmpty) == true }
        let catalogue = try store.catalog()
        let history = try store.history()
        precondition(catalogue.count == 2 && history.count == 3)
        precondition(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(track.key + ".pcm").path))
        try await press(ui.text("All", "Все"))
        try await select(rows: [0], count: 2)
        try await press(ui.text("Generate audio…", "Создать озвучку…"))
        try await waitFor("uncached catalogue text in the track editor") {
            named(phrase.text) != nil && named(ui.text("Generate track", "Создать дорожку"), actionable: true) != nil
        }
        let beforeCreation = try String(contentsOf: log, encoding: .utf8)
        try await press(ui.text("Generate track", "Создать дорожку"))
        try await waitFor("first recording from the full catalogue line") {
            guard let first = try? store.tracks(for: phrase).first else { return false }
            return first.spokenText == phrase.text && first.speaker.language == phrase.language && first.key != track.key
        }
        let afterCreation = try String(contentsOf: log, encoding: .utf8)
        precondition(afterCreation == beforeCreation + phrase.text + "\n")
        let unchangedHistory = try store.history()
        precondition(unchangedHistory.count == history.count)
    }

    private static func checkCharacterTuning(_ ui: AppLanguage, reader: Reader, voice: SubtitleVoice,
                                             defaults: UserDefaults) async throws {
        let previous = reader.activeGame.id
        reader.createGame("Voice fixture")
        let id = reader.activeGame.id
        defer { reader.stop(prepareForNextStart: false); reader.selectGame(previous) }
        reader.setReadingMode(.game)
        let first = ui.text("Pilot", "Пилот"), second = ui.text("Guard", "Страж")
        let a = try reader.ensureDialogueCharacter(named: first, language: ui, profileID: id)
        let b = try reader.ensureDialogueCharacter(named: second, language: ui, profileID: id)
        let speaker: SubtitleSpeaker = ui == .russian ? .aidar : .jamie
        reader.setCharacterDefault(speaker, language: ui, gender: .male)
        for key in [a, b] { reader.setCharacterGender(.male, id: key) }
        let shared = VoiceTuning(pitch: -2)
        reader.setVoiceTuning(shared, for: speaker, profileID: id)
        let button = ui.text("Voice settings", "Настроить голос") + " · " + first
        try await press(button)
        try await waitFor("adjust only this character") {
            guard let slider = named(ui.text("Pitch", "Высота")) else { return false }
            return AXUIElementPerformAction(slider, "AXIncrement" as CFString) == .success
        }
        try await press(ui.text("Save", "Сохранить"))
        try await waitFor("personal tuning persisted") {
            GameWorkspace.load(from: defaults).characters.games[reader.activeGame.rosterKey]?[a]?.tuning(for: speaker)?.pitch == -1
        }
        precondition(reader.activeGame.tuning(for: speaker) == shared)
        precondition(reader.characters.games[reader.activeGame.rosterKey]?[b]?.tuning(for: speaker) == nil)
        let store = try reader.dialogueStore(for: id)
        let session = UUID()
        let text = ui.text("The door is open.", "Дверь открыта.")
        try store.record(sessionID: session, occurrenceID: UUID(), date: .now, rawText: text, finalText: text,
                         language: ui, characterID: a)
        let missing = try store.historySelection(sessionID: session, search: "", audio: .withoutAudio)
        precondition(missing.count == 1)
        _ = try await reader.prepareMissingAudio(.history(missing), profileID: id) { _, _ in }
        let take = try store.tracks(for: missing[0].audioPhrase).first
        precondition(take?.characterID == a && take?.tuning?.pitch == -1)
        for (name, pitch) in [(first, -1.0), (second, -2.0)] {
            let line = CharacterDialogue.parse(name + ": " + text)!
            reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: ProcessInfo.processInfo.systemUptime)
            precondition(voice.activeTuning.pitch == pitch)
            try await waitFor("speaker finished") { !voice.isSpeaking }
        }
        try await press(button)
        try await press(ui.text("Use profile settings", "Как в профиле"))
        try await press(ui.text("Save", "Сохранить"))
        try await waitFor("inherit future shared changes") {
            reader.characters.games[reader.activeGame.rosterKey]?[a]?.voiceTunings == nil
        }
    }

    private static func checkVoiceEditor(_ ui: AppLanguage, reader: Reader, voice: SubtitleVoice, root: URL) async throws {
        let button = ui.text("Voice settings", "Настроить голос")
        let pitchLabel = ui.text("Pitch", "Высота")
        try await press(button)
        try await waitFor("voice adjustment controls") {
            named(pitchLabel) != nil && named(ui.text("Speed", "Темп")) != nil
                && named(ui.text("Volume", "Громкость")) != nil && named(ui.text("Examples", "Примеры")) != nil
        }
        try await waitFor("pitch increment") {
            guard let slider = named(pitchLabel) else { return false }
            return AXUIElementPerformAction(slider, "AXIncrement" as CFString) == .success
        }
        let text = ui.text("A private test phrase.", "Моя пробная реплика.")
        let play = ui.text("Play sample", "Озвучить")
        func typeSample(_ value: String) async throws {
            try await waitFor("edit preview text") {
                guard let field = elements().first(where: { attribute($0, "AXIdentifier") as? String == "voice-preview-text" }) else { return false }
                _ = AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
                return AXUIElementSetAttributeValue(field, "AXValue" as CFString, value as CFString) == .success
            }
        }
        try await typeSample("")
        try await waitFor("empty sample disables playback") { named(play, actionable: true) == nil }
        try await typeSample(text)
        let save = ui.text("Save", "Сохранить")
        let ready = ui.text("Ready", "Готово")
        let holdReady = root.appending(path: "hold-voice-ready")
        let holdPCM = root.appending(path: "hold-voice-pcm")
        try Data().write(to: holdReady)
        try Data().write(to: holdPCM)
        try await waitFor("gap below Examples") {
            guard let examples = frame(named(ui.text("Examples", "Примеры"))),
                  let field = frame(elements().first { attribute($0, "AXIdentifier") as? String == "voice-preview-text" })
            else { return false }
            return field.minY - examples.maxY >= 8
        }
        let saveBefore = frame(named(save))
        func sheetSize() -> CGSize? { frame(elements().first { attribute($0, "AXRole") as? String == "AXSheet" })?.size }
        let sheetBefore = sheetSize()
        let phase = { (value: VoiceProcess.StartupPhase) in
            VoiceStartup(backend: .silero, phase: value).message.localized(in: ui)
        }
        func stable(_ message: String) -> Bool {
            guard named(message) != nil else { return false }
            let matches = saveBefore != nil && frame(named(save)) == saveBefore && sheetBefore != nil && sheetSize() == sheetBefore
            if !matches { print("Voice editor geometry: \(String(describing: saveBefore)) / \(String(describing: sheetBefore)) -> \(String(describing: frame(named(save)))) / \(String(describing: sheetSize()))") }
            return matches
        }
        try await press(play)
        try await waitFor("loading preserves the voice editor layout") { stable(phase(.loading)) }
        try FileManager.default.removeItem(at: holdReady)
        try await waitFor("generation preserves the voice editor layout") { stable(phase(.generating)) }
        try FileManager.default.removeItem(at: holdPCM)
        precondition(voice.activeTuning.pitch == 1 && reader.activeGame.voiceTunings == nil)
        let requests = root.appending(path: "requests")
        try await waitFor("custom sample reached the voice worker") {
            (try? String(contentsOf: requests, encoding: .utf8))?.contains(text) == true
        }
        try await waitFor("sample playback returns to Ready without moving the footer") { reader.voiceAudition == nil && stable(ready) }
        try await press(ui.text("Save", "Сохранить"))
        try await waitFor {
            reader.activeGame.voiceTunings?.values.first?.pitch == 1 && named(pitchLabel) == nil
        }
        let persisted = reader.activeGame.voiceTunings
        try await press(button)
        try await press(ui.text("Reset", "Сбросить"))
        try await press(ui.text("Cancel", "Отмена"))
        try await waitFor { named(pitchLabel) == nil }
        precondition(reader.activeGame.voiceTunings == persisted)
        try FileManager.default.removeItem(at: requests)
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
root = Path(sys.argv[1])
while (root / "hold-voice-ready").exists(): time.sleep(0.01)
print('{"ready":true}', flush=True)
for raw in sys.stdin:
    request = json.loads(raw)
    (Path(sys.argv[1]) / "last-direction").write_text(request.get("voiceDirection") or "")
    with (Path(sys.argv[1]) / "requests").open("a") as log:
        print(request["text"], file=log)
    while (root / "hold-voice-pcm").exists(): time.sleep(0.01)
    if not (root / "fast-worker").exists(): time.sleep(0.5)
    pcm = base64.b64encode(bytes(1024)).decode()
    print(json.dumps({"id": request["id"], "pcm": pcm, "finished": False}), flush=True)
    print(json.dumps({"id": request["id"], "finished": True}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)
        return VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script)
    }

    private static func checkProfileDeletion(_ ui: AppLanguage, reader: Reader, defaults: UserDefaults, window: NSWindow) async throws {
        let original = reader.activeGame
        let originalRoster = reader.characters.roster(for: original.rosterKey).characters.map(\.id)
        let originalStore = try reader.dialogueStore(for: original.id)
        let remove = ui.text("Delete profile…", "Удалить профиль…")
        show(GameProfileSettingsView(reader: reader), in: window)
        try await waitFor("last profile cannot be removed") {
            named(remove).map { attribute($0, "AXEnabled") as? Bool == false } == true
        }
        reader.createGame("Disposable")
        let target = reader.activeGame
        let store = try reader.dialogueStore(for: target.id)
        let owner = try reader.ensureDialogueCharacter(named: "Test", language: .english, profileID: target.id)
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: "Test", finalText: "Test",
                         language: .english, characterID: owner)
        let folder = reader.dialogueFiles.directory(for: target.id)
        show(CharacterSettingsView(reader: reader), in: window)
        try await press(ui.text("Settings", "Настройки"))
        try await press(remove)
        let prompt = ui.text("Delete profile “Disposable”?", "Удалить профиль «Disposable»?")
        try await waitFor("confirmation names the saved profile") { named(prompt) != nil }
        try await press(ui.text("Cancel", "Отмена"))
        precondition(reader.activeGame.id == target.id && FileManager.default.fileExists(atPath: store.file.path))
        guard let settingsSheet = window.attachedSheet else {
            throw NSError(domain: "DialogueLibraryUI", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "The profile settings sheet closed after cancelling deletion."])
        }
        try await press(remove)
        try await confirmDeletion(ui.text("Delete profile", "Удалить профиль")) { reader.activeGame.id == original.id }
        // The profile changes before AppKit finishes closing both the alert and settings.
        // The next fixture replaces this window's hosting view and changes its constraints.
        try await waitFor("profile settings sheet finished closing") {
            window.attachedSheet == nil && settingsSheet.sheetParent == nil && !settingsSheet.isVisible
        }
        let saved = GameWorkspace.load(from: defaults)
        precondition(saved.activeID == original.id && saved.profiles.allSatisfy { $0.id != target.id })
        precondition(saved.characters.games[target.rosterKey] == nil && !FileManager.default.fileExists(atPath: folder.path))
        precondition(FileManager.default.fileExists(atPath: originalStore.file.path))
        precondition(saved.characters.roster(for: original.rosterKey).characters.map(\.id) == originalRoster)
        precondition((try? reader.dialogueStore(for: target.id)) == nil && !FileManager.default.fileExists(atPath: folder.path))
        print("PASS " + ui.rawValue + " profile deletion, cancel, remaining profile and persistence")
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
        let all = (attribute(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement] ?? [])
            .flatMap { children($0, 0) }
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

    private static func press(_ name: String, line: Int = #line) async throws {
        var alertPanel: NSWindow?
        try await waitFor("\(name) (line \(line))") {
            guard let element = named(name, actionable: true) else { return false }
            alertPanel = NSApp.windows.first { $0.isVisible && $0.sheetParent != nil && $0 is NSPanel }
            let result = AXUIElementPerformAction(element, "AXPress" as CFString)
            return result == .success || (alertPanel != nil && result == .attributeUnsupported)
        }
        if let alertPanel { try await waitFor("alert dismissal") { alertPanel.sheetParent == nil && !alertPanel.isVisible } }
    }

    private static func confirmDeletion(_ name: String, line: Int = #line, verifiedBy didDelete: () -> Bool) async throws {
        try await waitFor("confirmation before deletion (line \(line))") { named(name, actionable: true) != nil }
        precondition(!didDelete(), "Deletion ran before confirmation")
        try await press(name, line: line)
        try await waitFor("confirmed deletion (line \(line))", didDelete)
    }

    private static func setSearch(_ value: String) async throws {
        try await waitFor("set library search") {
            let fields = elements().filter { attribute($0, "AXRole") as? String == "AXTextField" }
            guard fields.count == 1, let field = fields.first else { return false }
            _ = AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue)
            guard let editor = NSApp.windows.filter(\.isVisible).compactMap({ $0.firstResponder as? NSTextView })
                .first(where: \.isFieldEditor) else { return false }
            editor.selectAll(nil)
            if value.isEmpty { editor.deleteBackward(nil) }
            else { editor.insertText(value, replacementRange: editor.selectedRange()) }
            return true
        }
    }

    private static func openLibraryTab(_ ui: AppLanguage, history: Bool) async throws {
        let tab = history ? ui.text("Session history", "История сеансов") : ui.text("Catalogue", "Каталог")
        let control = history ? ui.text("Delete session…", "Удалить сеанс…")
                              : ui.text("Prepare character’s lines", "Подготовить реплики персонажа")
        try await press(tab)
        // Both tabs expose the same audio filters while SwiftUI transitions between them.
        try await waitFor(tab) { named(control) != nil }
    }

    private static func expectRecordingModel(_ title: String) async throws {
        try await waitFor("profile recording model " + title) {
            elements().contains { attribute($0, "AXIdentifier") as? String == "missing-recording-model" &&
                attribute($0, "AXValue") as? String == title }
        }
    }

    private static func chooseMenuItem(_ title: String, current: String, inViewWith anchor: String, line: Int = #line) async throws {
        let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu else { return }
            let index = menu.indexOfItem(withTitle: title)
            DispatchQueue.main.async {
                menu.cancelTracking()
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        var retryAt = Date.distantPast
        try await waitFor("choose \(current) → \(title) at line \(line)") {
            guard named(anchor) != nil else { return false }
            let pickers = elements().filter { attribute($0, "AXRole") as? String == "AXPopUpButton" }
            if pickers.contains(where: { attribute($0, "AXValue") as? String == title }) { return true }
            if Date.now >= retryAt, let picker = pickers.first(where: { attribute($0, "AXValue") as? String == current }) {
                // SwiftUI can replace the native pop-up between an AX press and menu tracking after selection changes.
                retryAt = Date.now.addingTimeInterval(0.4)
                _ = AXUIElementPerformAction(picker, "AXPress" as CFString)
            }
            return false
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

    private static func waitFor(_ operation: String = #function, timeout: TimeInterval = 6, _ test: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if test() { return }
            try await Task.sleep(for: .milliseconds(50))
        } while Date.now < deadline
        let visible = elements().compactMap { element -> String? in
            ["AXDescription", "AXTitle", "AXValue", "AXIdentifier"].compactMap { attribute(element, $0) as? String }.joined(separator: " / ")
        }.filter { !$0.isEmpty }
        throw NSError(domain: "DialogueLibraryUI", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "\(operation). Visible controls: \(visible.joined(separator: " | "))"])
    }
}
