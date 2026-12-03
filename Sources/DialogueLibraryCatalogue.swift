import SwiftUI

@MainActor
final class DialoguePreparation: ObservableObject {
    @Published private(set) var progress: (done: Int, total: Int)?
    @Published private(set) var status: BilingualText?
    @Published private(set) var stopping = false
    private var task: Task<Void, Never>?

    func start(reader: Reader, character: GameCharacter, profileID: UUID) {
        guard reader.activeGame.id == profileID else { return }
        let label = BilingualText("Preparing · \(character.displayName)", "Подготовка · \(character.displayName)")
        let stopped = BilingualText("Preparation stopped · \(character.displayName)", "Подготовка остановлена · \(character.displayName)")
        run(label, stopped: stopped) { progress in
            var count = 0
            try await reader.prepareDialogue(characterID: character.id, profileID: profileID) { done, total in
                count = done
                progress(done, total)
            }
            return BilingualText("Ready · \(character.displayName) · \(count)", "Готово · \(character.displayName) · \(count)")
        }
    }

    func start(reader: Reader, recording selection: DialogueTrackSelection, model: VoiceBackend? = nil, profileID: UUID) {
        guard reader.activeGame.id == profileID else { return }
        run(BilingualText("Recording selected lines", "Озвучка выбранных реплик"),
            stopped: BilingualText("Recording stopped", "Озвучка остановлена")) { progress in
            try await reader.prepareMissingAudio(selection, model: model, profileID: profileID, progress: progress)
        }
    }

    private typealias ProgressUpdate = @MainActor (Int, Int) -> Void

    func start(reader: Reader, tracks: [DialogueTrackTarget], operation: DialogueTrackOperation, profileID: UUID) {
        guard !tracks.isEmpty, reader.activeGame.id == profileID else { return }
        run(operation.status, stopped: BilingualText("Track operation stopped", "Обработка дорожек остановлена")) { progress in
            try await reader.editTracks(tracks, operation: operation, profileID: profileID, progress: progress)
        }
    }

    private func run(_ label: BilingualText, stopped: BilingualText,
                     work: @escaping (@escaping ProgressUpdate) async throws -> BilingualText) {
        guard task == nil else { return }
        progress = (0, 0)
        stopping = false
        status = label
        task = Task {
            defer { progress = nil; task = nil; stopping = false }
            do {
                let completed = try await work { done, total in
                    self.progress = (done, total)
                }
                try Task.checkCancellation()
                status = completed
            } catch {
                if Task.isCancelled || error is CancellationError {
                    status = stopped
                } else {
                    status = BilingualText(dialogueError(error, ui: .english), dialogueError(error, ui: .russian))
                }
            }
        }
    }

    func cancel() {
        guard let task else { status = nil; return }
        stopping = true
        task.cancel()
    }
}

private struct CatalogueQuery: Equatable {
    let character: String?
    let search: String
    let audio: DialogueAudioFilter
    let page: Int
    let revision: Int
}

struct DialogueCatalogueView: View {
    @ObservedObject var reader: Reader
    let selection: DialogueLibrarySelection
    @ObservedObject var preparation: DialoguePreparation
    @State private var characterID: String?
    @State private var search = ""
    @State private var audioFilter: DialogueAudioFilter = .all
    @State private var indexingAudio = false
    @State private var indexError = ""
    @State private var page = 0
    @State private var rows: [DialoguePhrase] = []
    @State private var audioByPhrase: [Int64: [DialogueCachedTrack]]?
    @State private var loadedRevision: Int?
    @State private var selectedID: Int64?
    @State private var selectedLines = CatalogueLineSelection()
    @State private var selectAllRequest: UUID?
    @State private var trackRequest: DialogueTrackRequest?
    @State private var assigning: DialoguePhrase?
    @State private var more = false
    @State private var loading = true
    @State private var confirmingRemoval = false
    @State private var removalTarget: DialoguePhrase?
    @State private var removing = false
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
        CatalogueQuery(character: characterID, search: search, audio: audioFilter,
                       page: page, revision: reader.dialogueRevision)
    }

    private var filtered: Bool { audioFilter != .all }

    private var pageSelection: Binding<Set<Int64>> {
        let visible = rows
        return Binding(get: {
            Set(visible.filter(selectedLines.contains).map(\.id))
        }, set: { ids in
            guard filtered, rows.first?.id == visible.first?.id, rows.last?.id == visible.last?.id else { return }
            let current = Set(visible.filter(selectedLines.contains).map(\.id))
            guard ids != current else { return }
            selectAllRequest = nil
            var updated = selectedLines
            for row in visible where ids.contains(row.id) != current.contains(row.id) {
                updated.set(ids.contains(row.id), id: row.id, language: row.language)
            }
            selectedLines = updated
        })
    }

    private var detailID: Int64? {
        if filtered { return selectedLines.singleID }
        return selectedID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(ui.text("Character", "Персонаж"), selection: $characterID) {
                    Text(ui.text("All characters", "Все персонажи")).tag(nil as String?)
                    ForEach(roster.values.filter { !$0.isHidden && $0.language == ui }.sorted { $0.displayName.compare($1.displayName, options: [.caseInsensitive, .numeric], locale: $0.language.locale) == .orderedAscending }) { entry in
                        Text(entry.displayName + " · " + entry.language.rawValue.uppercased()).tag(Optional(entry.id))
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
            HStack {
                TextField(ui.text("Find a line", "Найти реплику"), text: $search).textFieldStyle(.roundedBorder)
                Picker(ui.text("Audio filter", "Фильтр по аудио"), selection: $audioFilter) {
                    ForEach(DialogueAudioFilter.allCases, id: \.self) { filter in
                        Text(filter.title(in: ui)).tag(filter)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if filtered { trackSelectionControls }
            HStack(alignment: .top, spacing: 12) {
                DialogueListPanel(ui: ui) {
                    if rows.isEmpty {
                        DialogueEmptyView(text: loading || indexingAudio ? ui.text("Loading…", "Загрузка…")
                                      : ui.text("No lines found", "Реплики не найдены"))
                    } else if filtered {
                        List(rows, id: \.id, selection: pageSelection) { phrase in
                            catalogueRow(phrase).tag(phrase.id)
                        }
                    } else {
                        List(rows, id: \.id, selection: $selectedID) { phrase in
                            catalogueRow(phrase).tag(phrase.id)
                        }
                    }
                }
                if !rows.isEmpty && (!filtered || selectedLines.count <= 1) {
                    Divider()
                    ScrollView {
                        if let phrase = rows.first(where: { $0.id == detailID }) { details(phrase) }
                        else { Text(ui.text("Select a line", "Выберите реплику")).foregroundStyle(.secondary) }
                    }.frame(width: 254)
                }
            }.frame(maxHeight: .infinity)
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if filtered, !indexError.isEmpty { Text(indexError).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                if selection.characterID == nil {
                    Button(ui.text("Delete entire catalogue…", "Удалить весь каталог…"), role: .destructive) {
                        removalTarget = nil
                        confirmingRemoval = true
                    }.disabled(removing || (rows.isEmpty && search.isEmpty && characterID == nil))
                }
                Spacer()
                if filtered && indexingAudio {
                    ProgressView().controlSize(.small)
                    Text(ui.text("Finding older recordings…", "Поиск прежних записей…"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                DialoguePagination(ui: ui, page: $page, hasMore: more)
            }
        }
        .onChange(of: characterID) { resetSelection() }
        .onChange(of: search) { resetSelection() }
        .onChange(of: audioFilter) { resetSelection() }
        .onChange(of: page) { rows = []; selectedID = nil }
        .onChange(of: ui) { if let characterID, roster[characterID]?.language != ui { self.characterID = nil } }
        .task(id: query) { await load(query) }
        .task(id: audioFilter) { await indexOlderRecordings() }
        .task(id: selectAllRequest) {
            if let request = selectAllRequest { await selectAllMatching(request) }
        }
        .alert(removalTarget == nil ? ui.text("Delete the entire catalogue?", "Удалить весь каталог?")
                                    : ui.text("Delete this line?", "Удалить эту реплику?"), isPresented: $confirmingRemoval) {
            Button(ui.text("Cancel", "Отмена"), role: .cancel) {}
            Button(ui.text("Delete", "Удалить"), role: .destructive) { remove(removalTarget) }
        } message: {
            if let phrase = removalTarget {
                Text(ui.text("“\(phrase.text)” will be removed from the catalogue. Session history is kept.",
                             "«\(phrase.text)» будет удалена из каталога. История сеансов сохранится."))
            } else {
                Text(ui.text("All lines and TSV links in \(reader.activeGame.name) will be removed, including both languages and all characters. Session history is kept.",
                             "Будут удалены все реплики и привязки TSV профиля «\(reader.activeGame.name)» для обоих языков и всех персонажей. История сеансов сохранится."))
            }
        }
        .sheet(item: $assigning) { phrase in
            DialogueAssignmentView(reader: reader, profileID: selection.profileID, assignment: .phrase(phrase))
        }
        .sheet(item: $trackRequest) { request in
            DialogueTrackBatchView(reader: reader, profileID: selection.profileID, request: request) { tracks, operation in
                preparation.start(reader: reader, tracks: tracks, operation: operation, profileID: selection.profileID)
                selectedLines = CatalogueLineSelection()
                if case .delete = operation { page = 0 }
            }
        }
    }

    private var trackSelectionControls: some View {
        HStack {
            Button(ui.text("Select all", "Выбрать все")) { selectAllRequest = UUID() }
                .disabled(loading || indexingAudio || !indexError.isEmpty || rows.isEmpty || selectAllRequest != nil)
                .help(ui.text("Select matching lines on every catalogue page.", "Выбрать подходящие реплики на всех страницах каталога."))
            Text(ui.text("Selected · \(selectedLines.count)", "Выбрано · \(selectedLines.count)")).monospacedDigit()
            if selectedLines.count > 0 {
                Button(ui.text("Clear selection", "Снять выбор")) { selectedLines = CatalogueLineSelection(); selectAllRequest = nil }
            }
            Spacer()
            let canRecord = selectedLines.count > 0 && selectAllRequest == nil && !indexingAudio && indexError.isEmpty && !loading &&
                audioByPhrase != nil && loadedRevision == reader.dialogueRevision &&
                !reader.isRunning && !reader.isBusy && !reader.isPreparingCapture
            if audioFilter == .withoutAudio {
                MissingRecordingControls(reader: reader, profileID: selection.profileID, languages: selectedLines.languages, canRecord: canRecord) { model in
                    preparation.start(reader: reader, recording: .catalogue(selectedLines, characterID: characterID),
                                      model: model, profileID: selection.profileID)
                    selectedLines = CatalogueLineSelection()
                    page = 0
                }
            } else {
                Group {
                    Button(ui.text("Regenerate tracks…", "Пересоздать дорожки…")) { reviewTracks(.regenerate) }
                    Button(ui.text("Delete tracks…", "Удалить дорожки…"), role: .destructive) { reviewTracks(.delete) }
                }.disabled(!canRecord)
            }
        }.disabled(removing || preparation.progress != nil)
    }

    private func reviewTracks(_ action: DialogueTrackRequest.Action) {
        trackRequest = DialogueTrackRequest(action: action, selection: .catalogue(selectedLines, characterID: characterID))
    }

    private func resetSelection() {
        selectAllRequest = nil
        selectedLines = CatalogueLineSelection()
        selectedID = nil
        rows = []
        page = 0
    }

    private func selectAllMatching(_ request: UUID) async {
        let filter = query
        defer { if selectAllRequest == request { selectAllRequest = nil } }
        do {
            let store = try reader.dialogueStore(for: selection.profileID)
            while filtered && selectAllRequest == request {
                let revision = reader.dialogueRevision
                let fetch = Task.detached(priority: .userInitiated) {
                    try store.catalogueSelection(search: filter.search, characterID: filter.character, audio: filter.audio)
                }
                let matches = try await withTaskCancellationHandler { try await fetch.value } onCancel: { fetch.cancel() }
                try Task.checkCancellation()
                guard selectAllRequest == request, reader.activeGame.id == selection.profileID,
                      audioFilter == filter.audio, search == filter.search, characterID == filter.character else { return }
                if revision == reader.dialogueRevision { selectedLines = matches; return }
            }
        } catch {
            if !Task.isCancelled && selectAllRequest == request { self.error = dialogueError(error, ui: ui) }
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

    private func catalogueRow(_ phrase: DialoguePhrase) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(phrase.text).lineLimit(2)
            HStack(spacing: 8) {
                Text(phrase.language.rawValue.uppercased() + " · " + appearanceSummary(phrase)).lineLimit(1)
                if let count = audioByPhrase?[phrase.id]?.count, count > 0 {
                    Label(ui.text("Cached tracks · \(count)", "Аудиодорожки · \(count)"), systemImage: "waveform")
                        .fixedSize()
                }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private func details(_ phrase: DialoguePhrase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(phrase.text).font(.headline).textSelection(.enabled)
            Text(phrase.language.title).font(.caption).foregroundStyle(.secondary)
            if let audioByPhrase {
                DialogueTrackView(reader: reader, profileID: selection.profileID, phrase: phrase,
                                  tracks: audioByPhrase[phrase.id] ?? [], preparing: preparation.progress != nil)
                    .id(phrase.id)
                    .disabled(loadedRevision != reader.dialogueRevision)
                Divider()
            }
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
            Button(ui.text("Delete line…", "Удалить реплику…"), role: .destructive) {
                removalTarget = phrase
                confirmingRemoval = true
            }.disabled(removing)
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

    private func remove(_ phrase: DialoguePhrase?) {
        guard !removing else { return }
        removing = true
        Task {
            defer { removing = false }
            do {
                try await reader.removeCatalogue(phrase, profileID: selection.profileID)
                selectedID = nil
                if phrase == nil { page = 0 }
            } catch { self.error = dialogueError(error, ui: ui) }
        }
    }

    private func indexOlderRecordings() async {
        indexError = ""
        indexingAudio = filtered
        guard filtered else { return }
        do { try await reader.indexRecordedAudio(profileID: selection.profileID) }
        catch {
            guard !Task.isCancelled else { return }
            indexError = ui.text("Couldn’t check older recordings. ", "Не удалось проверить прежние записи. ")
                + dialogueError(error, ui: ui)
        }
        if !Task.isCancelled { indexingAudio = false }
    }

    private func load(_ query: CatalogueQuery) async {
        loading = true
        error = ""
        do {
            if !query.search.isEmpty { try await Task.sleep(for: .milliseconds(150)) }
            let store = try reader.dialogueStore(for: selection.profileID)
            let refreshSelection = query.audio != .all && selectedLines.count > 0 && loadedRevision != query.revision
            let (result, eligible) = try await Task.detached(priority: .userInitiated) {
                let page = try store.catalog(search: query.search, characterID: query.character,
                                             limit: 51, offset: query.page * 50, audio: query.audio)
                let eligible = refreshSelection ? try store.catalogueSelection(search: query.search, characterID: query.character, audio: query.audio) : nil
                return (page, eligible)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == selection.profileID else { return }
            if result.isEmpty, page > 0 { page -= 1; return }
            let visible = Array(result.prefix(50))
            do {
                let tracks = try await reader.cachedAudio(for: visible, profileID: selection.profileID)
                try Task.checkCancellation()
                guard reader.activeGame.id == selection.profileID else { return }
                audioByPhrase = tracks
                loadedRevision = query.revision
            } catch {
                guard !Task.isCancelled, reader.activeGame.id == selection.profileID else { return }
                audioByPhrase = nil
                self.error = ui.text("Couldn’t load cached audio. ", "Не удалось загрузить аудиодорожки. ")
                    + dialogueError(error, ui: ui)
            }
            rows = visible
            more = result.count > 50
            if let eligible { selectedLines.formIntersection(eligible) }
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
