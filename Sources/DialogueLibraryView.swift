import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DialogueLibraryRevision: Hashable {
    let profileID: UUID
    let revision: Int
}

struct DialogueLibrarySelection: Identifiable {
    let id = UUID()
    let profileID: UUID
    var characterID: String?
}

func dialogueError(_ error: Error, ui: AppLanguage) -> String {
    (error as? BilingualText)?.localized(in: ui) ?? error.localizedDescription
}

struct DialogueLibraryView: View {
    @ObservedObject var reader: Reader
    let selection: DialogueLibrarySelection
    @Environment(\.dismiss) private var dismiss
    @State private var history = false
    @State private var importFile: DialogueImportFile?
    @State private var notice = ""
    @State private var archiveImport: Task<Void, Never>?
    @State private var cancellingArchive = false
    @State private var archiveError = ""
    @ObservedObject private var preparation: DialoguePreparation

    init(reader: Reader, selection: DialogueLibrarySelection) {
        self.reader = reader
        self.selection = selection
        self.preparation = reader.dialoguePreparation
    }

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var supportsArchive: Bool { reader.activeGame.recognitionPreset == "GTA VI" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ui.text("Dialogue library", "Библиотека реплик")).font(.title2.bold())
                    Text(reader.activeGame.name).foregroundStyle(.secondary)
                }
                Spacer()
                Button(ui.text("Import subtitles…", "Импорт субтитров…")) { selectImport() }
                    .disabled(archiveImport != nil)
                Button(ui.text("Done", "Готово")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if selection.characterID == nil, supportsArchive {
                VStack(alignment: .leading, spacing: 5) {
                    Link(ui.text("GTA VI subtitles on GitHub", "Субтитры GTA VI на GitHub"), destination: GTADialogueArchive.repository)
                    Text(ui.text("Choose Code → Download ZIP on GitHub, then use Import subtitles to open the ZIP or extracted folder.",
                                 "На GitHub выбери Code → Download ZIP, затем открой ZIP или распакованную папку через «Импорт субтитров»."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Picker(ui.text("Library view", "Раздел библиотеки"), selection: $history) {
                Text(ui.text("Catalogue", "Каталог")).tag(false)
                Text(ui.text("Session history", "История сеансов")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if !notice.isEmpty {
                Text(notice).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if !archiveError.isEmpty {
                Text(archiveError).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            if archiveImport != nil {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(ui.text("Importing both languages…", "Импортируются оба языка…")).foregroundStyle(.secondary)
                    Spacer()
                    Button(ui.text("Cancel import", "Отменить импорт")) {
                        cancellingArchive = true
                        archiveImport?.cancel()
                    }.disabled(cancellingArchive)
                }
            }
            if history {
                DialogueHistoryView(reader: reader, profileID: selection.profileID, preparation: preparation)
            } else {
                DialogueCatalogueView(reader: reader, selection: selection, preparation: preparation)
            }
            if let status = preparation.status {
                Divider()
                HStack {
                    if let progress = preparation.progress {
                        if progress.total > 0 {
                            ProgressView(value: Double(progress.done), total: Double(progress.total)).frame(width: 100)
                            Text("\(progress.done) / \(progress.total)").monospacedDigit()
                        } else { ProgressView().controlSize(.small) }
                    }
                    if preparation.progress != nil, !preparation.stopping, let activity = reader.voiceStartup {
                        VoiceStartupLabel(activity: activity, language: ui)
                    } else {
                        Text(status.localized(in: ui)).lineLimit(2).textSelection(.enabled)
                    }
                    Spacer()
                    if preparation.progress != nil {
                        Button(ui.text("Cancel preparation", "Отменить подготовку")) { preparation.cancel() }
                            .disabled(preparation.stopping)
                    }
                }.font(.callout)
            }
        }
        .padding(20)
        .frame(width: 780, height: 550)
        .environment(\.locale, ui.locale)
        .onChange(of: reader.activeGame.id) { dismiss() }
        .onDisappear { archiveImport?.cancel() }
        .sheet(item: $importFile) { file in
            DialogueImportView(reader: reader, file: file, profileID: selection.profileID) { count in
                notice = ui.text("Imported rows · \(count)", "Импортировано строк · \(count)")
            }
        }
    }

    private func selectImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = supportsArchive ? [.tabSeparatedText, .plainText, .zip] : [.tabSeparatedText, .plainText]
        panel.canChooseDirectories = supportsArchive
        panel.prompt = ui.text("Import", "Импортировать")
        if supportsArchive {
            panel.message = ui.text("Choose a TSV, the GTA VI ZIP, or the folder with en-US.tsv and ru-RU.tsv.",
                                    "Выбери TSV, ZIP GTA VI или папку с en-US.tsv и ru-RU.tsv.")
        }
        Task {
            guard await panel.begin() == .OK, let url = panel.url, reader.activeGame.id == selection.profileID else { return }
            notice = ""
            archiveError = ""
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            if supportsArchive, isDirectory || url.pathExtension.lowercased() == "zip" {
                importArchive(url)
            } else {
                importFile = DialogueImportFile(url: url)
            }
        }
    }

    private func importArchive(_ url: URL) {
        archiveImport = Task {
            defer { archiveImport = nil; cancellingArchive = false }
            do {
                let result = try await reader.importGTADialogue(at: url, profileID: selection.profileID)
                let english = (result.rows[.english] ?? 0).formatted()
                let russian = (result.rows[.russian] ?? 0).formatted()
                notice = ui.text("Imported lines · English \(english) · Russian \(russian)",
                                 "Импортированы реплики · русский \(russian) · английский \(english)")
            } catch is CancellationError {
                notice = ui.text("Import cancelled.", "Импорт отменён.")
            } catch {
                archiveError = dialogueError(error, ui: ui)
            }
        }
    }
}

struct DialoguePagination: View {
    let ui: AppLanguage
    @Binding var page: Int
    let hasMore: Bool
    var body: some View {
        HStack(spacing: 8) {
            Button { page -= 1 } label: { Image(systemName: "chevron.left") }
                .disabled(page == 0).accessibilityLabel(ui.text("Previous page", "Предыдущая страница"))
            Text(ui.text("Page \(page + 1)", "Страница \(page + 1)")).monospacedDigit()
            Button { page += 1 } label: { Image(systemName: "chevron.right") }
                .disabled(!hasMore).accessibilityLabel(ui.text("Next page", "Следующая страница"))
        }.controlSize(.small)
    }
}

enum DialogueAssignment {
    case phrase(DialoguePhrase)
    case appearances([UUID], AppLanguage)

    var language: AppLanguage {
        switch self {
        case .phrase(let phrase): return phrase.language
        case .appearances(_, let language): return language
        }
    }
}

/// A single sheet handles both a catalogue association and an assignment to specific history events.
struct DialogueAssignmentView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    let assignment: DialogueAssignment
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var owner: String?
    @State private var sourceIndex: Int?
    @State private var working = false
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var name: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var candidates: [GameCharacter] {
        let roster = reader.characters
        return (roster.games[roster.profile] ?? [:]).values
            .filter { !$0.isHidden && $0.language == assignment.language && (name.isEmpty || $0.matchesName(name)) }
            .sorted { $0.displayName.compare($1.displayName, options: [.caseInsensitive, .numeric], locale: $0.language.locale) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch assignment {
            case .phrase(let phrase):
                Text(ui.text("Add line to character", "Добавить реплику персонажу")).font(.headline)
                Text(phrase.text).lineLimit(3).textSelection(.enabled)
                if !phrase.sources.isEmpty {
                    Picker(ui.text("Link to", "Привязать к"), selection: $sourceIndex) {
                        Text(ui.text("This text", "Этому тексту")).tag(nil as Int?)
                        ForEach(phrase.sources.indices, id: \.self) { i in
                            let source = phrase.sources[i]
                            Text(source.source + " · " + source.rowID).tag(Optional(i))
                        }
                    }
                    .onAppear { if phrase.sources.count == 1 { sourceIndex = 0 } }
                    .help(ui.text("A link to a source row follows its ID when its text changes.",
                                  "При привязке к строке TSV назначение сохранится по её ID, даже если изменится текст."))
                }
            case .appearances(let ids, _):
                Text(ui.text("Assign speaker · \(ids.count) selected", "Назначить говорящего · Выбрано \(ids.count)"))
                    .font(.headline)
            }
            TextField(ui.text("Find or enter a name", "Найти или ввести имя"), text: $search)
                .textFieldStyle(.roundedBorder)
            List(candidates, selection: $owner) { entry in Text(entry.displayName).tag(entry.id) }
                .onChange(of: search) { owner = nil }
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(owner == nil && !name.isEmpty
                       ? ui.text("Use “\(name)”", "Назначить «\(name)»")
                       : ui.text("Assign", "Назначить")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(owner == nil && name.isEmpty)
            }
        }
        .disabled(working || reader.activeGame.id != profileID)
        .interactiveDismissDisabled(working)
        .padding(18).frame(width: 460, height: 365)
    }

    private func save() {
        guard !working, reader.activeGame.id == profileID else { return }
        do {
            let store = try reader.dialogueStore(for: profileID)
            let id = try owner ?? reader.ensureDialogueCharacter(named: name, language: assignment.language, profileID: profileID)
            let assignment = self.assignment
            let index = sourceIndex
            working = true
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) {
                        switch assignment {
                        case .phrase(let phrase):
                            let source = index.flatMap { phrase.sources.indices.contains($0) ? phrase.sources[$0] : nil }
                            try store.link(phraseID: phrase.id, characterID: id, source: source)
                        case .appearances(let ids, _):
                            try store.assign(occurrenceIDs: ids, characterID: id)
                        }
                    }.value
                    guard reader.activeGame.id == profileID else { return }
                    reader.dialogueLibraryDidChange(profileID: profileID)
                    dismiss()
                } catch { self.error = dialogueError(error, ui: ui) }
                working = false
            }
        } catch { self.error = dialogueError(error, ui: ui) }
    }
}

struct DialogueListPanel<Content: View>: View {
    let ui: AppLanguage
    @ViewBuilder let content: () -> Content

    var body: some View {
        GroupBox(ui.text("Lines", "Список реплик")) {
            content().scrollContentBackground(.hidden)
        }
    }
}

struct DialogueEmptyView: View {
    let text: String
    var body: some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
