import SwiftUI

@MainActor
final class DialoguePreparation: ObservableObject {
    @Published private(set) var progress: (done: Int, total: Int)?
    @Published private(set) var status: BilingualText?
    @Published private(set) var stopping = false
    private var task: Task<Void, Never>?

    func start(reader: Reader, character: GameCharacter, profileID: UUID) {
        guard task == nil, reader.activeGame.id == profileID else { return }
        progress = (0, 0)
        stopping = false
        status = BilingualText("Preparing · \(character.label)", "Подготовка · \(character.label)")
        task = Task {
            defer { progress = nil; task = nil; stopping = false }
            do {
                try await reader.prepareDialogue(characterID: character.id, profileID: profileID) { done, total in
                    self.progress = (done, total)
                }
                try Task.checkCancellation()
                let done = progress?.done ?? 0
                status = BilingualText("Ready · \(character.label) · \(done)", "Готово · \(character.label) · \(done)")
            } catch {
                if Task.isCancelled || error is CancellationError {
                    status = BilingualText("Preparation stopped · \(character.label)", "Подготовка остановлена · \(character.label)")
                } else {
                    status = BilingualText(dialogueError(error, ui: .english), dialogueError(error, ui: .russian))
                }
            }
        }
    }

    func cancel() {
        guard let task else { return }
        stopping = true
        task.cancel()
    }
}

private struct CatalogueQuery: Equatable {
    let character: String?
    let search: String
    let page: Int
    let revision: Int
}

struct DialogueCatalogueView: View {
    @ObservedObject var reader: Reader
    let selection: DialogueLibrarySelection
    @ObservedObject var preparation: DialoguePreparation
    @State private var characterID: String?
    @State private var search = ""
    @State private var page = 0
    @State private var rows: [DialoguePhrase] = []
    @State private var selectedID: Int64?
    @State private var assigning: DialoguePhrase?
    @State private var more = false
    @State private var loading = true
    @State private var error = ""

    init(reader: Reader, selection: DialogueLibrarySelection, preparation: DialoguePreparation) {
        self.reader = reader
        self.selection = selection
        self.preparation = preparation
        _characterID = State(initialValue: selection.characterID)
    }

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var roster: [String: GameCharacter] { reader.characters.games[reader.characters.profile] ?? [:] }
    private var query: CatalogueQuery {
        CatalogueQuery(character: characterID, search: search, page: page, revision: reader.dialogueRevision)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(ui.text("Character", "Персонаж"), selection: $characterID) {
                    Text(ui.text("All characters", "Все персонажи")).tag(nil as String?)
                    ForEach(roster.values.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }) { entry in
                        Text(entry.label + " · " + entry.language.rawValue.uppercased()).tag(Optional(entry.id))
                    }
                }
                .frame(maxWidth: 350)
                Spacer()
                Button(ui.text("Prepare character’s lines", "Подготовить реплики персонажа")) {
                    if let id = characterID, let entry = roster[id] {
                        preparation.start(reader: reader, character: entry, profileID: selection.profileID)
                    }
                }
                .disabled(characterID == nil || preparation.progress != nil)
            }
            TextField(ui.text("Find a line", "Найти реплику"), text: $search).textFieldStyle(.roundedBorder)
            HStack(alignment: .top, spacing: 12) {
                if rows.isEmpty {
                    DialogueEmptyView(text: loading ? ui.text("Loading…", "Загрузка…")
                                      : ui.text("No lines found", "Реплики не найдены"))
                } else {
                    List(rows, id: \.id, selection: $selectedID) { phrase in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(phrase.text).lineLimit(2)
                            Text(phrase.language.rawValue.uppercased() + " · " + appearanceSummary(phrase))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.tag(phrase.id)
                    }
                    Divider()
                    ScrollView {
                        if let phrase = rows.first(where: { $0.id == selectedID }) { details(phrase) }
                        else { Text(ui.text("Select a line", "Выберите реплику")).foregroundStyle(.secondary) }
                    }.frame(width: 254)
                }
            }.frame(maxHeight: .infinity)
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                DialoguePagination(ui: ui, page: $page, hasMore: more)
            }
        }
        .onChange(of: characterID) { page = 0; rows = []; selectedID = nil }
        .onChange(of: search) { page = 0; rows = []; selectedID = nil }
        .onChange(of: page) { rows = []; selectedID = nil }
        .task(id: query) { await load(query) }
        .sheet(item: $assigning) { phrase in
            DialogueAssignmentView(reader: reader, profileID: selection.profileID, assignment: .phrase(phrase))
        }
    }

    private func appearanceSummary(_ phrase: DialoguePhrase) -> String {
        if let speaker = phrase.speakers.first(where: { $0.characterID == characterID }) {
            return ui.text("Appearances · \(speaker.count)", "Появления · \(speaker.count)")
        }
        if phrase.speakers.isEmpty { return ui.text("No assigned character", "Персонаж не назначен") }
        return phrase.speakers.map { (roster[$0.characterID]?.label ?? $0.characterID) + " · " + String($0.count) }
            .joined(separator: ", ")
    }

    private func details(_ phrase: DialoguePhrase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(phrase.text).font(.headline).textSelection(.enabled)
            Text(phrase.language.title).font(.caption).foregroundStyle(.secondary)
            Text(ui.text("Appearances by character", "Появления по персонажам")).font(.subheadline.bold())
            if phrase.speakers.isEmpty { Text("—").foregroundStyle(.secondary) }
            ForEach(phrase.speakers, id: \.characterID) { speaker in
                HStack {
                    Text(roster[speaker.characterID]?.label ?? speaker.characterID)
                    Spacer()
                    Text(String(speaker.count)).monospacedDigit()
                }
            }
            Button(ui.text("Add to character…", "Добавить персонажу…")) { assigning = phrase }
            if !phrase.sources.isEmpty {
                Divider()
                Text(ui.text("TSV rows", "Строки TSV")).font(.subheadline.bold())
                ForEach(phrase.sources.indices, id: \.self) { i in
                    let row = phrase.sources[i]
                    Text([row.source, row.rowID, row.rawSpeaker, row.category].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).textSelection(.enabled)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(_ query: CatalogueQuery) async {
        loading = true
        error = ""
        do {
            if !query.search.isEmpty { try await Task.sleep(for: .milliseconds(150)) }
            let store = try reader.dialogueStore(for: selection.profileID)
            let result = try await Task.detached(priority: .userInitiated) {
                try store.catalog(search: query.search, characterID: query.character, limit: 51, offset: query.page * 50)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == selection.profileID else { return }
            if result.isEmpty, page > 0 { page -= 1; return }
            rows = Array(result.prefix(50))
            more = result.count > 50
            if !rows.contains(where: { $0.id == selectedID }) { selectedID = nil }
        } catch {
            if Task.isCancelled { return }
            self.error = dialogueError(error, ui: ui)
            rows = []
            more = false
        }
        loading = false
    }
}
