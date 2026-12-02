import SwiftUI

struct CharacterSettingsView: View {
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    @State private var status = GameCharacter.Status.pending
    @State private var showsSettings = false
    @State private var showsNewProfile = false
    @State private var newProfileName = ""
    @State private var filters = CharacterFilters()
    @State private var selectedIDs: Set<String> = []
    @State private var mergeSource: GameCharacter?

    private var language: AppLanguage { reader.interfaceLanguage }
    private var ui: AppLanguage { language }
    private func title(_ status: GameCharacter.Status) -> String {
        switch status {
        case .pending: ui.text("New", "Новые")
        case .approved: ui.text("Approved", "Одобренные")
        case .blocked: ui.text("Ignored names", "Игнорируемые имена")
        }
    }

    private var entries: [GameCharacter] {
        let library = reader.characters
        return (library.games[library.profile] ?? [:]).values.filter { $0.language == language }
    }

    private func visibleEntries(_ entries: [GameCharacter]) -> [GameCharacter] {
        let library = reader.characters
        return entries.filter { $0.status == status && filters.matches($0, library: library) }
    }

    var body: some View {
        let library = reader.characters
        let voices = reader.availableSpeakers(for: language)
        let entries = self.entries
        let visible = visibleEntries(entries).sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        let visibleIDs = Set(visible.map(\.id))

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(ui.text("Character voices", "Голоса персонажей")).font(.title2.bold())
                Spacer()
                Button { showsSettings = true } label: {
                    Label(ui.text("Settings", "Настройки"), systemImage: "slider.horizontal.3")
                }
                .disabled(reader.isPickingSource)
                Button(ui.text("Done", "Готово")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            HStack {
                profileControls
                Spacer()
                ReaderLanguagePicker(reader: reader)
            }
            Toggle(ui.text("Prioritize character dialogue", "Приоритет реплик персонажей"), isOn: $reader.prioritizeCast)
                .help(ui.text("When speech falls behind, keep foreground dialogue ahead of background voices.",
                              "При отставании очередь отдаёт приоритет основным репликам."))
            HStack(spacing: 14) {
                let title = ui.text("Background voice volume", "Громкость фоновых голосов")
                let volume = Binding(get: { reader.voiceSettings.backgroundVolume }, set: reader.setBackgroundVolume)
                Text(title).accessibilityHidden(true)
                Slider(value: volume, in: VoiceSettings.backgroundVolumeRange, step: 0.01) {
                    Text(title)
                }
                .labelsHidden()
                Text(reader.voiceSettings.backgroundVolume.formatted(.percent.locale(ui.locale)))
                    .monospacedDigit()
                    .frame(minWidth: 48, alignment: .trailing)
                    .accessibilityHidden(true)
                SliderResetButton(title: ui.text("Reset background volume", "Сбросить громкость фона"),
                                  value: volume, defaultValue: VoiceSettings.defaultBackgroundVolume)
            }
            GroupBox(ui.text("Default voices", "Голоса по умолчанию")) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(CharacterGender.allCases, id: \.self) { gender in
                        defaultVoiceRow(gender, library: library, voices: voices)
                    }
                }.padding(6)
            }
            Picker(ui.text("Status", "Статус"), selection: $status) {
                ForEach(GameCharacter.Status.allCases, id: \.self) { state in
                    Text("\(title(state)) · \(entries.filter { $0.status == state }.count)").tag(state)
                }
            }.pickerStyle(.segmented).labelsHidden()
            TextField(ui.text("Find a name or alias", "Найти имя или псевдоним"), text: $filters.search)
                .textFieldStyle(.roundedBorder)
            filterControls
            if status != .blocked {
                bulkPlaybackControls(visibleIDs: visibleIDs)
            }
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
        .padding(22)
        .frame(minWidth: 700, idealWidth: 740, maxWidth: .infinity,
               minHeight: 560, idealHeight: 775, maxHeight: .infinity)
        .onChange(of: reader.activeGame.id) { selectedIDs.removeAll() }
        .onChange(of: language) { selectedIDs.removeAll() }
        .onChange(of: visibleIDs) { selectedIDs.formIntersection(visibleIDs) }
        .alert(ui.text("New profile", "Новый профиль"), isPresented: $showsNewProfile) {
            TextField(ui.text("Profile name", "Название профиля"), text: $newProfileName)
            Button(ui.text("Cancel", "Отмена"), role: .cancel) {}
            Button(ui.text("Create", "Создать")) { reader.createGame(newProfileName) }
                .disabled(GameWorkspace.name(newProfileName).isEmpty)
        }
        .sheet(isPresented: $showsSettings) { GameProfileSettingsView(reader: reader) }
        .sheet(item: $mergeSource) { source in
            CharacterMergeView(source: source, candidates: entries.filter { $0.id != source.id }, language: ui) { target in
                reader.mergeCharacter(source.id, into: target.id)
                status = target.status
                filters = CharacterFilters()
            }
        }
    }

    private func bulkPlaybackControls(visibleIDs: Set<String>) -> some View {
        let count = selectedIDs.intersection(visibleIDs).count
        let profileID = reader.activeGame.id
        let selectionLanguage = language
        return HStack {
            Text(ui.text("\(count) selected", "Выбрано \(count)"))
                .foregroundStyle(.secondary)
            Menu(ui.text("Set playback", "Назначить озвучку")) {
                ForEach(GameCharacter.Playback.allCases, id: \.self) { mode in
                    Button(playbackTitle(mode)) {
                        guard reader.activeGame.id == profileID, language == selectionLanguage, status != .blocked else { return }
                        let ids = selectedIDs.intersection(visibleEntries(entries).map(\.id))
                        reader.setCharacterPlayback(mode, ids: ids)
                    }
                }
            }
            .fixedSize()
            .disabled(count == 0)
            InfoPopoverButton(
                title: ui.text("About group playback", "О групповой озвучке"),
                paragraphs: [
                    ui.text("Tick names, then choose a playback mode. Each character keeps their voice.",
                            "Отметьте имена и выберите режим озвучки. У каждого персонажа сохранится свой голос."),
                    ui.text("Auto uses the main volume. In NPC mode, the conversation partner and main GTA VI characters keep that volume. Other characters use the background volume.",
                            "«Авто» использует основную громкость. В режиме NPC собеседник и главные герои GTA VI сохраняют эту громкость. Остальные персонажи говорят с фоновой громкостью."),
                    ui.text("Foreground uses the main voice volume.",
                            "«Основная речь» использует основную громкость озвучки."),
                    ui.text("Background uses the background volume. At 0%, the reader skips these lines. In NPC mode, the current conversation partner always uses the main volume unless muted.",
                            "«Фон» использует громкость фоновых голосов. При 0% читалка пропускает эти реплики. В режиме NPC собеседник говорит с основной громкостью, если для него включена озвучка."),
                    ui.text("Muted skips the selected characters’ lines.",
                            "«Не озвучивать» пропускает реплики отмеченных персонажей.")
                ],
                width: 330
            )
        }
    }

    private var profileControls: some View {
        let profileTitle = ui.text("Profile", "Профиль")
        let addProfileTitle = ui.text("Add profile", "Добавить профиль")
        return HStack(spacing: 8) {
            Picker(profileTitle, selection: Binding(get: { reader.activeGame.id }, set: reader.selectGame)) {
                ForEach(reader.gameProfiles) { game in Text(game.name).tag(game.id) }
            }
            .help(profileTitle + " · " + reader.activeGame.name)
            Button {
                newProfileName = ""
                showsNewProfile = true
            } label: {
                Label(addProfileTitle, systemImage: "plus").labelStyle(.iconOnly)
            }
            .help(addProfileTitle)
            GameTransferMenu(reader: reader)
        }
        .disabled(reader.isPickingSource)
    }

    private func defaultVoiceRow(_ gender: CharacterGender, library: CharacterLibrary, voices: [SubtitleSpeaker]) -> some View {
        let title = genderTitle(gender)
        let storedID = library.defaultVoiceID(gender, language: language)
        let storedVoice = voices.first { $0.rawValue == storedID }
        let automatic = voices.first { $0.characterGender == gender }
        let automaticTitle = ui.text("Auto", "Авто") + " · " + (automatic?.title ?? ui.text("Reader voice", "Голос читалки"))
        let unavailableTitle = storedID.map { ui.text("Unavailable", "Недоступен") + " · " + $0 }
        let selectedTitle = storedVoice?.title ?? unavailableTitle ?? automaticTitle
        return GridRow {
            Text(title).accessibilityHidden(true)
            VoiceSelectionMenu(title: title, selectedTitle: selectedTitle,
                               selection: Binding(get: { storedID ?? "" }, set: { value in
                    reader.setCharacterDefault(voices.first { $0.rawValue == value }, language: language, gender: gender)
                })) {
                Text(automaticTitle).tag("")
                if let storedID, storedVoice == nil, let unavailableTitle {
                    Text(unavailableTitle).tag(storedID)
                }
                ForEach(voices.filter { $0.characterGender == gender || $0.characterGender == nil || $0.rawValue == storedID }, id: \.self) {
                    Text($0.title).tag($0.rawValue)
                }
            }
            preview(library.defaultVoice(gender, language: language, available: voices) ?? reader.selectedSpeaker(for: language))
        }
    }

    private var emptyMessage: String {
        if !filters.search.isEmpty || filters.gender != .all || filters.assignment != .all || filters.playback != nil { return ui.text("No matching names", "Совпадений нет") }
        switch status {
        case .pending: return ui.text("Names appear here as you play with speaker labels enabled.",
                                      "Включи имена в субтитрах игры. Здесь появятся встреченные персонажи.")
        case .approved: return ui.text("Approved characters appear here.", "Здесь появятся одобренные персонажи.")
        case .blocked: return ui.text("Ignored names appear here. Their lines use the reader voice.",
                                      "Здесь будут ошибочно распознанные имена. Их реплики читает обычный голос.")
        }
    }

    @ViewBuilder private func characterRow(_ entry: GameCharacter, voices: [SubtitleSpeaker], canMerge: Bool) -> some View {
        let personal = voices.first { $0.rawValue == entry.voiceID }
        let gender = reader.characters.effectiveGender(entry, in: reader.characters.profile)
        let auto = gender.flatMap { reader.characters.defaultVoice($0, language: language, available: voices) }
            ?? reader.voiceSettings.speaker(for: language, available: voices)
        let playback = reader.characters.playback(for: entry)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if entry.status == .blocked {
                    Text(entry.label).font(.headline)
                } else {
                    Toggle(isOn: Binding(get: { selectedIDs.contains(entry.id) }, set: { selected in
                        if selected { selectedIDs.insert(entry.id) } else { selectedIDs.remove(entry.id) }
                    })) {
                        Text(entry.label).font(.headline)
                    }.toggleStyle(.checkbox)
                }
                Menu {
                    let preset = reader.characters.recognitionPreset(for: reader.characters.profile)
                    let inferred = CharacterNames.infer(entry.label, profile: preset)
                    Button(ui.text("Use inferred gender", "Определять автоматически") + " · " + genderTitle(inferred)) {
                        reader.setCharacterGender(nil, id: entry.id)
                    }
                    ForEach(CharacterGender.allCases, id: \.self) { value in
                        Button(genderTitle(value)) { reader.setCharacterGender(value, id: entry.id) }
                    }
                } label: {
                    Text(genderTitle(gender) + (entry.gender == nil ? "" : ui.text(" · Manual", " · Вручную")))
                }
                .fixedSize()
                .accessibilityLabel(ui.text("Character gender", "Пол персонажа") + " · " + genderTitle(gender))
                Spacer()
                Button(ui.text("Merge with…", "Объединить с…")) { mergeSource = entry }
                    .disabled(!canMerge)
                if entry.status == .pending {
                    Button(ui.text("Approve", "Одобрить")) { reader.setCharacterStatus(.approved, id: entry.id) }
                }
                if entry.status == .blocked {
                    Button(ui.text("Restore name", "Вернуть имя")) { reader.setCharacterStatus(.pending, id: entry.id) }
                        .help(ui.text("Return this name to New.", "Вернуть имя в список «Новые»."))
                } else {
                    Button(ui.text("Ignore name", "Игнорировать имя")) { reader.setCharacterStatus(.blocked, id: entry.id) }
                        .help(ui.text("Use this for an incorrect name. Its lines will use the reader voice.",
                                      "Для ошибочных имён. Реплики будет читать обычный голос."))
                }
            }
            if let aliases = entry.aliases, !aliases.isEmpty {
                Text(ui.text("Also recognized as ", "Также распознаётся как ") + aliases.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !entry.example.isEmpty { Text(entry.example).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            if entry.status != .blocked {
                characterVoiceControls(entry, voices: voices, personal: personal, auto: auto, playback: playback)
            }
        }
    }

    private func characterVoiceControls(_ entry: GameCharacter, voices: [SubtitleSpeaker], personal: SubtitleSpeaker?,
                                        auto: SubtitleSpeaker?, playback: GameCharacter.Playback) -> some View {
        let playbackLabel = ui.text("Playback", "Озвучка")
        let voiceLabel = ui.text("Voice", "Голос")
        let autoVoice = ui.text("Auto", "Авто") + " · " + (auto?.title ?? ui.text("Unavailable", "Недоступен"))
        let unavailableVoice = entry.voiceID.map { ui.text("Unavailable", "Недоступен") + " · " + $0 }
        return VStack(alignment: .leading, spacing: 6) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text(playbackLabel).accessibilityHidden(true)
                    VoiceSelectionMenu(title: playbackLabel, selectedTitle: playbackTitle(entry.playback ?? .automatic),
                                       selection: Binding(get: { entry.playback ?? .automatic },
                                                          set: { reader.setCharacterPlayback($0, id: entry.id) })) {
                        ForEach(GameCharacter.Playback.allCases, id: \.self) { mode in
                            Text(playbackTitle(mode)).tag(mode)
                        }
                    }
                }
                GridRow {
                    Text(voiceLabel).accessibilityHidden(true)
                    VoiceSelectionMenu(title: voiceLabel, selectedTitle: personal?.title ?? unavailableVoice ?? autoVoice,
                                       selection: Binding(get: { entry.voiceID ?? "" }, set: { value in
                        reader.assignCharacterVoice(voices.first { $0.rawValue == value }, id: entry.id)
                    })) {
                        Text(autoVoice).tag("")
                        if let id = entry.voiceID, let unavailableVoice, personal == nil { Text(unavailableVoice).tag(id) }
                        ForEach(voices, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                    preview(playback == .muted ? nil : personal ?? auto, sample: entry.example,
                            background: playback == .background)
                }
            }
            if entry.voiceID != nil, personal == nil, let auto {
                Text(ui.text("Playing with ", "Временный голос · ") + auto.title)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func genderTitle(_ value: CharacterGender?) -> String {
        switch value {
        case .male: ui.text("Male", "Мужской")
        case .female: ui.text("Female", "Женский")
        case nil: ui.text("Unknown", "Не определён")
        }
    }

    private var filterControls: some View {
        let all = ui.text("All", "Все")
        let voiceLabel = ui.text("Voice", "Голос")
        let playbackLabel = ui.text("Playback", "Озвучка")
        let assignments: [(mode: CharacterFilters.Assignment, title: String)] = [
            (.all, all), (.assigned, ui.text("Assigned", "Назначен")), (.unassigned, ui.text("Unassigned", "Не назначен"))
        ]
        return HStack {
            Picker(ui.text("Gender", "Пол"), selection: $filters.gender) {
                Text(all).tag(CharacterFilters.Gender.all)
                Text(genderTitle(.male)).tag(CharacterFilters.Gender.male)
                Text(genderTitle(.female)).tag(CharacterFilters.Gender.female)
                Text(genderTitle(nil)).tag(CharacterFilters.Gender.unknown)
            }
            Text(voiceLabel).accessibilityHidden(true)
            VoiceSelectionMenu(title: voiceLabel, selectedTitle: assignments.first { $0.mode == filters.assignment }?.title ?? all,
                               selection: $filters.assignment, labelWidth: 112) {
                ForEach(assignments, id: \.mode) { option in Text(option.title).tag(option.mode) }
            }
            Text(playbackLabel).accessibilityHidden(true)
            VoiceSelectionMenu(title: playbackLabel, selectedTitle: filters.playback.map(playbackTitle) ?? all,
                               selection: $filters.playback, labelWidth: 112) {
                Text(all).tag(nil as GameCharacter.Playback?)
                ForEach(GameCharacter.Playback.allCases, id: \.self) { Text(playbackTitle($0)).tag(Optional($0)) }
            }
        }
    }

    private func playbackTitle(_ playback: GameCharacter.Playback) -> String {
        switch playback {
        case .automatic: ui.text("Auto", "Авто")
        case .foreground: ui.text("Foreground", "Основная речь")
        case .background: ui.text("Background", "Фон")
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

private struct CharacterMergeView: View {
    let source: GameCharacter
    let candidates: [GameCharacter]
    let language: AppLanguage
    let onMerge: (GameCharacter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selectedID: String?

    var body: some View {
        let visible = candidates.filter { search.isEmpty || $0.matchesName(search) }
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
