import SwiftUI
import UniformTypeIdentifiers

private struct TrackEditorSelection: Identifiable {
    let id = UUID()
    let track: DialogueCachedTrack?
}

struct DialogueTrackView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    let phrase: DialoguePhrase
    let tracks: [DialogueCachedTrack]
    let preparing: Bool

    @State private var editing: TrackEditorSelection?
    @State private var deleting: DialogueCachedTrack?
    @State private var exporting = false
    @State private var importing = false
    @State private var removing = false
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        let busy = reader.isBusy || reader.isPreparingCapture || preparing
        let general = tracks.filter { !$0.isSceneRecording }, scenes = tracks.filter(\.isSceneRecording)
        let imported = general.first(where: \.isImported)
        VStack(alignment: .leading, spacing: 8) {
            Text(ui.text("Cached audio", "Аудиодорожки")).font(.subheadline.bold())
            if tracks.isEmpty {
                Text(ui.text("No audio for this line yet.", "Эта реплика ещё не озвучена."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if tracks.allSatisfy(\.isImported) {
                    Button(ui.text("Generate audio…", "Создать озвучку…")) { editing = TrackEditorSelection(track: nil) }
                }
                if general.count <= 1 || imported != nil {
                    fileButton(replacing: imported ?? general.first)
                }
            }.disabled(busy)
            Group {
                ForEach(general, id: \.routeKey) { row($0, busy: busy, replaceable: general.count > 1 && imported == nil) }
                if !scenes.isEmpty {
                    DisclosureGroup(ui.text("Scene recordings: \(scenes.count)", "Записи для сцен: \(scenes.count)")) {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(scenes, id: \.routeKey) { row($0, busy: busy, replaceable: true) }
                        }
                    }.font(.callout).accessibilityIdentifier("scene-recordings")
                }
            }
            if removing || importing || exporting { ProgressView().controlSize(.small) }
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            if let playbackError = reader.cachedPlaybackError {
                Text(playbackError.localized(in: ui)).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .disabled(removing || importing || exporting)
        .alert(ui.text("Delete this track?", "Удалить эту дорожку?"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { track in
            Button(ui.text("Cancel", "Отмена"), role: .cancel) {}
            Button(ui.text("Delete track", "Удалить дорожку"), role: .destructive) { remove(track) }
        } message: { track in
            if let name = track.importedFilename {
                Text(ui.text("Remove the imported recording “\(name)” from this profile? The original file will be kept.",
                             "Удалить загруженную запись «\(name)» из профиля? Исходный файл останется на месте."))
            } else {
                Text(ui.text("Delete the recording of “\(track.spokenText)” in \(track.speaker.title)? This removes the track from the catalogue and all appearances of the line.",
                         "Удалить запись реплики «\(track.spokenText)» голосом \(track.speaker.title)? Дорожка будет удалена из каталога и всех появлений этой реплики."))
            }
        }
        .sheet(item: $editing) { target in
            DialogueTrackEditor(reader: reader, profileID: profileID, phrase: phrase,
                                track: target.track, preparing: preparing)
        }
        .onDisappear { reader.stopCachedAudio() }
    }

    private func row(_ track: DialogueCachedTrack, busy: Bool, replaceable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = track.importedFilename {
                Text(ui.text("Imported · ", "Из файла · ") + name).font(.callout)
                Text(usage(track))
                    .font(.caption).foregroundStyle(.secondary)
            } else { Text(track.speaker.title).font(.callout) }
            if track.spokenText.split(whereSeparator: \.isWhitespace) != phrase.text.split(whereSeparator: \.isWhitespace) {
                Text(ui.text("Recorded text · ", "Текст записи · ") + track.spokenText)
                    .font(.caption).textSelection(.enabled)
            }
            if track.originalSpeakerID != track.speaker.rawValue {
                let original = (reader.availableSpeakers(for: phrase.language) + SubtitleSpeaker.allCases).first { $0.rawValue == track.originalSpeakerID }
                Text(ui.text("Original voice · ", "Исходный голос · ") + (original?.title ?? track.originalSpeakerID))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let previous = track.previousDialogue, !previous.isEmpty {
                Text(ui.text("After “\(previous)”", "После «\(previous)»"))
                    .lineLimit(2).font(.caption).foregroundStyle(.secondary).help(previous)
            }
            if track.compactPauses {
                Text(ui.text("Short pauses", "Короткие паузы")).font(.caption).foregroundStyle(.secondary)
            }
            if replaceable { fileButton(replacing: track).disabled(busy) }
            HStack(spacing: 8) {
                let playing = reader.playingTrackKey == track.key
                let play = playing ? ui.text("Stop track", "Остановить дорожку")
                                   : ui.text("Play track", "Воспроизвести дорожку")
                Button {
                    if playing { reader.stopCachedAudio() }
                    else {
                        do {
                            error = ""
                            try reader.playCachedAudio(track, profileID: profileID, phrase: phrase)
                        } catch { self.error = dialogueError(error, ui: ui) }
                    }
                } label: { Label(play, systemImage: playing ? "stop.fill" : "play.fill") }
                    .labelStyle(.iconOnly).accessibilityLabel(play).help(play)
                    .disabled(!playing && busy)
                let exportTitle = ui.text("Export WAV…", "Экспорт в WAV…")
                Button { export(track) } label: { Label(exportTitle, systemImage: "square.and.arrow.up") }
                    .labelStyle(.iconOnly).accessibilityLabel(exportTitle).help(exportTitle)
                    .accessibilityIdentifier("export-track-" + track.key)
                if !track.isImported {
                    Button(ui.text("Regenerate…", "Пересоздать…")) { editing = TrackEditorSelection(track: track) }
                }
                let remove = ui.text("Delete track…", "Удалить дорожку…")
                Button(role: .destructive) { deleting = track } label: {
                    Label(remove, systemImage: "trash")
                }.labelStyle(.iconOnly).accessibilityLabel(remove).help(remove)
                    .accessibilityIdentifier("delete-track-" + track.key)
                    .disabled(busy)
            }.controlSize(.small)
        }
    }

    private func usage(_ track: DialogueCachedTrack) -> String {
        guard track.isSceneRecording else {
            return tracks.contains(where: \.isSceneRecording)
                ? ui.text("Used when the scene is unknown or has no recording.", "Используется, если сцена неизвестна или для неё нет записи.")
                : ui.text("Used when the reader encounters this full line.", "Используется при чтении этой реплики целиком.")
        }
        let scene = phrase.sources.lazy.compactMap { DialogueScene.name(ofRow: $0.rowID) }
            .first { DialogueScene.route(for: $0) == track.routeKey }
        return scene.map { ui.text("Used in scene \($0).", "Используется в сцене \($0).") }
            ?? ui.text("Used in one of the scenes with this line.", "Используется в одной из сцен с этой репликой.")
    }

    private func export(_ track: DialogueCachedTrack) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = DialogueAudioExport.filename(for: track)
        panel.canCreateDirectories = true
        exporting = true
        error = ""
        Task {
            defer { exporting = false }
            guard await panel.begin() == .OK, let destination = panel.url else { return }
            do { try await reader.exportAudio(track, profileID: profileID, to: destination) }
            catch { self.error = dialogueError(error, ui: ui) }
        }
    }

    private func fileButton(replacing old: DialogueCachedTrack?) -> some View {
        let title = old == nil ? ui.text("Import audio file…", "Загрузить аудиофайл…")
            : ui.text("Replace track with file…", "Заменить дорожку файлом…")
        return Button { chooseFile(replacing: old) } label: {
            Label(old == nil ? ui.text("Import…", "Загрузить…") : ui.text("Replace…", "Заменить…"),
                  systemImage: old == nil ? "plus" : "arrow.triangle.2.circlepath")
        }
        .accessibilityLabel(title).help(title)
    }

    private func chooseFile(replacing old: DialogueCachedTrack?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .aiff, .mp3, .mpeg4Audio]
        panel.prompt = old == nil ? ui.text("Import", "Загрузить") : ui.text("Replace", "Заменить")
        if let old {
            let name = old.importedFilename ?? old.speaker.title
            panel.message = ui.text("Replace “\(name)” with a recording for the full line “\(phrase.text)”.",
                                    "Заменить «\(name)» записью для всей реплики «\(phrase.text)».")
        } else {
            panel.message = ui.text("Choose a recording for “\(phrase.text)”.", "Выбери запись для реплики «\(phrase.text)».")
        }
        importing = true
        error = ""
        Task {
            defer { importing = false }
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do { try await reader.importAudio(from: url, for: phrase, replacing: old, profileID: profileID) }
            catch { self.error = dialogueError(error, ui: ui) }
        }
    }

    private func remove(_ track: DialogueCachedTrack) {
        guard !removing else { return }
        removing = true
        error = ""
        Task {
            defer { removing = false }
            do { try await reader.deleteCachedAudio(track, profileID: profileID) }
            catch { self.error = dialogueError(error, ui: ui) }
        }
    }
}

private struct DialogueTrackEditor: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    let phrase: DialoguePhrase
    let track: DialogueCachedTrack?
    let preparing: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var speaker: SubtitleSpeaker?
    @State private var tuning: VoiceTuning
    @State private var previewID = UUID()
    @State private var generation: Task<Void, Never>?
    @State private var stopping = false
    @State private var cancelled = false
    @State private var error = ""

    private var ui: AppLanguage { reader.interfaceLanguage }

    init(reader: Reader, profileID: UUID, phrase: DialoguePhrase, track: DialogueCachedTrack?, preparing: Bool) {
        self.reader = reader
        self.profileID = profileID
        self.phrase = phrase
        self.track = track
        self.preparing = preparing
        let voices = reader.availableSpeakers(for: phrase.language)
        let initial = track.map { track in
            voices.first { $0.rawValue == track.speaker.rawValue && $0.backend == track.speaker.backend } ?? track.speaker
        } ?? reader.defaultTrackSpeaker(for: phrase, available: voices)
        _speaker = State(initialValue: initial)
        _tuning = State(initialValue: track?.tuning ?? initial.map { reader.trackTuning(for: $0, phrase: phrase) } ?? VoiceTuning())
    }

    var body: some View {
        let voices = reader.availableSpeakers(for: phrase.language)
        let installed = speaker.map(voices.contains) ?? false
        let busy = reader.isRunning || reader.isBusy || reader.isPreparingCapture || preparing
        let canUseTrack = installed && tuning.isValid && !busy && reader.activeGame.id == profileID
        let preview = reader.voiceAudition.flatMap { $0.id == previewID ? $0 : nil }
        let playing = preview != nil && preview?.error == nil
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Text(ui.text("Track settings", "Настройки дорожки")).font(.title2.bold())
                InfoPopoverButton(title: ui.text("About track settings", "О настройках дорожки"),
                                  paragraphs: [ui.text("These controls apply to this recording. Generating it keeps the profile and character voice settings unchanged.",
                                                       "Эти настройки действуют для этой дорожки. Создание записи сохранит настройки голосов профиля и персонажа без изменений.")])
            }
            ScrollView {
                Text(track?.spokenText ?? phrase.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.frame(height: 52)
            VStack(alignment: .leading, spacing: 12) {
                Picker(ui.text("Model and voice", "Модель и голос"), selection: $speaker) {
                    if let speaker, !installed {
                        Text(speaker.title + ui.text(" (unavailable)", " (недоступен)")).tag(Optional(speaker))
                    } else if speaker == nil {
                        Text(ui.text("Choose a voice", "Выбери голос")).tag(nil as SubtitleSpeaker?)
                    }
                    ForEach(MacSystemVoices.menuChoices(voices, keeping: speaker?.rawValue), id: \.self) { Text($0.title).tag(Optional($0)) }
                }.disabled(voices.isEmpty)
                if let speaker {
                    VoiceTuningControls(ui: ui, speaker: speaker, line: track?.spokenText ?? phrase.text, tuning: $tuning)
                    let profileTuning = reader.activeGame.tuning(for: speaker)
                    Button(ui.text("Use profile settings", "Взять настройки профиля")) { tuning = profileTuning }
                        .disabled(tuning == profileTuning)
                }
            }.disabled(generation != nil)
            if !installed {
                Text(voices.isEmpty
                     ? ui.text("Install a voice for this line’s language to generate audio.",
                               "Для создания озвучки установи голос для языка этой реплики.")
                     : ui.text("Choose an installed voice to generate audio.",
                               "Для создания озвучки выбери установленный голос."))
                    .font(.callout).foregroundStyle(.secondary)
            } else if busy {
                Text(ui.text("Finish reading or preparing audio before previewing or generating this track.",
                             "Заверши чтение или подготовку озвучки, чтобы прослушать или создать дорожку."))
                    .font(.callout).foregroundStyle(.secondary)
            } else if !error.isEmpty {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            } else if let previewError = preview?.error {
                Text(previewError.localized(in: ui)).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            } else {
                VoiceStartupLabel(activity: !stopping && (generation != nil || playing) ? reader.voiceStartup : nil, language: ui,
                                  fallback: stopping ? ui.text("Stopping…", "Остановка…")
                                      : generation != nil ? ui.text("Generating…", "Создание…")
                                      : playing ? ui.text("Playing preview", "Прослушивание")
                                      : cancelled ? ui.text("Generation cancelled.", "Создание отменено.") : nil,
                                  symbol: playing ? "speaker.wave.2" : "checkmark.circle", waiting: generation != nil)
            }
            HStack {
                if generation != nil {
                    Spacer()
                    Button(ui.text("Cancel generation", "Отменить создание")) {
                        stopping = true
                        generation?.cancel()
                    }.disabled(stopping)
                } else {
                    if playing {
                        Button(ui.text("Stop preview", "Остановить прослушивание")) { reader.stopVoiceAudition(previewID) }
                    } else {
                        Button {
                            guard let speaker else { return }
                            error = ""
                            do {
                                try reader.auditionTrack(for: phrase, replacing: track, speaker: speaker,
                                                        tuning: tuning, profileID: profileID, id: previewID)
                            } catch { self.error = dialogueError(error, ui: ui) }
                        } label: {
                            Label(ui.text("Preview", "Прослушать"), systemImage: "play.fill")
                        }.disabled(!canUseTrack)
                    }
                    Spacer()
                    Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(track == nil ? ui.text("Generate track", "Создать дорожку")
                                        : ui.text("Regenerate track", "Пересоздать дорожку")) {
                        if let speaker { generate(speaker) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canUseTrack)
                }
            }
        }
        .padding(20).frame(width: 460)
        .interactiveDismissDisabled(generation != nil)
        .onChange(of: speaker) { reader.stopVoiceAudition(previewID) }
        .onChange(of: tuning) { reader.stopVoiceAudition(previewID) }
        .onDisappear {
            reader.stopVoiceAudition(previewID)
            generation?.cancel()
        }
    }

    private func generate(_ speaker: SubtitleSpeaker) {
        guard generation == nil else { return }
        error = ""
        cancelled = false
        stopping = false
        var settings = tuning
        settings.normalizeDirection(for: speaker.backend)
        generation = Task {
            defer { generation = nil; stopping = false }
            do {
                try await reader.generateCachedAudio(for: phrase, replacing: track, speaker: speaker,
                                                     tuning: settings, profileID: profileID)
                dismiss()
            } catch {
                if Task.isCancelled || error is CancellationError { cancelled = true }
                else { self.error = dialogueError(error, ui: ui) }
            }
        }
    }
}
