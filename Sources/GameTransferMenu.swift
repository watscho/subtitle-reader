import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GameTransferMenu: View {
    @ObservedObject var reader: Reader
    @State private var document: ImportDocument?
    @State private var error: String?
    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        Menu {
            Button(ui.text("Export character pack…", "Экспорт набора персонажей…")) { export(full: false) }
            Button(ui.text("Export full profile…", "Экспорт полного профиля…")) { export(full: true) }
            Divider()
            Button(ui.text("Import…", "Импорт…")) { open() }
        } label: { Label(ui.text("Transfer", "Перенос"), systemImage: "square.and.arrow.up") }
        .fixedSize()
        .sheet(item: $document) { document in
            ImportPreview(reader: reader, document: document)
        }
        .alert(ui.text("File error", "Ошибка файла"), isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) { Button("OK") {} } message: { Text(error ?? "") }
    }

    private func export(full: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = reader.activeGame.name + (full ? ".profile.json" : ".characters.json")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = GameTransfer.export(reader.activeGame, library: reader.characters, full: full)
            try file.encode().write(to: url, options: .atomic)
        } catch { self.error = (error as? BilingualText)?.localized(in: ui) ?? error.localizedDescription }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            document = ImportDocument(file: try GameTransfer.read(from: url), destination: reader.activeGame.id)
        } catch {
            self.error = (error as? BilingualText)?.localized(in: ui) ?? error.localizedDescription
        }
    }
}

private struct ImportDocument: Identifiable {
    let id = UUID()
    let file: GameTransfer
    let destination: UUID
}

private struct ImportPreview: View {
    @ObservedObject var reader: Reader
    let document: ImportDocument
    @Environment(\.dismiss) private var dismiss
    @State private var owners: [String: String] = [:]
    @State private var replaceRule = false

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
        if let copy {
            return RosterImportPlan(existing: CharacterRoster(characters: [], defaultVoices: copy.roster.defaultVoices,
                                                               importChoices: copy.roster.importChoices),
                                    incoming: copy.roster.characters, preset: copy.profile.recognitionPreset, choices: owners)
        }
        return RosterImportPlan(existing: reader.characters.roster(for: reader.activeGame.rosterKey),
                                incoming: pack?.characters.map(\.entry) ?? [], preset: reader.activeGame.recognitionPreset, choices: owners)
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
        let characters = copy?.roster.characters ?? pack?.characters.map(\.entry) ?? []
        for entry in characters {
            if let id = entry.voiceID { ids[entry.language, default: []].insert(id) }
        }
        if let copy {
            ids[.russian, default: []].insert(copy.profile.settings.russianVoiceID)
            ids[.english, default: []].insert(copy.profile.settings.englishVoiceID)
            for (key, voice) in copy.roster.defaultVoices {
                if let language = AppLanguage(rawValue: String(key.prefix(2))) {
                    ids[language, default: []].insert(voice)
                }
            }
        }
        return AppLanguage.allCases.flatMap { language -> [String] in
            let installed = reader.availableSpeakers(for: language)
            let available = Set(installed.map(\.rawValue))
            let settings = copy?.profile.settings.resolve(with: installed) ?? reader.voiceSettings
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
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let copy {
                        Text(ui.text("Create a new profile", "Создать отдельный профиль") + " · " + copy.profile.name)
                        Text(captureDescription(copy.profile.capture)).foregroundStyle(.secondary)
                    } else {
                        Text(ui.text("Add characters to", "Добавить персонажей в") + " " + reader.activeGame.name)
                        Text(reader.activeGame.capture == nil ? captureDescription(nil) :
                                ui.text("Keep this game's capture source and region.", "Сохранится источник и область захвата этой игры."))
                            .foregroundStyle(.secondary)
                    }
                    if let pack, pack.rule != reader.activeGame.rule {
                        Toggle(ui.text("Use the pack’s speaker rule", "Применить правило имён из набора"), isOn: $replaceRule)
                        Text(ruleDescription(pack.rule)).font(.caption).textSelection(.enabled)
                    }
                    GroupBox(ui.text("New characters", "Новые персонажи") + " · " + String(plan.added.count)) {
                        Text(plan.added.map { $0.label + " (" + $0.language.rawValue + ")" }.joined(separator: ", "))
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui.text("Import", "Импортировать")) {
                    guard let roster = self.plan.roster, reader.activeGame.id == document.destination else { return }
                    if let copy { reader.importGameCopy(copy.profile, roster: roster) }
                    else if let pack {
                        var library = reader.characters
                        library.installRoster(roster, for: reader.activeGame.rosterKey)
                        reader.commitCharacterImport(library, rule: replaceRule ? pack.rule : reader.activeGame.rule)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(roster == nil || reader.activeGame.id != document.destination || reader.isPickingSource)
            }
        }
        .padding(20).frame(width: 520, height: 410)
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
