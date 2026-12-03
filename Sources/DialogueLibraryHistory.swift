import SwiftUI

private struct DialogueHistoryQuery: Equatable {
    let session: UUID?
    let search: String
    let audio: DialogueAudioFilter
    let speaker: DialogueHistorySpeaker?
    let ready: Bool
    let page: Int
    let revision: Int
}

private struct DialogueHistorySpeakerQuery: Equatable {
    let session: UUID?
    let revision: Int
}

struct DialogueHistoryView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    @ObservedObject var preparation: DialoguePreparation
    @State private var sessions: [DialogueSession] = []
    @State private var sessionID: UUID?
    @State private var sessionPage = 0
    @State private var moreSessions = false
    @State private var sessionError = ""
    @State private var search = ""
    @State private var audioFilter: DialogueAudioFilter = .all
    @State private var speakerFilter: DialogueHistorySpeaker?
    @State private var sessionSpeakers: [(speaker: DialogueHistorySpeaker, rawLabel: String?)] = []
    @State private var speakerError = ""
    @State private var checkedSession: UUID?
    @State private var checkError = ""
    @State private var rows: [DialogueOccurrence] = []
    @State private var audioByPhrase: [Int64: [DialogueCachedTrack]]?
    @State private var loadedAudioRevision: Int?
    @State private var audioError = ""
    @State private var selected: [UUID: HistoryRecordingEntry] = [:]
    @State private var selectingAll: UUID?
    @State private var page = 0
    @State private var more = false
    @State private var loading = true
    @State private var assigning = false
    @State private var saving = false
    @State private var removal: DialogueHistoryRemoval?
    @State private var confirmingRemoval = false
    @State private var trackRequest: DialogueTrackRequest?
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var roster: [String: GameCharacter] { reader.characters.games[reader.characters.profile] ?? [:] }
    private var pageSelection: Binding<Set<UUID>> {
        let visible = rows
        return Binding(get: {
            Set(visible.compactMap { selected[$0.id]?.id })
        }, set: { ids in
            guard rows.first?.id == visible.first?.id, rows.last?.id == visible.last?.id else { return }
            guard ids != Set(visible.compactMap { selected[$0.id]?.id }) else { return }
            selectingAll = nil
            var updated = selected
            for row in visible {
                updated[row.id] = ids.contains(row.id) ? row.recordingEntry : nil
            }
            selected = updated
        })
    }
    private var selectedWithoutAudio: [HistoryRecordingEntry] {
        guard let audioByPhrase, loadedAudioRevision == reader.dialogueRevision else { return [] }
        if audioFilter == .withoutAudio { return Array(selected.values) }
        return selected.values.filter { audioByPhrase[$0.phraseID, default: []].isEmpty }
    }
    private var canEditSelectedAudio: Bool {
        guard !selected.isEmpty, selectingAll == nil, loadedAudioRevision == reader.dialogueRevision,
              audioByPhrase != nil, !saving, preparation.progress == nil,
              !reader.isRunning, !reader.isBusy, !reader.isPreparingCapture else { return false }
        return true
    }
    private var filteredSession: UUID? { audioFilter == .all ? nil : sessionID }
    private var selectedLanguage: AppLanguage? {
        guard let language = selected.values.first?.language,
              selected.values.allSatisfy({ $0.language == language }) else { return nil }
        return language
    }
    private var query: DialogueHistoryQuery {
        DialogueHistoryQuery(session: sessionID, search: search, audio: audioFilter, speaker: speakerFilter,
                             ready: filteredSession == nil || filteredSession == checkedSession,
                             page: page, revision: reader.dialogueRevision)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(ui.text("Session", "Сеанс"), selection: $sessionID) {
                    if sessionID == nil { Text("—").tag(nil as UUID?) }
                    ForEach(sessions, id: \.id) { session in
                        Text(session.date.formatted(.dateTime.year().month().day().hour().minute().second().locale(ui.locale))
                             + " · " + String(session.count)).tag(Optional(session.id))
                    }
                }
                if sessionPage > 0 || moreSessions {
                    DialoguePagination(ui: ui, page: $sessionPage, hasMore: moreSessions)
                }
                Picker(ui.text("Character", "Персонаж"), selection: $speakerFilter) {
                    Text(ui.text("All characters", "Все персонажи")).tag(nil as DialogueHistorySpeaker?)
                    ForEach(sessionSpeakers.sorted {
                        speakerLabel($0).compare(speakerLabel($1), options: [.caseInsensitive, .numeric], locale: ui.locale) == .orderedAscending
                    }, id: \.speaker) { option in
                        Text(speakerLabel(option)).tag(Optional(option.speaker))
                    }
                }.frame(maxWidth: 215).disabled(sessionSpeakers.isEmpty)
                Spacer()
                Button(ui.text("Delete session…", "Удалить сеанс…"), role: .destructive) {
                    if let sessionID { confirm(.session(sessionID)) }
                }.disabled(sessionID == nil || saving)
            }
            HStack {
                TextField(ui.text("Search this session", "Найти в этом сеансе"), text: $search).textFieldStyle(.roundedBorder)
                Picker(ui.text("Audio filter", "Фильтр по аудио"), selection: $audioFilter) {
                    ForEach(DialogueAudioFilter.allCases, id: \.self) { filter in
                        Text(filter.title(in: ui)).tag(filter)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                if audioFilter != .all {
                    Button(ui.text("Select all", "Выбрать все")) { selectAllMatching() }
                        .disabled(loading || saving || rows.isEmpty || !query.ready || selectingAll != nil || preparation.progress != nil)
                        .help(ui.text("Select matching lines on every page of this session.",
                                      "Выбрать подходящие реплики на всех страницах этого сеанса."))
                }
                if audioFilter == .all {
                    Button(ui.text("Record selected", "Озвучить выбранные")) {
                        preparation.start(reader: reader, recording: .history(selectedWithoutAudio), profileID: profileID)
                    }
                    .disabled(!canEditSelectedAudio || selectedWithoutAudio.isEmpty)
                    .help(ui.text("Generate missing recordings with the speakers’ profile settings.",
                                  "Создать недостающие дорожки с настройками голосов из профиля."))
                }
            }
            if audioFilter == .withoutAudio {
                MissingRecordingControls(reader: reader, profileID: profileID, languages: Set(selected.values.lazy.map(\.language)),
                                         canRecord: canEditSelectedAudio) { model in
                    preparation.start(reader: reader, recording: .history(Array(selected.values)), model: model, profileID: profileID)
                    selected = [:]
                }.disabled(preparation.progress != nil || saving)
            }
            if audioFilter == .withAudio {
                HStack {
                    Button(ui.text("Regenerate tracks…", "Пересоздать дорожки…")) {
                        trackRequest = DialogueTrackRequest(action: .regenerate, selection: .history(Array(selected.values)))
                    }
                    Button(ui.text("Delete tracks…", "Удалить дорожки…"), role: .destructive) {
                        trackRequest = DialogueTrackRequest(action: .delete, selection: .history(Array(selected.values)))
                    }
                }.disabled(!canEditSelectedAudio)
            }
            HStack(alignment: .top, spacing: 12) {
                DialogueListPanel(ui: ui) {
                    if rows.isEmpty {
                        DialogueEmptyView(text: !checkError.isEmpty && !query.ready ? ui.text("Audio unavailable", "Аудио недоступно") :
                            !query.ready ? ui.text("Checking recordings…", "Проверка аудиодорожек…") :
                            loading ? ui.text("Loading…", "Загрузка…") :
                            (sessionID == nil ? ui.text("History appears when the game shows subtitles.", "История появится, когда в игре будут показаны субтитры.") :
                                ui.text("No appearances found", "Появления не найдены")))
                    } else {
                        List(rows, id: \.id, selection: pageSelection) { event in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(speakerName(event)).font(.callout.bold())
                                    Text(event.date, format: .dateTime.hour().minute().second()).font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    audioStatus(event)
                                }
                                Text(event.finalText).lineLimit(3)
                                if event.corrected {
                                    Text(ui.text("Corrected from TSV", "Исправлено по TSV"))
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                                }
                            }.tag(event.id)
                        }
                    }
                }
                if !rows.isEmpty {
                    Divider()
                    ScrollView {
                        if selected.count == 1, let row = rows.first(where: { selected[$0.id] != nil }) { detail(row) }
                        else {
                            Text(selected.isEmpty ? ui.text("Select a line to see its audio and original OCR.", "Выберите реплику, чтобы открыть аудиодорожки и исходный OCR.")
                                 : ui.text("Selected appearances · \(selected.count)", "Выбрано появлений · \(selected.count)"))
                                .foregroundStyle(.secondary)
                        }
                    }.frame(width: 254)
                }
            }.frame(maxHeight: .infinity)
            if !sessionError.isEmpty || !error.isEmpty || !audioError.isEmpty || !checkError.isEmpty || !speakerError.isEmpty {
                Text([sessionError, error, audioError, checkError, speakerError].filter { !$0.isEmpty }.joined(separator: "\n")).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                Text(ui.text("Selected · \(selected.count)", "Выбрано · \(selected.count)")).foregroundStyle(.secondary)
                if audioFilter != .all, !selected.isEmpty {
                    Button { selected = [:]; selectingAll = nil } label: {
                        Label(ui.text("Clear selection", "Снять выбор"), systemImage: "xmark.circle")
                    }.labelStyle(.iconOnly)
                    .help(ui.text("Clear selection on all pages", "Снять выбор на всех страницах"))
                }
                Button(ui.text("Assign speaker…", "Назначить говорящего…")) { assigning = true }
                    .disabled(selectedLanguage == nil || saving)
                Button(ui.text("Mark as unknown", "Отметить как неизвестного")) { assign(nil, to: Array(selected.keys)) }
                    .disabled(!selected.values.contains(where: { $0.characterID != nil }) || saving)
                Button(audioFilter == .withAudio ? ui.text("Delete history entries…", "Удалить записи истории…")
                       : ui.text("Delete selected…", "Удалить выбранные…"), role: .destructive) {
                    if let sessionID { confirm(.entries(session: sessionID, ids: Set(selected.keys))) }
                }.disabled(selected.isEmpty || saving)
                Spacer()
                DialoguePagination(ui: ui, page: $page, hasMore: more)
            }
        }
        .onChange(of: search) { resetRows() }
        .onChange(of: audioFilter) { resetRows() }
        .onChange(of: speakerFilter) { resetRows() }
        .onChange(of: sessionID) {
            speakerFilter = nil
            sessionSpeakers = []
            resetRows()
        }
        .onChange(of: page) {
            rows = []
            if audioFilter == .all { selected = [:] }
        }
        .task(id: [sessionPage, reader.dialogueRevision]) { await loadSessions() }
        .task(id: DialogueHistorySpeakerQuery(session: sessionID, revision: reader.dialogueRevision)) {
            await loadSpeakers(in: sessionID)
        }
        .task(id: filteredSession) { await checkRecordings(in: filteredSession) }
        .task(id: query) { await load(query) }
        .alert(removalTitle, isPresented: $confirmingRemoval, presenting: removal) { target in
            Button(ui.text("Cancel", "Отмена"), role: .cancel) {}
            Button(ui.text("Delete", "Удалить"), role: .destructive) { remove(target) }
        } message: { target in
            switch target {
            case .entries(_, let ids):
                Text(ui.text("Selected entries will be deleted from this session (\(ids.count)). Catalogue lines are kept.",
                             "Из этого сеанса будут удалены выбранные записи (\(ids.count)). Реплики в каталоге сохранятся."))
            case .session:
                Text(ui.text("Every entry in this session will be deleted, including entries outside the current search. Catalogue lines are kept.",
                             "Будут удалены все записи этого сеанса, включая скрытые поиском. Реплики в каталоге сохранятся."))
            }
        }
        .sheet(isPresented: $assigning) {
            if let language = selectedLanguage {
                DialogueAssignmentView(reader: reader, profileID: profileID,
                                       assignment: .appearances(Array(selected.keys), language))
            }
        }
        .sheet(item: $trackRequest) { request in
            DialogueTrackBatchView(reader: reader, profileID: profileID, request: request) { tracks, operation in
                preparation.start(reader: reader, tracks: tracks, operation: operation, profileID: profileID)
                selected = [:]
            }
        }
    }

    private var removalTitle: String {
        if case .session = removal { return ui.text("Delete this session?", "Удалить этот сеанс?") }
        return ui.text("Delete selected entries?", "Удалить выбранные записи?")
    }

    private func confirm(_ target: DialogueHistoryRemoval) {
        removal = target
        confirmingRemoval = true
    }

    private func remove(_ target: DialogueHistoryRemoval) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await reader.removeHistory(target, profileID: profileID)
                selected = [:]
            } catch { self.error = dialogueError(error, ui: ui) }
        }
    }

    private func speakerName(_ row: DialogueOccurrence) -> String {
        speakerLabel((row.characterID.map(DialogueHistorySpeaker.character) ?? .unknown, row.rawSpeaker))
    }

    private func speakerLabel(_ option: (speaker: DialogueHistorySpeaker, rawLabel: String?)) -> String {
        switch option.speaker {
        case .character(let id): return roster[id]?.label ?? option.rawLabel ?? id
        case .unknown: return ui.text("Unknown speaker", "Говорящий неизвестен")
        }
    }

    private func audioStatus(_ event: DialogueOccurrence) -> some View {
        let label: String
        let icon: String
        if let audioByPhrase {
            let count = audioByPhrase[event.phraseID]?.count ?? 0
            label = count == 0 ? ui.text("No audio", "Нет аудио") : ui.text("Audio · \(count)", "Аудио · \(count)")
            icon = count == 0 ? "speaker.slash" : "waveform"
        } else if audioError.isEmpty {
            label = ui.text("Checking audio…", "Проверка аудио…")
            icon = "clock"
        } else {
            label = ui.text("Audio unavailable", "Аудио недоступно")
            icon = "exclamationmark.circle"
        }
        return Label(label, systemImage: icon)
            .font(.caption).foregroundStyle(.secondary).fixedSize()
            .accessibilityIdentifier("history-audio-" + event.id.uuidString)
    }

    private func detail(_ event: DialogueOccurrence) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(speakerName(event) + " · " + event.language.rawValue.uppercased()).font(.headline)
            Text(ui.text("Final text", "Итоговый текст")).font(.subheadline.bold())
            Text(event.finalText).textSelection(.enabled)
            Divider()
            if let audioByPhrase {
                DialogueTrackView(reader: reader, profileID: profileID, phrase: event.audioPhrase,
                                  tracks: audioByPhrase[event.phraseID] ?? [], preparing: preparation.progress != nil)
                    .id(event.id)
                    .disabled(saving || loadedAudioRevision != reader.dialogueRevision)
                Divider()
            }
            Text(ui.text("Original OCR", "Исходный текст OCR")).font(.subheadline.bold())
            Text(event.rawCaption ?? event.rawText).textSelection(.enabled)
            if let rawSpeaker = event.rawSpeaker {
                Text(ui.text("Speaker label · ", "Подпись · ") + rawSpeaker).font(.caption).textSelection(.enabled)
            }
            if event.characterID == nil, !event.suggestions.isEmpty {
                Divider()
                Text(ui.text("Suggested speakers", "Возможные говорящие")).font(.subheadline.bold())
                ForEach(event.suggestions, id: \.self) { id in
                    let label = roster[id]?.label ?? id
                    Button(ui.text("Assign ", "Назначить · ") + label) { assign(id, to: [event.id]) }
                        .disabled(saving)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resetRows() {
        page = 0
        rows = []
        selected = [:]
        selectingAll = nil
    }

    private func selectAllMatching() {
        let filter = audioFilter
        guard let session = sessionID, filter != .all, query.ready else { return }
        let token = UUID()
        selectingAll = token
        let text = search
        let speaker = speakerFilter
        Task {
            defer { if selectingAll == token { selectingAll = nil } }
            do {
                let store = try reader.dialogueStore(for: profileID)
                while selectingAll == token {
                    let revision = reader.dialogueRevision
                    let matches = try await Task.detached(priority: .userInitiated) {
                        let entries = try store.historySelection(sessionID: session, search: text, audio: filter, speaker: speaker)
                        return Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
                    }.value
                    guard selectingAll == token, reader.activeGame.id == profileID, sessionID == session,
                          audioFilter == filter, search == text, speakerFilter == speaker else { return }
                    if revision == reader.dialogueRevision { selected = matches; return }
                }
            } catch {
                if selectingAll == token { self.error = dialogueError(error, ui: ui) }
            }
        }
    }

    private func checkRecordings(in session: UUID?) async {
        checkedSession = nil
        checkError = ""
        guard let session else { return }
        do {
            try await reader.reconcileHistoryAudio(session: session, profileID: profileID)
            try Task.checkCancellation()
            checkedSession = session
        } catch {
            if !Task.isCancelled { checkError = dialogueError(error, ui: ui) }
        }
    }

    private func loadSessions() async {
        do {
            let store = try reader.dialogueStore(for: profileID)
            let offset = sessionPage * 40
            let result = try await Task.detached(priority: .userInitiated) {
                try store.sessions(limit: 41, offset: offset)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == profileID else { return }
            if result.isEmpty, sessionPage > 0 { sessionPage -= 1; return }
            sessions = Array(result.prefix(40))
            moreSessions = result.count > 40
            if !sessions.contains(where: { $0.id == sessionID }) { sessionID = sessions.first?.id }
            sessionError = ""
        } catch {
            if !Task.isCancelled { sessionError = dialogueError(error, ui: ui) }
        }
    }

    private func loadSpeakers(in session: UUID?) async {
        speakerError = ""
        guard let session else { return }
        do {
            let store = try reader.dialogueStore(for: profileID)
            let speakers = try await Task.detached(priority: .userInitiated) {
                try store.historySpeakers(sessionID: session)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == profileID, sessionID == session else { return }
            if let speakerFilter, !speakers.contains(where: { $0.speaker == speakerFilter }) {
                self.speakerFilter = nil
            }
            sessionSpeakers = speakers
        } catch {
            if !Task.isCancelled { speakerError = dialogueError(error, ui: ui) }
        }
    }

    private func load(_ query: DialogueHistoryQuery) async {
        guard let session = query.session else { rows = []; more = false; loading = false; return }
        loading = true
        guard query.ready else { rows = []; selected = [:]; more = false; return }
        do {
            if !query.search.isEmpty { try await Task.sleep(for: .milliseconds(150)) }
            let store = try reader.dialogueStore(for: profileID)
            let refreshSelection = query.audio != .all && !selected.isEmpty && loadedAudioRevision != query.revision
            let (result, eligible) = try await Task.detached(priority: .userInitiated) {
                let page = try store.history(sessionID: session, search: query.search, audio: query.audio,
                                             speaker: query.speaker, limit: 51, offset: 50 * query.page)
                let eligible = refreshSelection ? try store.historySelection(sessionID: session, search: query.search,
                                                                             audio: query.audio, speaker: query.speaker) : nil
                return (page, eligible)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == profileID else { return }
            if result.isEmpty, page > 0 { page -= 1; return }
            let visible = Array(result.prefix(50))
            if rows.map(\.id) != visible.map(\.id) { audioByPhrase = nil }
            rows = visible
            if let eligible {
                selected = Dictionary(uniqueKeysWithValues: eligible.compactMap { entry in
                    selected[entry.id] == nil ? nil : (entry.id, entry)
                })
            } else if query.audio == .all {
                selected = Dictionary(uniqueKeysWithValues: visible.compactMap { row in
                    selected[row.id] == nil ? nil : (row.id, row.recordingEntry)
                })
            }
            more = result.count > 50
            error = ""
            audioError = ""
            do {
                var seen = Set<Int64>()
                let phrases = visible.filter { seen.insert($0.phraseID).inserted }.map(\.audioPhrase)
                let tracks = try await reader.cachedAudio(for: phrases, profileID: profileID)
                try Task.checkCancellation()
                guard reader.activeGame.id == profileID else { return }
                audioByPhrase = tracks
                loadedAudioRevision = query.revision
            } catch {
                guard !Task.isCancelled, reader.activeGame.id == profileID else { return }
                audioByPhrase = nil
                audioError = ui.text("Couldn’t load recordings. ", "Не удалось загрузить аудиодорожки. ")
                    + dialogueError(error, ui: ui)
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = dialogueError(error, ui: ui)
            rows = []
            selected = [:]
            more = false
        }
        loading = false
    }

    private func assign(_ id: String?, to ids: [UUID]) {
        guard !saving, !ids.isEmpty, reader.activeGame.id == profileID else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let store = try reader.dialogueStore(for: profileID)
                try await Task.detached(priority: .userInitiated) {
                    try store.assign(occurrenceIDs: ids, characterID: id)
                }.value
                reader.dialogueLibraryDidChange(profileID: profileID)
            } catch { self.error = dialogueError(error, ui: ui) }
        }
    }
}
