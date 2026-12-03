import SwiftUI

struct DialogueTrackRequest: Identifiable {
    enum Action { case regenerate, delete }
    let id = UUID()
    let action: Action
    let selection: DialogueTrackSelection
}

struct MissingRecordingControls: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    let languages: Set<AppLanguage>
    let canRecord: Bool
    let record: (VoiceBackend?) -> Void
    @State private var support: [VoiceBackend: Set<AppLanguage>] = [:]

    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        let model = reader.activeGame.missingRecordingModel
        let supported = model.map { support[$0] ?? [] } ?? support.values.reduce(into: Set<AppLanguage>()) { $0.formUnion($1) }
        let missing = languages.subtracting(supported)
        let choices = VoiceBackend.allCases.filter { backend in
            backend == model || support[backend].map { languages.isSubset(of: $0) } == true
        }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Picker(ui.text("Model", "Модель"), selection: Binding(
                    get: { reader.activeGame.missingRecordingModel },
                    set: { reader.setMissingRecordingModel($0, profileID: profileID) }
                )) {
                    Text(ui.text("Auto", "Авто")).tag(nil as VoiceBackend?)
                    ForEach(choices, id: \.self) { backend in
                        Text(backend.title).tag(Optional(backend))
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("missing-recording-model")
                Button(ui.text("Record selected", "Озвучить выбранные")) { record(model) }
                    .disabled(!canRecord || !missing.isEmpty)
            }
            if !missing.isEmpty {
                if let model {
                    Text(Reader.unavailableRecordingVoice(model, languages: missing).localized(in: ui))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    let codes = missing.map { $0.rawValue.uppercased() }.sorted().joined(separator: ", ")
                    Text(ui.text("Install a voice for \(codes).", "Установи голос для \(codes)."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { refreshModels() }
        .onChange(of: reader.isChangingVoicePacks) { refreshModels() }
    }

    private func refreshModels() {
        support = Dictionary(grouping: reader.selectableSpeakers, by: \.backend)
            .mapValues { Set($0.map(\.language)) }
    }
}

struct DialogueTrackBatchView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    let request: DialogueTrackRequest
    let apply: ([DialogueTrackTarget], DialogueTrackOperation) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var targets: [DialogueTrackTarget] = []
    @State private var checked: Set<DialogueTrackTarget.ID> = []
    @State private var model: VoiceBackend?
    @State private var available: [SubtitleSpeaker] = []
    @State private var loading = true
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var deleting: Bool { request.action == .delete }
    private var chosen: [DialogueTrackTarget] { targets.filter { checked.contains($0.id) } }

    var body: some View {
        let selected = chosen
        let unsupported = Set(selected.map(\.phrase.language)).filter { language in
            !available.contains { $0.backend == model && $0.language == language }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text(deleting ? ui.text("Delete tracks", "Удалить дорожки") : ui.text("Regenerate tracks", "Пересоздать дорожки"))
                .font(.title2.bold())
            Text(deleting
                 ? ui.text("The checked recordings will be removed from the catalogue and every appearance of these lines. Their text and session history are kept.",
                           "Отмеченные дорожки будут удалены из каталога и всех появлений этих реплик. Текст и история сеансов сохранятся.")
                 : ui.text("The catalogue and every appearance use the updated tracks. Each track keeps its language, pitch, speed and volume.",
                           "Обновлённые дорожки будут звучать в каталоге и во всех появлениях этих реплик. Язык, высота, темп и громкость каждой дорожки сохранятся."))
                .font(.callout).foregroundStyle(.secondary)
            if !deleting {
                Picker(ui.text("Model", "Модель"), selection: $model) {
                    Text(ui.text("Choose a model", "Выберите модель")).tag(nil as VoiceBackend?)
                    ForEach(VoiceBackend.allCases.filter { backend in available.contains { $0.backend == backend } }, id: \.self) {
                        Text($0.title).tag(Optional($0))
                    }
                }
                if model != nil, !unsupported.isEmpty {
                    let languages = unsupported.map { $0.rawValue.uppercased() }.sorted().joined(separator: ", ")
                    Text(ui.text("No installed voice for \(languages) in this model.", "У этой модели нет установленного голоса для \(languages)."))
                        .font(.callout)
                } else if !loading && available.isEmpty {
                    Text(ui.text("Install a voice for the subtitle language.", "Установи голос для языка субтитров.")).font(.callout)
                }
            }
            if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if targets.isEmpty {
                DialogueEmptyView(text: error.isEmpty ? ui.text("No recordings available", "Нет доступных дорожек") : error)
            } else {
                List(targets) { target in
                    Toggle(isOn: Binding(get: { checked.contains(target.id) }, set: { on in
                        if on { checked.insert(target.id) } else { checked.remove(target.id) }
                    })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(target.track.spokenText).lineLimit(2).help(target.phrase.text)
                            let voice = model.flatMap { target.voice(for: $0, available: available) }
                            Text((target.track.importedFilename ?? target.track.speaker.title) + (voice.map { " → " + $0.title } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                            if let previous = target.track.previousDialogue, !previous.isEmpty {
                                Text(ui.text("After “\(previous)”", "После «\(previous)»")).font(.caption).lineLimit(1)
                            }
                            if target.track.compactPauses {
                                Text(ui.text("Short pauses", "Короткие паузы")).font(.caption)
                            }
                        }
                    }.toggleStyle(.checkbox)
                    .accessibilityIdentifier("batch-track-\(target.phrase.id)-\(target.track.routeKey)")
                }
            }
            HStack {
                Text(ui.text("Selected tracks · \(checked.count)", "Выбрано дорожек · \(checked.count)")).monospacedDigit()
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                if deleting {
                    Button(ui.text("Delete tracks · \(checked.count)", "Удалить дорожки · \(checked.count)"), role: .destructive) {
                        apply(selected, .delete)
                        dismiss()
                    }.disabled(checked.isEmpty)
                } else {
                    Button(ui.text("Regenerate tracks · \(checked.count)", "Пересоздать дорожки · \(checked.count)")) {
                        if let model { apply(selected, .regenerate(model)); dismiss() }
                    }.keyboardShortcut(.defaultAction).disabled(checked.isEmpty || model == nil || !unsupported.isEmpty)
                }
            }.disabled(reader.activeGame.id != profileID)
        }
        .padding(18).frame(width: 560, height: 410)
        .task {
            do {
                let list = try await reader.trackTargets(request.selection, profileID: profileID).filter { deleting || !$0.track.isImported }
                try Task.checkCancellation()
                let languages = Set(list.map(\.phrase.language))
                if !deleting { available = languages.flatMap { reader.availableSpeakers(for: $0) } }
                targets = list
                checked = Set(list.map(\.id))
            } catch { if !Task.isCancelled { self.error = dialogueError(error, ui: ui) } }
            loading = false
        }
    }
}
