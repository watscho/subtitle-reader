import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GameTransferMenu: View {
    @ObservedObject var reader: Reader
    @State private var document: ProfileOpenRequest?
    @State private var error: String?
    @State private var exporting = false
    @State private var choosingContents = false
    @State private var pendingExport: ProfileExportOptions?
    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        Menu {
            Button(ui.text("Export profile…", "Экспорт профиля…")) { choosingContents = true }
            Button(ui.text("Export character pack…", "Экспорт набора персонажей…")) { export(options: nil) }
            Divider()
            Button(ui.text("Import from file…", "Импорт из файла…")) { open() }
        } label: {
            if exporting { ProgressView().controlSize(.small) }
            else { Label(ui.text("Transfer", "Перенос"), systemImage: "square.and.arrow.up") }
        }
        .disabled(exporting)
        .fixedSize()
        .sheet(isPresented: $choosingContents, onDismiss: {
            guard let options = pendingExport else { return }
            pendingExport = nil
            export(options: options)
        }) {
            ProfileExportView(ui: ui, name: reader.activeGame.name) { options in
                pendingExport = options
                choosingContents = false
            }
        }
        .sheet(item: $document) { document in
            ProfileOpenView(reader: reader, request: document)
        }
        .alert(ui.text("File error", "Ошибка файла"), isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func export(options: ProfileExportOptions?) {
        let full = options != nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = full ? [.subtitleReaderArchive] : [.json]
        panel.nameFieldStringValue = reader.activeGame.name + (full ? "." + ProfileArchive.fileExtension : ".characters.json")
        if full {
            panel.message = ui.text("The selected data will be saved in one file. Voice models are excluded.",
                                    "Выбранные данные сохранятся в одном файле. Модели голосов в него не входят.")
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exporting = true
        let id = reader.activeGame.id
        Task {
            defer { exporting = false }
            do {
                if let options { try await reader.exportGamePackage(profileID: id, options: options, to: url) }
                else if let game = reader.gameProfiles.first(where: { $0.id == id }) {
                    try GameTransfer.export(game, library: reader.characters, full: false).encode().write(to: url, options: .atomic)
                }
            } catch { self.error = (error as? BilingualText)?.localized(in: ui) ?? error.localizedDescription }
        }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .subtitleReaderProfile, .subtitleReaderArchive]
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        document = ProfileOpenRequest(url: url)
    }
}

struct ProfileExportView: View {
    let ui: AppLanguage
    let name: String
    let save: (ProfileExportOptions) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var options = ProfileExportOptions()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ui.text("Export profile · ", "Экспорт профиля · ") + name).font(.title2.bold())
            Text(ui.text("The profile name and reading settings are always included. Choose what else to share.",
                         "Название профиля и настройки чтения сохраняются всегда. Выбери, что ещё передать."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(ui.text("Characters, aliases and voices", "Персонажи, псевдонимы и голоса"), isOn: $options.characters)
                .accessibilityIdentifier("export-characters")
            Toggle(ui.text("Recorded lines and audio files", "Озвученные реплики и аудиофайлы"), isOn: $options.recordings)
                .accessibilityIdentifier("export-audio")
            Toggle(ui.text("Entire dialogue catalogue (text)", "Весь каталог реплик (текст)"), isOn: $options.catalogue)
                .accessibilityIdentifier("export-catalogue")
            Divider()
            Toggle(ui.text("Recognition history, including raw OCR text", "История распознавания с исходным текстом OCR"), isOn: $options.history)
                .accessibilityIdentifier("export-history")
            Toggle(ui.text("Screen, window and capture regions", "Экран, окно и области захвата"), isOn: $options.screen)
                .accessibilityIdentifier("export-screen")
            HStack {
                Button(ui.text("Select all", "Выбрать всё")) { options = .full }
                    .buttonStyle(.link).disabled(options == .full)
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui.text("Save…", "Сохранить…")) { save(options) }
                    .keyboardShortcut(.defaultAction).disabled(options.isEmpty)
                    .accessibilityIdentifier("export-save")
            }.padding(.top, 8)
        }.padding(24).frame(width: 480)
    }
}

struct ProfileOpenRequest: Identifiable {
    let id = UUID()
    let url: URL
}

final class ImportDocument: Sendable {
    let file: GameTransfer
    let destination: UUID
    let packageURL: URL?
    let counts: (lines: Int64, recordings: Int, history: Int64)?
    private let temporary: URL?

    init(url: URL, destination: UUID) throws {
        self.destination = destination
        let ext = url.pathExtension.lowercased()
        let directory: URL
        if ext == ProfileArchive.fileExtension {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try ProfileArchive.unpack(url, to: directory)
            temporary = directory
        } else if ext == GameProfilePackage.fileExtension {
            directory = url
            temporary = nil
        } else {
            file = try GameTransfer.read(from: url)
            packageURL = nil
            temporary = nil
            counts = nil
            return
        }
        do {
            file = try GameProfilePackage.manifest(at: directory)
            packageURL = directory
            let database = directory.appendingPathComponent(DialogueStore.filename)
            let rows = try DialogueStore.validate(database: database)
            let db = try DialogueDatabase(database.path, readOnly: true)
            counts = try db.query("SELECT (SELECT count(*) FROM phrases), (SELECT count(*) FROM events)") {
                ($0.integer(0), rows.count, $0.integer(1))
            }.first
        } catch {
            if let temporary { try? FileManager.default.removeItem(at: temporary) }
            throw error
        }
    }

    deinit {
        if let temporary { try? FileManager.default.removeItem(at: temporary) }
    }
}

struct ProfileOpenView: View {
    @ObservedObject var reader: Reader
    let request: ProfileOpenRequest
    @Environment(\.dismiss) private var dismiss
    @State private var document: ImportDocument?
    @State private var failure: String?

    var body: some View {
        let ui = reader.interfaceLanguage
        Group {
            if let document {
                ImportPreview(reader: reader, document: document)
            } else {
                VStack(spacing: 16) {
                    if let failure { Text(failure).textSelection(.enabled) }
                    else { ProgressView(ui.text("Checking profile…", "Проверяю профиль…")) }
                    Button(failure == nil ? ui.text("Cancel", "Отмена") : "OK") { dismiss() }
                }.padding(24).frame(width: 420)
            }
        }.task(id: request.id) {
            let id = reader.activeGame.id
            let url = request.url
            let job = Task.detached(priority: .userInitiated) { try ImportDocument(url: url, destination: id) }
            do {
                document = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
            } catch { failure = dialogueError(error, ui: ui) }
        }
    }
}

private struct ImportPreview: View {
    @ObservedObject var reader: Reader
    let document: ImportDocument
    @Environment(\.dismiss) private var dismiss
    @State private var owners: [String: String] = [:]
    @State private var replaceRule = false
    @State private var importing = false
    @State private var target: UUID?
    @State private var options = ProfileExportOptions.full
    @State private var reading = true
    @State private var result: String?
    @State private var reviewedTarget: UUID?
    @State private var matches: [RecordingConflict] = []
    @State private var replacements = Set<RecordingConflict.ID>()
    @State private var comparing = false
    @State private var comparisonFailure: String?

    private var comparisonTarget: UUID? {
        selection.recordings && (document.counts?.recordings ?? 0) > 0 ? target : nil
    }

    private func loadMatches() async {
        let id = comparisonTarget
        matches = []
        replacements = []
        reviewedTarget = nil
        comparisonFailure = nil
        guard let id, let package = document.packageURL else { return }
        let local = reader.dialogueFiles.directory(for: id)
        let job = Task.detached(priority: .userInitiated) {
            try DialogueStore.recordingConflicts(local: local, package: package)
        }
        do {
            let found = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
            guard !Task.isCancelled, comparisonTarget == id else { return }
            matches = found
            reviewedTarget = id
        } catch {
            guard !Task.isCancelled, comparisonTarget == id else { return }
            comparisonFailure = dialogueError(error, ui: ui)
        }
    }
    @State private var errorText: String?

    init(reader: Reader, document: ImportDocument) {
        self.reader = reader
        self.document = document
        if case .characterPack = document.file {
            _target = State(initialValue: document.destination)
            _reading = State(initialValue: false)
        }
    }

    private var destination: GameProfile? { reader.gameProfiles.first { $0.id == target } }
    private var selection: ProfileExportOptions {
        var value = options
        if document.packageURL == nil {
            value.recordings = false
            value.catalogue = false
            value.history = false
        }
        if copy?.profile.capture == nil { value.screen = false }
        return value
    }

    private var hasCast: Bool {
        guard let copy else { return pack != nil }
        return !copy.roster.characters.isEmpty || !copy.roster.defaultVoices.isEmpty
    }

    private var canImport: Bool {
        if target != nil && destination == nil { return false }
        if let comparisonTarget, reviewedTarget != comparisonTarget { return false }
        if pack != nil { return true }
        return reading || selection.screen || (selection.characters && hasCast)
            || (selection.recordings && (document.counts?.recordings ?? 0) > 0)
            || (selection.catalogue && (document.counts?.lines ?? 0) > 0)
            || (selection.history && (document.counts?.history ?? 0) > 0)
    }

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var copy: FullGameCopy? {
        if case .fullProfile(let copy) = document.file { return copy }
        return nil
    }
    private var pack: CharacterPack? {
        if case .characterPack(let pack) = document.file { return pack }
        return nil
    }
    private var plan: RosterImportPlan {
        var existing = destination.map { reader.characters.roster(for: $0.rosterKey) }
            ?? CharacterRoster(characters: [], defaultVoices: [:])
        var incoming = pack?.characters.map(\.entry) ?? []
        if let copy, selection.characters {
            if destination == nil {
                existing.defaultVoices = copy.roster.defaultVoices
                existing.importChoices = copy.roster.importChoices
            }
            incoming = copy.roster.characters
            if !selection.history {
                for i in incoming.indices { incoming[i].example = "" }
            }
        }
        return RosterImportPlan(existing: existing, incoming: incoming,
                                preset: destination?.recognitionPreset ?? copy?.profile.recognitionPreset ?? "Generic", choices: owners)
    }

    @ViewBuilder private var destinationPicker: some View {
        Picker(ui.text("Import into", "Куда импортировать"), selection: $target) {
            Text(ui.text("New profile", "Новый профиль")).tag(nil as UUID?)
            ForEach(reader.gameProfiles) { game in Text(game.name).tag(Optional(game.id)) }
        }
        .accessibilityIdentifier("import-destination")
        .onChange(of: target) { _, value in
            owners = [:]
            reading = value == nil && copy != nil
            options.screen = value == nil
            replaceRule = false
        }
        if let id = comparisonTarget {
            if let comparisonFailure {
                Text(comparisonFailure).foregroundStyle(.red)
            } else if reviewedTarget != id {
                ProgressView(ui.text("Checking recordings…", "Сравниваю записи…")).controlSize(.small)
            } else if !matches.isEmpty {
                HStack {
                    Button(ui.text("Compare recordings", "Сравнить озвучку") + " · " + String(matches.count)) { comparing = true }
                        .accessibilityIdentifier("compare-recordings")
                    Text(ui.text("Keep mine · ", "Оставить мои · ") + String(matches.count - replacements.count)
                         + ui.text("    Replace · ", "    Заменить · ") + String(replacements.count))
                        .font(.callout).monospacedDigit()
                }
            }
        }

    }

    @ViewBuilder private var choices: some View {
        if let copy {
            Text(copy.profile.name).font(.headline)
            if let counts = document.counts {
                Text(ui.text("Lines · ", "Реплики · ") + String(counts.lines)
                     + ui.text("    Recordings · ", "    Записи · ") + String(counts.recordings)
                     + ui.text("    History · ", "    История · ") + String(counts.history))
                    .font(.callout.bold())
            }
            if hasCast {
                Toggle(ui.text("Characters, aliases and voices", "Персонажи, псевдонимы и голоса"), isOn: $options.characters)
                    .accessibilityIdentifier("import-characters")
            }
            if let counts = document.counts {
                if counts.recordings > 0 {
                    Toggle(ui.text("Recorded lines and audio files", "Озвученные реплики и аудиофайлы"), isOn: $options.recordings)
                        .accessibilityIdentifier("import-audio")
                }
                if counts.lines > 0 {
                    Toggle(ui.text("Entire dialogue catalogue (text)", "Весь каталог реплик (текст)"), isOn: $options.catalogue)
                        .accessibilityIdentifier("import-catalogue")
                }
                if counts.history > 0 {
                    Toggle(ui.text("Recognition history", "История распознавания"), isOn: $options.history)
                        .accessibilityIdentifier("import-history")
                }
            }
            Toggle(ui.text("Reading settings", "Настройки чтения"), isOn: $reading).accessibilityIdentifier("import-reading")
            if let capture = copy.profile.capture {
                Toggle(ui.text("Screen, window and capture regions", "Экран, окно и области захвата"), isOn: $options.screen)
                    .accessibilityIdentifier("import-screen")
                if options.screen { Text(captureDescription(capture)).font(.callout).foregroundStyle(.secondary) }
            } else if target == nil { Text(captureDescription(nil)).foregroundStyle(.secondary) }
        }
    }

    private func performImport() {
        let plan = plan
        guard let roster = plan.roster, canImport else { return }
        let selected = selection
        let chosen = comparisonTarget == nil ? [] : matches.filter { replacements.contains($0.id) }
        importing = true
        Task {
            defer { importing = false }
            do {
                if let target, let destination {
                    let skipped = try await reader.mergeGameProfile(document, into: target, options: selected, reading: reading,
                                                                   plan: plan, packRule: replaceRule ? pack?.rule : nil, replacing: chosen)
                    result = ui.text("Added to ", "Добавлено в профиль «") + destination.name + ui.text(".", "».")
                        + (chosen.isEmpty ? "" : ui.text(" Lines replaced · ", " Реплик с новой озвучкой · ") + String(chosen.count))
                        + (skipped == 0 ? "" : ui.text(" Incoming recordings skipped to keep local audio · ",
                                                       " Пропущено входящих записей для сохранения местной озвучки · ") + String(skipped))
                    return
                } else if let package = document.packageURL {
                    try await reader.importGamePackage(from: package, transfer: document.file, roster: roster,
                                                       destination: document.destination, options: selected, reading: reading)
                } else if let copy {
                    reader.importGameCopy(copy.template(options: selected, reading: reading), roster: roster)
                } else if let pack {
                    var game = GameProfile(name: ui.text("Imported characters", "Импортированные персонажи"), rosterKey: "",
                                           recognitionPreset: "Generic", settings: ProfileVoiceSettings(VoiceSettings()),
                                           mode: .game, prioritizeCast: true)
                    game.rule = pack.rule
                    reader.importGameCopy(game, roster: roster)
                }
                dismiss()
            } catch { errorText = (error as? BilingualText)?.localized(in: ui) ?? error.localizedDescription }
        }
    }

    private func captureDescription(_ capture: GameCapture?) -> String {
        switch capture {
        case .window(let window):
            return ui.text("Confirm the window on this Mac", "Подтверди окно на этом Mac") + " · " + window.title
        case .display(let display):
            return ui.text("Confirm the display on this Mac", "Подтверди экран на этом Mac") + " · " + display.displayID
        case nil: return ui.text("Choose a capture source on this Mac.", "Выбери источник захвата на этом Mac.")
        }
    }

    private var missing: [String] {
        var ids: [AppLanguage: Set<String>] = [:]
        let characters = selection.characters ? (copy?.roster.characters ?? pack?.characters.map(\.entry) ?? []) : []
        for entry in characters {
            if let id = entry.voiceID { ids[entry.language, default: []].insert(id) }
        }
        if let copy, reading {
            ids[.russian, default: []].insert(copy.profile.settings.russianVoiceID)
            ids[.english, default: []].insert(copy.profile.settings.englishVoiceID)
        }
        if let copy, selection.characters && target == nil {
            for (key, voice) in copy.roster.defaultVoices {
                if let language = AppLanguage(rawValue: String(key.prefix(2))) {
                    ids[language, default: []].insert(voice)
                }
            }
        }
        return AppLanguage.allCases.flatMap { language -> [String] in
            let installed = reader.availableSpeakers(for: language)
            let available = Set(installed.map(\.rawValue))
            let settings = (reading ? copy?.profile : destination)?.settings.resolve(with: installed) ?? reader.voiceSettings
            let readerVoice = settings.speaker(for: language, available: installed)?.title
                ?? ui.text("No installed voice", "Нет установленного голоса")
            return (ids[language] ?? []).subtracting(available).sorted().map {
                language.rawValue.uppercased() + " · " + $0 + " · " + ui.text("Reader voice", "Голос читалки") + " · " + readerVoice
            }
        }
    }

    var body: some View {
        let plan = plan
        let roster = plan.roster
        VStack(alignment: .leading, spacing: 12) {
            Text(ui.text("Import preview", "Предпросмотр импорта")).font(.title2.bold())
            destinationPicker
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    choices
                    if let pack, let destination, pack.rule != destination.rule {
                        Toggle(ui.text("Use the pack’s speaker rule", "Применить правило имён из набора"), isOn: $replaceRule)
                        Text(ruleDescription(pack.rule)).font(.caption).textSelection(.enabled)
                    }
                    if !plan.added.isEmpty {
                        GroupBox(ui.text("New characters", "Новые персонажи") + " · " + String(plan.added.count)) {
                            Text(plan.added.map { $0.label + " (" + $0.language.rawValue + ")" }.joined(separator: ", "))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !plan.conflicts.isEmpty {
                        Text(ui.text("Choose which character each name belongs to", "Выбери, кому принадлежит каждое имя")).font(.headline)
                        ForEach(plan.conflicts) { conflict in
                            Picker(conflict.spelling + " (" + conflict.language.rawValue + ")",
                                   selection: Binding(get: { owners[conflict.id] ?? conflict.previous ?? "" }, set: { owners[conflict.id] = $0 })) {
                                Text(ui.text("Choose…", "Выбрать…")).tag("")
                                ForEach(conflict.owners, id: \.self) { Text(plan.label(for: $0)).tag($0) }
                            }
                        }
                    }
                    if !missing.isEmpty {
                        Text(ui.text("Unavailable voices", "Недоступные голоса")).font(.headline)
                        Text(missing.joined(separator: "\n")).font(.callout).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if importing { ProgressView().controlSize(.small) }
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui.text("Import", "Импортировать")) { performImport() }
                .keyboardShortcut(.defaultAction)
                .disabled(!canImport || roster == nil || reader.activeGame.id != document.destination || reader.isPickingSource)
            }
        }
        .disabled(importing)
        .task(id: comparisonTarget) { await loadMatches() }
        .sheet(isPresented: $comparing) {
            if let id = comparisonTarget, let package = document.packageURL {
                RecordingComparison(ui: ui, settings: reader.voiceSettings, local: reader.dialogueFiles.audio(for: id),
                                    incoming: package.appending(path: "audio"), conflicts: matches, replacements: $replacements)
            }
        }
        .interactiveDismissDisabled(importing)
        .alert(ui.text("Import failed", "Ошибка импорта"), isPresented: Binding(
            get: { errorText != nil }, set: { if !$0 { errorText = nil } }
        )) { Button("OK") {} } message: { Text(errorText ?? "") }
        .alert(ui.text("Import complete", "Импорт завершён"), isPresented: Binding(
            get: { result != nil }, set: { if !$0 { result = nil } }
        )) { Button("OK") { dismiss() } } message: { Text(result ?? "") }
        .padding(20).frame(width: 550, height: 570)
    }

    private func ruleDescription(_ rule: SpeakerRule) -> String {
        switch rule.format {
        case .colon: ui.text("Name: text", "Имя: текст")
        case .brackets: ui.text("[Name] text", "[Имя] текст")
        case .dash: ui.text("Name — text", "Имя — текст")
        case .custom: rule.pattern
        }
    }
}
