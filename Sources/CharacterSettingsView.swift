import SwiftUI

struct CharacterSettingsView: View {
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    @State private var language: AppLanguage = .russian
    @State private var status = GameCharacter.Status.pending
    @State private var addingGame = false
    @State private var newGame = ""
    @State private var search = ""
    @State private var mergeSource: GameCharacter?

    private var ui: AppLanguage { reader.interfaceLanguage }
    private func title(_ status: GameCharacter.Status) -> String {
        switch status {
        case .pending: ui.text("New", "Новые")
        case .approved: ui.text("Approved", "Одобренные")
        case .blocked: ui.text("Blocked", "Заблокированные")
        }
    }

    var body: some View {
        let library = reader.characters
        let voices = reader.availableSpeakers(for: language)
        let entries = (library.games[library.profile] ?? [:]).values.filter { $0.language == language }
        let visible = entries.filter {
            $0.status == status && (search.isEmpty || matchesName($0, search: search))
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(ui.text("Character voices", "Голоса персонажей")).font(.title2.bold())
                Spacer()
                Button(ui.text("Done", "Готово")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            HStack {
                Picker(ui.text("Game", "Игра"), selection: Binding(get: { library.profile }, set: reader.selectCharacterProfile)) {
                    ForEach(library.games.keys.sorted(), id: \.self) { Text($0).tag($0) }
                }
                .disabled(reader.isRunning || reader.isBusy)
                Button { addingGame = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(ui.text("Add game", "Добавить игру"))
                    .disabled(reader.isRunning || reader.isBusy)
                Spacer()
                Picker(ui.text("Subtitle language", "Язык субтитров"), selection: $language) {
                    Text("RU").tag(AppLanguage.russian)
                    Text("EN").tag(AppLanguage.english)
                }
                .pickerStyle(.segmented).fixedSize()
            }
            if library.profile == "GTA VI" {
                Toggle(ui.text("Prioritize character dialogue", "Приоритет реплик персонажей"), isOn: $reader.prioritizeCast)
                    .help(ui.text("When speech falls behind, keep foreground dialogue ahead of background voices.",
                                  "При отставании очередь отдаёт приоритет основным репликам."))
            }
            HStack(spacing: 12) {
                Slider(value: Binding(get: { reader.voiceSettings.backgroundVolume }, set: reader.setBackgroundVolume),
                       in: VoiceSettings.backgroundVolumeRange, step: 0.01) {
                    Text(ui.text("Background voice volume", "Громкость фоновых голосов"))
                }
                Text(reader.voiceSettings.backgroundVolume.formatted(.percent.locale(ui.locale)))
                    .monospacedDigit()
                    .frame(minWidth: 48, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            GroupBox(ui.text("Default voices", "Голоса по умолчанию")) {
                VStack(spacing: 8) {
                    ForEach(CharacterGender.allCases, id: \.self) { gender in
                        let selected = library.defaultVoice(gender, language: language, available: voices)
                        HStack {
                            Picker(gender == .male ? ui.text("Male", "Мужской") : ui.text("Female", "Женский"),
                                   selection: Binding(get: { selected?.rawValue ?? "" }, set: { value in
                                reader.setCharacterDefault(voices.first { $0.rawValue == value }, language: language, gender: gender)
                            })) {
                                if selected == nil { Text(ui.text("Reader voice", "Голос читалки")).tag("") }
                                ForEach(voices.filter { $0.characterGender == gender || $0.characterGender == nil }, id: \.self) {
                                    Text($0.title).tag($0.rawValue)
                                }
                            }
                            preview(selected ?? reader.selectedSpeaker(for: language))
                        }
                    }
                }.padding(6)
            }
            Picker(ui.text("Status", "Статус"), selection: $status) {
                ForEach(GameCharacter.Status.allCases, id: \.self) { state in
                    Text("\(title(state)) · \(entries.filter { $0.status == state }.count)").tag(state)
                }
            }.pickerStyle(.segmented).labelsHidden()
            TextField(ui.text("Find a name", "Найти имя"), text: $search)
                .textFieldStyle(.roundedBorder)
            if visible.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "person.2").font(.title2)
                    Text(emptyMessage)
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(visible) { entry in
                            characterRow(entry, voices: voices, canMerge: entries.count > 1)
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(22).frame(width: 610, height: 515)
        .onAppear {
            let seen = Set((library.games[library.profile] ?? [:]).values.map(\.language))
            language = reader.queue.lastCompleted?.language ?? (seen.count == 1 ? seen.first : nil) ?? reader.interfaceLanguage
        }
        .alert(ui.text("Add game", "Добавить игру"), isPresented: $addingGame) {
            TextField(ui.text("Game name", "Название игры"), text: $newGame)
            Button(ui.text("Cancel", "Отмена"), role: .cancel) { newGame = "" }
            Button(ui.text("Add", "Добавить")) {
                reader.selectCharacterProfile(newGame)
                newGame = ""
            }.disabled(newGame.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .sheet(item: $mergeSource) { source in
            CharacterMergeView(source: source, candidates: entries.filter { $0.id != source.id }, language: ui) { target in
                reader.mergeCharacter(source.id, into: target.id)
                status = target.status
                search = ""
            }
        }
    }

    private var emptyMessage: String {
        if !search.isEmpty { return ui.text("No matching names", "Совпадений нет") }
        switch status {
        case .pending: return ui.text("Names appear here as you play with speaker labels enabled.",
                                      "Включи имена в субтитрах игры. Здесь появятся встреченные персонажи.")
        case .approved: return ui.text("Approved characters appear here.", "Здесь появятся одобренные персонажи.")
        case .blocked: return ui.text("Blocked names appear here.", "Здесь появятся заблокированные имена.")
        }
    }

    @ViewBuilder private func characterRow(_ entry: GameCharacter, voices: [SubtitleSpeaker], canMerge: Bool) -> some View {
        let personal = voices.first { $0.rawValue == entry.voiceID }
        let gender = CharacterNames.infer(entry.label, profile: reader.characters.profile)
        let auto = gender.flatMap { reader.characters.defaultVoice($0, language: language, available: voices) }
            ?? reader.voiceSettings.speaker(for: language, available: voices)
        let playback = reader.characters.playback(for: entry)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.label).font(.headline)
                Spacer()
                Button(ui.text("Merge with…", "Объединить с…")) { mergeSource = entry }
                    .disabled(!canMerge)
                if entry.status == .pending {
                    Button(ui.text("Approve", "Одобрить")) { reader.setCharacterStatus(.approved, id: entry.id) }
                }
                if entry.status == .blocked {
                    Button(ui.text("Unblock", "Разблокировать")) { reader.setCharacterStatus(.pending, id: entry.id) }
                } else {
                    Button(ui.text("Block", "Заблокировать")) { reader.setCharacterStatus(.blocked, id: entry.id) }
                }
            }
            if let aliases = entry.aliases, !aliases.isEmpty {
                Text(ui.text("Also recognized as ", "Также распознаётся как ") + aliases.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(entry.example).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            if entry.status != .blocked {
                Picker(ui.text("Playback", "Озвучка"), selection: Binding(
                    get: { entry.playback ?? .automatic },
                    set: { reader.setCharacterPlayback($0, id: entry.id) }
                )) {
                    ForEach(GameCharacter.Playback.allCases, id: \.self) { mode in
                        let label = mode == .automatic && entry.playback == nil
                            ? "\(playbackTitle(.automatic)) · \(playbackTitle(playback))" : playbackTitle(mode)
                        Text(label).tag(mode)
                    }
                }
                HStack {
                    Picker(ui.text("Voice", "Голос"), selection: Binding(get: { entry.voiceID ?? "" }, set: { value in
                        reader.assignCharacterVoice(voices.first { $0.rawValue == value }, id: entry.id)
                    })) {
                        Text(ui.text("Auto", "Авто") + " · " + (auto?.title ?? ui.text("Unavailable", "Недоступен"))).tag("")
                        if let id = entry.voiceID, personal == nil {
                            Text(ui.text("Assigned voice unavailable", "Назначенный голос недоступен")).tag(id)
                        }
                        ForEach(voices, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                    preview(playback == .muted ? nil : personal ?? auto, sample: entry.example,
                            background: playback == .background)
                }
            }
        }
    }

    private func playbackTitle(_ playback: GameCharacter.Playback) -> String {
        switch playback {
        case .automatic: ui.text("Auto", "Авто")
        case .foreground: ui.text("Foreground", "Основная речь")
        case .background: ui.text("Background", "На заднем плане")
        case .muted: ui.text("Muted", "Не озвучивать")
        }
    }

    private func preview(_ speaker: SubtitleSpeaker?, sample: String? = nil, background: Bool = false) -> some View {
        Button {
            if let speaker { reader.previewVoice(language, speaker: speaker, sample: sample, background: background) }
        } label: { Image(systemName: "speaker.wave.2") }
        .disabled(speaker == nil || reader.isRunning || reader.isBusy || (background && !reader.backgroundSpeechEnabled))
        .help(ui.text("Listen", "Послушать"))
        .accessibilityLabel(ui.text("Listen", "Послушать"))
    }
}

private func matchesName(_ entry: GameCharacter, search: String) -> Bool {
    entry.label.localizedCaseInsensitiveContains(search)
        || (entry.aliases?.contains { $0.localizedCaseInsensitiveContains(search) } ?? false)
}

private struct CharacterMergeView: View {
    let source: GameCharacter
    let candidates: [GameCharacter]
    let language: AppLanguage
    let onMerge: (GameCharacter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selectedID: String?

    var body: some View {
        let visible = candidates.filter { search.isEmpty || matchesName($0, search: search) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        let target = visible.first { $0.id == selectedID }
        VStack(alignment: .leading, spacing: 12) {
            Text(language.text("Merge \(source.label) with…", "Объединить «\(source.label)» с…"))
                .font(.headline)
            Text(language.text("The selected character keeps their name, voice, and playback settings.",
                               "У выбранного персонажа сохранятся имя, голос и настройки озвучки."))
                .foregroundStyle(.secondary)
            TextField(language.text("Find a name", "Найти имя"), text: $search)
            List(visible, selection: $selectedID) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.label)
                    Text(entry.example).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .tag(entry.id)
            }
            HStack {
                Spacer()
                Button(language.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(language.text("Merge", "Объединить")) {
                    guard let target else { return }
                    onMerge(target)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(target == nil)
            }
        }
        .padding(20)
        .frame(width: 440, height: 360)
    }
}
