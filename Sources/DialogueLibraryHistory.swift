import SwiftUI

private struct DialogueHistoryQuery: Equatable {
    let session: UUID?
    let search: String
    let page: Int
    let revision: Int
}

struct DialogueHistoryView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    @State private var sessions: [DialogueSession] = []
    @State private var sessionID: UUID?
    @State private var sessionPage = 0
    @State private var moreSessions = false
    @State private var sessionError = ""
    @State private var search = ""
    @State private var rows: [DialogueOccurrence] = []
    @State private var selected: Set<UUID> = []
    @State private var page = 0
    @State private var more = false
    @State private var loading = true
    @State private var assigning = false
    @State private var saving = false
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var roster: [String: GameCharacter] { reader.characters.games[reader.characters.profile] ?? [:] }
    private var selectedRows: [DialogueOccurrence] { rows.filter { selected.contains($0.id) } }
    private var selectedLanguage: AppLanguage? {
        let languages = Set(selectedRows.map(\.language))
        return languages.count == 1 ? languages.first : nil
    }
    private var query: DialogueHistoryQuery {
        DialogueHistoryQuery(session: sessionID, search: search, page: page, revision: reader.dialogueRevision)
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
            }
            TextField(ui.text("Search this session", "Найти в этом сеансе"), text: $search)
                .textFieldStyle(.roundedBorder)
            HStack(alignment: .top, spacing: 12) {
                if rows.isEmpty {
                    DialogueEmptyView(text: loading ? ui.text("Loading…", "Загрузка…") :
                        (sessionID == nil ? ui.text("History appears when the game shows subtitles.", "История появится, когда в игре будут показаны субтитры.") :
                            ui.text("No appearances found", "Появления не найдены")))
                } else {
                    List(rows, id: \.id, selection: $selected) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(speakerName(event)).font(.callout.bold())
                                Text(event.date, format: .dateTime.hour().minute().second()).font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if event.corrected {
                                    Text(ui.text("Corrected from TSV", "Исправлено по TSV"))
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                                }
                            }
                            Text(event.finalText).lineLimit(3)
                        }.tag(event.id)
                    }
                    Divider()
                    ScrollView {
                        if selectedRows.count == 1, let row = selectedRows.first { detail(row) }
                        else {
                            Text(selected.isEmpty ? ui.text("Select an appearance to see the original OCR.", "Выберите появление, чтобы посмотреть исходный текст OCR.")
                                 : ui.text("Selected appearances · \(selected.count)", "Выбрано появлений · \(selected.count)"))
                                .foregroundStyle(.secondary)
                        }
                    }.frame(width: 225)
                }
            }.frame(maxHeight: .infinity)
            if !sessionError.isEmpty || !error.isEmpty {
                Text([sessionError, error].filter { !$0.isEmpty }.joined(separator: "\n")).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                Text(ui.text("Selected · \(selected.count)", "Выбрано · \(selected.count)")).foregroundStyle(.secondary)
                Button(ui.text("Assign speaker…", "Назначить говорящего…")) { assigning = true }
                    .disabled(selectedLanguage == nil || saving)
                Button(ui.text("Mark as unknown", "Отметить как неизвестного")) { assign(nil, to: Array(selected)) }
                    .disabled(!selectedRows.contains(where: { $0.characterID != nil }) || saving)
                if selected.count > 1, selectedLanguage == nil {
                    Text(ui.text("Choose lines in one language.", "Выберите реплики на одном языке."))
                        .font(.caption)
                }
                Spacer()
                DialoguePagination(ui: ui, page: $page, hasMore: more)
            }
        }
        .onChange(of: search) { resetRows() }
        .onChange(of: sessionID) { resetRows() }
        .onChange(of: page) { rows = []; selected = [] }
        .task(id: [sessionPage, reader.dialogueRevision]) { await loadSessions() }
        .task(id: query) { await load(query) }
        .sheet(isPresented: $assigning) {
            if let language = selectedLanguage {
                DialogueAssignmentView(reader: reader, profileID: profileID,
                                       assignment: .appearances(selectedRows.map(\.id), language))
            }
        }
    }

    private func speakerName(_ row: DialogueOccurrence) -> String {
        if let id = row.characterID { return roster[id]?.label ?? row.rawSpeaker ?? id }
        return ui.text("Unknown speaker", "Говорящий неизвестен")
    }

    private func detail(_ event: DialogueOccurrence) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(speakerName(event) + " · " + event.language.rawValue.uppercased()).font(.headline)
            Text(ui.text("Final text", "Итоговый текст")).font(.subheadline.bold())
            Text(event.finalText).textSelection(.enabled)
            Divider()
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
        selected = []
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

    private func load(_ query: DialogueHistoryQuery) async {
        guard let session = query.session else { rows = []; more = false; loading = false; return }
        loading = true
        do {
            if !query.search.isEmpty { try await Task.sleep(for: .milliseconds(150)) }
            let store = try reader.dialogueStore(for: profileID)
            let result = try await Task.detached(priority: .userInitiated) {
                try store.history(sessionID: session, search: query.search, limit: 51, offset: 50 * query.page)
            }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == profileID else { return }
            if result.isEmpty, page > 0 { page -= 1; return }
            rows = Array(result.prefix(50))
            selected.formIntersection(rows.map(\.id))
            more = result.count > 50
            error = ""
        } catch {
            guard !Task.isCancelled else { return }
            self.error = dialogueError(error, ui: ui)
            rows = []
            selected = []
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
