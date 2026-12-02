import AppKit
import OSLog
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct SubtitleReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @StateObject private var reader = Reader()
    @State private var hoveredVoicePack: VoiceBackend?
    @State private var readerWindowCount = 0
    @State private var showsCharacters = false
    @State private var showsWindowPicker = false
    @FocusState private var focusedVoicePack: VoiceBackend?

    var body: some Scene {
        let language = reader.interfaceLanguage
        WindowGroup("Subtitle Reader", id: "reader") {
            VStack(alignment: .leading, spacing: 16) {
                header(language)
                Text(language.text(
                    "Turn on subtitles in a game, movie, or other video. Use PS Remote Play to stream PlayStation games to your Mac.",
                    "Включи субтитры в игре, фильме или другом видео. Игры с PlayStation можно транслировать на Mac через PS Remote Play."
                ))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Picker(language.text("Reading mode", "Режим чтения"),
                           selection: Binding(get: { reader.queue.mode }, set: reader.setReadingMode)) {
                        Text(language.text("Game", "Игра")).tag(ReadingMode.game)
                        Text(language.text("Movie", "Кино")).tag(ReadingMode.movie)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    readingModeInfo(language)
                    Spacer()
                    Button { openWindow(id: "character-voices") } label: {
                        Label(language.text("Characters…", "Персонажи…"), systemImage: "person.2")
                    }
                    .disabled(reader.isPickingSource)
                }

                HStack {
                    Button(language.text("Start", "Старт")) { reader.startSelectedCapture() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!reader.hasCaptureSelection || reader.isBusy || reader.isRunning)
                    Button(language.text("Screen region", "Область экрана")) {
                        reader.selectRegion()
                    }
                    .disabled(reader.isBusy)
                    Button(language.text("Window…", "Окно…")) {
                        showsWindowPicker = reader.requestCaptureAccess()
                    }
                    .help(language.text("Choose an application window", "Выбрать окно приложения"))
                    .disabled(reader.isBusy)
                    Button(language.text("Stop", "Стоп")) { reader.stop() }
                        .disabled(!reader.isRunning && !reader.isPreparingCapture)
                    Button(reader.replayButtonTitle) { reader.repeatLastSubtitle() }
                        .disabled(reader.isBusy || !reader.canReplaySubtitle)
                        .help(reader.replayButtonHelp)
                }

                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 12) {
                    voiceRow(.russian, language: language)
                    voiceRow(.english, language: language)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(language.text("Offline voice packs", "Пакеты голосов для офлайн-озвучки"))
                        .font(.callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                        ForEach(VoiceBackend.downloadablePacks, id: \.self) { backend in
                            VStack(alignment: .leading, spacing: 3) {
                                voicePackControl(backend, language: language)
                                    .frame(minHeight: 24, alignment: .leading)
                                if let description = backend.downloadDescription {
                                    Text(description.localized(in: language))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if let message = reader.voicePackStatus {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                if reader.isChangingVoicePacks && reader.voicePackDownloadPercent == nil {
                                    ProgressView().controlSize(.small).accessibilityHidden(true)
                                }
                                Text(message.localized(in: language)).textSelection(.enabled)
                                if let percent = reader.voicePackDownloadPercent {
                                    Text((Double(percent) / 100).formatted(.percent.locale(language.locale)))
                                        .monospacedDigit()
                                }
                            }
                            if let percent = reader.voicePackDownloadPercent {
                                ProgressView(value: Double(percent), total: 100)
                                    .controlSize(.small)
                                    .accessibilityLabel(message.localized(in: language))
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                }

                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        let speed = Binding(get: { reader.sliderSpeed }, set: reader.setSpeed)
                        Text(language.text("Speed", "Скорость")).accessibilityHidden(true)
                        Slider(value: speed, in: VoiceSettings.speedRange, step: 0.01) {
                            Text(language.text("Speed", "Скорость"))
                        }
                        .labelsHidden()
                        Text(reader.sliderSpeed.formatted(.number.precision(.fractionLength(2)).locale(language.locale)) + "×")
                            .monospacedDigit()
                        SliderResetButton(title: language.text("Reset speed", "Сбросить скорость"), value: speed,
                                          defaultValue: reader.defaultSliderSpeed)
                    }
                    GridRow {
                        let volume = Binding(get: { reader.voiceSettings.volume }, set: reader.setVolume)
                        Text(language.text("Volume", "Громкость")).accessibilityHidden(true)
                        Slider(value: volume, in: VoiceSettings.volumeRange, step: 0.01) {
                            Text(language.text("Volume", "Громкость"))
                        }
                        .labelsHidden()
                        Text(reader.voiceSettings.volume.formatted(.percent.precision(.fractionLength(0)).locale(language.locale)))
                            .monospacedDigit()
                        SliderResetButton(title: language.text("Reset volume", "Сбросить громкость"), value: volume,
                                          defaultValue: VoiceSettings.defaultVolume)
                    }
                }

                if reader.hasVoices || reader.isRunning || reader.isBusy {
                    if !reader.isRunning && !reader.isBusy && reader.hasVoices {
                        HStack(spacing: 6) {
                            switch reader.warmupState {
                            case .idle: EmptyView()
                            case .warming:
                                ProgressView().controlSize(.small)
                                Text(language.text("Warming up…", "Идёт прогрев…"))
                            case .ready:
                                Label(language.text("Ready", "Готово"), systemImage: "checkmark.circle")
                            case .unavailable:
                                Label(language.text("Warm-up incomplete", "Прогрев не завершён"), systemImage: "exclamationmark.circle")
                            }
                        }
                        .font(.callout)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text(reader.status.localized(in: language)).textSelection(.enabled)
                        Spacer(minLength: 0)
                        if let rate = reader.acceleratedRate {
                            Text(language.text("Auto", "Авто") + " " + rate.formatted(.number.precision(.fractionLength(2)).locale(language.locale)) + "×")
                                .monospacedDigit()
                        }
                        if reader.queue.count > 0 {
                            Text(language.text("Queued: \(reader.queue.count)", "В очереди: \(reader.queue.count)")).monospacedDigit()
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                Text(reader.subtitle.isEmpty ? language.text("The latest subtitle appears here", "Здесь появится последняя реплика") : reader.subtitle)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(24)
            .frame(minWidth: 545)
            .confirmationDialog(language.text("Choose the capture source for this profile", "Выбери источник для этого профиля"),
                                isPresented: Binding(
                                    get: { reader.needsSource && !showsCharacters },
                                    set: { reader.needsSource = $0 }
                                ), titleVisibility: .visible) {
                Button(language.text("Screen region", "Область экрана")) { reader.selectRegion() }
                Button(language.text("Window…", "Окно…")) { showsWindowPicker = reader.requestCaptureAccess() }
            }
            .onAppear { readerWindowCount += 1 }
            .onDisappear { readerWindowCount -= 1 }
            .onChange(of: reader.needsSource, initial: true) { _, needsSource in
                if needsSource && showsCharacters { dismissWindow(id: "character-voices") }
            }
            .sheet(isPresented: $showsWindowPicker) {
                WindowPicker(language: language, onSelect: reader.selectWindow)
            }
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 545, height: 405)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(language.text("About Subtitle Reader", "О программе Subtitle Reader")) {
                    openWindow(id: "about")
                }
            }
        }

        Window(language.text("Character voices", "Голоса персонажей"), id: "character-voices") {
            CharacterSettingsView(reader: reader)
                .onAppear { showsCharacters = true }
                .onDisappear { showsCharacters = false }
                .onChange(of: reader.needsSource) { _, needsSource in
                    if needsSource && readerWindowCount == 0 { openWindow(id: "reader") }
                }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 740, height: 775)

        Window(language.text("About Subtitle Reader", "О программе Subtitle Reader"), id: "about") {
            ReaderAboutView(language: language)
        }
        .windowResizability(.contentSize)
    }

    private func header(_ language: AppLanguage) -> some View {
        HStack {
            Text(language.text("Subtitle Reader", "Озвучка субтитров"))
                .font(.title2.weight(.semibold))
            Spacer()
            ReaderLanguagePicker(reader: reader)
        }
    }

    private func readingModeInfo(_ language: AppLanguage) -> some View {
        let title = language.text("About reading modes", "О режимах чтения")
        let game = language.text(
            "Game uses character voices and can skip older lines to keep up.",
            "«Игра» озвучивает персонажей разными голосами и может пропускать устаревшие реплики, чтобы не отставать."
        )
        let movie = language.text("Movie reads all recognized lines in order.",
                                  "«Кино» читает все распознанные реплики по порядку.")
        return InfoPopoverButton(title: title, paragraphs: [game, movie])
    }

    private func voiceRow(_ voiceLanguage: AppLanguage, language: AppLanguage) -> some View {
        let russian = voiceLanguage == .russian
        let title = russian ? language.text("Russian voice", "Русский голос") : language.text("English voice", "Английский голос")
        let testTitle = russian ? language.text("Test Russian voice", "Проверить русский голос")
                                : language.text("Test English voice", "Проверить английский голос")
        let importTitle = russian ? language.text("Import Russian voice", "Добавить русский голос")
                                  : language.text("Import English voice", "Добавить английский голос")
        let speakers = reader.availableSpeakers(for: voiceLanguage)
        let selected = reader.selectedSpeaker(for: voiceLanguage)
        let desired = russian ? reader.activeGame.settings.russianVoiceID : reader.activeGame.settings.englishVoiceID
        let savedVoiceAvailable = speakers.contains { $0.rawValue == desired }
        let selectedTitle = selected.map {
            savedVoiceAvailable ? $0.title : language.text("Fallback", "Временный голос") + " · " + $0.title
        } ?? language.text("Unavailable", "Недоступен")
        return GridRow {
            Text(title)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityHidden(true)
            VoiceSelectionMenu(title: title, selectedTitle: selectedTitle,
                               selection: Binding(get: { desired }, set: { id in
                    if let speaker = speakers.first(where: { $0.rawValue == id }) { reader.setSpeaker(speaker) }
                })) {
                if !savedVoiceAvailable {
                    Text(selectedTitle).tag(desired)
                }
                ForEach(speakers, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .disabled(selected == nil || reader.isBusy)
            Button { reader.previewVoice(voiceLanguage) } label: {
                Label(testTitle, systemImage: "speaker.wave.2").labelStyle(.iconOnly)
            }
            .help(testTitle)
            .disabled(selected == nil || reader.isBusy || reader.isRunning)
            VoiceTuningButton(reader: reader, speaker: selected)
            Button { reader.importVoice(voiceLanguage) } label: {
                Label(importTitle, systemImage: "plus").labelStyle(.iconOnly)
            }
            .help(importTitle + " · Piper .onnx + .onnx.json")
            .disabled(reader.isBusy || reader.isChangingVoicePacks)
        }
    }

    @ViewBuilder
    private func voicePackControl(_ backend: VoiceBackend, language: AppLanguage) -> some View {
        if reader.isVoicePackInstalled(backend) {
            let installedTitle = language.text("\(backend.title) installed", "\(backend.title) установлен")
            if reader.canRemoveVoicePack(backend) {
                let removeTitle = language.text("Remove \(backend.title)", "Удалить \(backend.title)")
                let showRemove = hoveredVoicePack == backend || focusedVoicePack == backend
                HStack(spacing: 6) {
                    Button { reader.removeVoicePack(backend) } label: {
                        Image(systemName: showRemove ? "xmark.circle" : "checkmark.circle")
                            .frame(width: 16, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(showRemove ? Color.primary : Color.secondary)
                    .accessibilityLabel(removeTitle)
                    .help(removeTitle)
                    .focused($focusedVoicePack, equals: backend)
                    .disabled(reader.isChangingVoicePacks)
                    Text(installedTitle).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering {
                        hoveredVoicePack = backend
                    } else if hoveredVoicePack == backend {
                        hoveredVoicePack = nil
                    }
                }
            } else {
                Label(installedTitle, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        } else {
            Button(language.text("Download \(backend.title)", "Скачать \(backend.title)")) {
                reader.installVoicePack(backend)
            }
            .disabled(reader.isChangingVoicePacks)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class Reader: ObservableObject {
    private static let speechTiming = Logger(subsystem: "local.subtitlesreader.reader", category: "SpeechTiming")
    private enum Selection {
        case display(SavedRegion)
        case window(SCWindow, SavedGameWindow)
    }

    @Published private(set) var status = BilingualText("Draw a box around the subtitles.", "Выдели на экране только полосу субтитров.")
    @Published private(set) var interfaceLanguage: AppLanguage
    @Published private(set) var subtitle = ""
    @Published private(set) var isBusy = false
    @Published private(set) var isRunning = false
    @Published private(set) var isPreparingCapture = false
    @Published private var workspace: GameWorkspace
    @Published private(set) var dialogueRevision = 0
    private(set) var dialoguePreparation = DialoguePreparation()
    let dialogueFiles: ProfileDialogueFiles
    private var preparationID: UUID?
    private var recoveredDialogueID: UUID?
    private var importingDialogue = Set<UUID>()
    @Published var needsSource = false
    @Published private(set) var isPickingSource = false
    private var restartingCapture = false
    private(set) var characters: CharacterLibrary {
        get { workspace.characters }
        set { workspace.characters = newValue }
    }
    var gameProfiles: [GameProfile] { workspace.profiles }
    var activeGame: GameProfile { workspace.active }
    var prioritizeCast: Bool {
        get { workspace.active.prioritizeCast }
        set { workspace.active.prioritizeCast = newValue; workspace.save(to: defaults) }
    }
    struct VoiceAudition {
        let id: UUID
        var error: BilingualText? = nil
    }
    @Published private(set) var voiceAudition: VoiceAudition?
    @Published private(set) var playingTrackKey: String?
    @Published private(set) var cachedPlaybackError: BilingualText?
    private let trackDiscovery = DialogueTrackDiscovery()
    @Published private(set) var voiceSettings = VoiceSettings()
    @Published private(set) var acceleratedRate: Double?
    @Published private(set) var queue = SubtitleQueue(mode: ReadingMode.load())
    @Published private(set) var voicePackDownload: VoiceBackend?
    @Published private(set) var voicePackDownloadPercent: Int?
    @Published private(set) var voicePackRemoval: VoiceBackend?
    @Published private(set) var voicePackStatus: BilingualText?

    private let defaults: UserDefaults
    private let warmVoices: Bool
    private let selector = RegionSelector()
    private let voice: SubtitleVoice
    private var stream: SCStream?
    private var capture: SubtitleCapture?
    private var preparedRecognition: Task<SubtitleCapture.PreparedRecognition?, Never>?
    enum WarmupState { case idle, warming, ready, unavailable }
    @Published private(set) var warmupState = WarmupState.idle
    private var warmupMonitor: Task<Void, Never>?
    private var sessionID = UUID()
    private var historySessionID = UUID()
    private var scene = SubtitleScene()
    private var previewID = UUID()
    private var activePreview: (stream: SCStream, capture: SubtitleCapture)?
    private var replayHotKey: ReplayHotKey?
    @Published private var currentSubtitle: SubtitleQueue.Item?
    private var pace = SubtitlePace()
    private var queueMonitor: Task<Void, Never>?

    var replayButtonTitle: String {
        let title = interfaceLanguage.text("Repeat", "Повторить")
        return replayHotKey == nil ? title : "\(title) \(ReplayHotKey.label)"
    }

    var replayButtonHelp: String {
        if replayHotKey == nil { return interfaceLanguage.text("Global shortcut unavailable.", "Глобальное сочетание недоступно.") }
        return interfaceLanguage.text("Repeat the last completed subtitle.", "Повторить последнюю полностью озвученную реплику.")
    }

    var hasVoices: Bool { voice.availableSpeakers.contains { $0.backend != voicePackRemoval } }

    var hasCaptureSelection: Bool { activeGame.capture != nil }

    var isChangingVoicePacks: Bool { voicePackDownload != nil || voicePackRemoval != nil }

    var selectableSpeakers: [SubtitleSpeaker] {
        voice.availableSpeakers.filter { $0.backend != voicePackRemoval }
    }

    func availableSpeakers(for language: AppLanguage) -> [SubtitleSpeaker] {
        selectableSpeakers.filter { $0.language == language }
    }

    func selectedSpeaker(for language: AppLanguage) -> SubtitleSpeaker? {
        voiceSettings.speaker(for: language, available: availableSpeakers(for: language))
    }

    func isVoicePackInstalled(_ backend: VoiceBackend) -> Bool {
        voice.availableSpeakers.contains { $0.backend == backend }
    }

    func installVoicePack(_ backend: VoiceBackend) {
        guard VoiceBackend.downloadablePacks.contains(backend), !isChangingVoicePacks,
              !isVoicePackInstalled(backend) else { return }
        beginVoicePackInstall(backend)
    }

    private func beginVoicePackInstall(_ backend: VoiceBackend, observeExisting: Bool = false) {
        voicePackDownload = backend
        let title = backend.title
        let installing = BilingualText("Installing \(title)…", "Устанавливаю \(title)…")
        voicePackStatus = observeExisting ? installing : VoicePackInstaller.Phase.preparing.message(for: title)
        Task {
            defer {
                voicePackDownload = nil
                voicePackDownloadPercent = nil
            }
            do {
                guard let root = VoiceProcess.installedModelsDirectory else {
                    throw VoicePackInstaller.Failure.installerMissing
                }
                let updateProgress: (VoicePackInstaller.Progress) -> Void = { update in
                    switch update {
                    case .phase(let phase):
                        self.voicePackDownloadPercent = nil
                        self.voicePackStatus = phase.message(for: title)
                    case .downloadPercent(let percent):
                        self.voicePackStatus = VoicePackInstaller.Phase.weights.message(for: title)
                        self.voicePackDownloadPercent = percent
                    }
                }
                if observeExisting {
                    try await VoicePackInstaller.observeInstall(backend, in: root, progress: updateProgress)
                } else {
                    guard let script = Bundle.main.url(forResource: "install_voice_pack", withExtension: "sh") else {
                        throw VoicePackInstaller.Failure.installerMissing
                    }
                    do {
                        try await VoicePackInstaller.install(backend, in: root, script: script, progress: updateProgress)
                    } catch VoicePackInstaller.Failure.alreadyInstalling {
                        voicePackStatus = installing
                        try await VoicePackInstaller.observeInstall(backend, in: root, progress: updateProgress)
                    }
                }
                guard isVoicePackInstalled(backend) else { throw VoicePackInstaller.Failure.installationFailed }
                reloadProfileVoices()
                prewarmVoices()
                voicePackStatus = BilingualText("\(title) is ready. Select a voice above.",
                                                "\(title) готов. Выбери голос в списке выше.")
            } catch {
                voicePackStatus = BilingualText("Couldn't install \(title). Try downloading it again.",
                                                "Не удалось установить \(title). Попробуй скачать его снова.")
            }
        }
    }

    func canRemoveVoicePack(_ backend: VoiceBackend) -> Bool {
        VoiceBackend.downloadablePacks.contains(backend) && voice.usesInstalledPack(backend)
    }

    func removeVoicePack(_ backend: VoiceBackend) {
        guard !isChangingVoicePacks, canRemoveVoicePack(backend) else { return }
        voicePackRemoval = backend
        prewarmVoices()
        let title = backend.title
        voicePackStatus = BilingualText("Removing \(title)…", "Удаляю \(title)…")
        Task {
            defer {
                voicePackRemoval = nil
                prewarmVoices()
            }
            do {
                guard let root = VoiceProcess.installedModelsDirectory,
                      let script = Bundle.main.url(forResource: "install_voice_pack", withExtension: "sh") else {
                    throw VoicePackInstaller.Failure.installerMissing
                }
                while voice.isSpeaking(using: backend) {
                    try await Task.sleep(for: .milliseconds(100))
                }
                try await VoicePackInstaller.remove(backend, in: root, script: script)
                reloadProfileVoices()
                voicePackStatus = BilingualText("\(title) removed.", "\(title) удалён.")
            } catch VoicePackInstaller.Failure.alreadyInstalling {
                voicePackStatus = BilingualText("\(title) is being updated. Try again when it finishes.",
                                                "\(title) сейчас обновляется. Попробуй удалить его после завершения.")
            } catch {
                voicePackStatus = BilingualText("Couldn't remove \(title). Try again.",
                                                "Не удалось удалить \(title). Попробуй ещё раз.")
            }
        }
    }

    func importVoice(_ language: AppLanguage) {
        guard !isBusy, !isChangingVoicePacks else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "onnx") ?? .data]
        panel.title = interfaceLanguage.text("Import a Piper voice (.onnx)", "Импорт голоса Piper (.onnx)")
        panel.message = interfaceLanguage.text(
            "Select the .onnx model file. For example, select voice.onnx and keep voice.onnx.json next to it.",
            "Выбери файл модели .onnx. Например, выбери voice.onnx и оставь voice.onnx.json в той же папке."
        )
        panel.prompt = interfaceLanguage.text("Import", "Импортировать")
        guard panel.runModal() == .OK, let model = panel.url else { return }

        let source: PiperVoiceStore.Source
        do {
            source = try PiperVoiceStore.source(for: model, language: language)
        } catch {
            voicePackStatus = (error as? BilingualText) ?? Self.voiceImportFailed
            return
        }

        voicePackDownload = .piper
        voicePackStatus = VoicePackInstaller.Phase.preparing.message(for: VoiceBackend.piper.title)
        Task {
            defer { voicePackDownload = nil }
            do {
                guard let root = VoiceProcess.installedModelsDirectory,
                      let worker = Bundle.main.url(forResource: "experimental_worker", withExtension: "py"),
                      let script = Bundle.main.url(forResource: "install_voice_pack", withExtension: "sh") else {
                    throw VoicePackInstaller.Failure.installerMissing
                }
                let store = PiperVoiceStore(runtime: root.appendingPathComponent("piper"))
                if !store.isRuntimeInstalled {
                    try await VoicePackInstaller.install(.piper, in: root, script: script) { update in
                        if case let .phase(phase) = update {
                            self.voicePackStatus = phase.message(for: VoiceBackend.piper.title)
                        }
                    }
                }
                voicePackStatus = BilingualText("Checking \\(source.voice.name)…", "Проверяю \\(source.voice.name)…")
                try await store.add(source, worker: worker)
                reloadProfileVoices()
                voicePackStatus = BilingualText("\\(source.voice.name) was added. Select it above to hear a sample.",
                                                "Голос \\(source.voice.name) добавлен. Выбери его в списке выше и нажми на динамик.")
            } catch VoicePackInstaller.Failure.alreadyInstalling {
                voicePackStatus = BilingualText("Piper is already downloading. Try again when it finishes.",
                                                "Piper уже скачивается. Повтори после окончания загрузки.")
            } catch VoicePackInstaller.Failure.installationFailed {
                voicePackStatus = BilingualText("Couldn't set up Piper. Check your internet connection and try again.",
                                                "Не удалось установить Piper. Проверь интернет и попробуй ещё раз.")
            } catch {
                voicePackStatus = (error as? BilingualText) ?? Self.voiceImportFailed
            }
        }
    }

    private static let voiceImportFailed = BilingualText("Couldn't import the voice. Check the files and try again.",
                                                        "Не удалось импортировать голос. Проверь файлы и попробуй ещё раз.")

    private func prewarmVoices() {
        guard warmVoices else { return }
        var speakers: [SubtitleSpeaker] = []
        for language in AppLanguage.allCases {
            let installed = availableSpeakers(for: language)
            if let base = voiceSettings.speaker(for: language, available: installed) { speakers.append(base) }
            if queue.mode == .game {
                speakers += CharacterGender.allCases.compactMap {
                    characters.defaultVoice($0, language: language, available: installed)
                }
            }
        }
        voice.prewarm(speakers)
        observeWarmup()
    }

    private func observeWarmup() {
        warmupMonitor?.cancel()
        guard warmVoices, !isRunning, !isBusy, hasVoices else {
            warmupState = .idle
            return
        }
        prewarmRecognition()
        let recognition = (queue.mode == .game || activeGame.remotePlay) ? preparedRecognition : nil
        warmupState = .warming
        warmupMonitor = Task { [weak self] in
            let ocrReady = await recognition?.value != nil || recognition == nil
            while !Task.isCancelled, self?.voice.isWarmingSelectedVoices == true {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled, let self else { return }
            self.warmupState = ocrReady && self.voice.selectedVoicesAreReady ? .ready : .unavailable
        }
    }

    private func prewarmRecognition() {
        guard warmVoices, !isRunning, preparedRecognition == nil,
              queue.mode == .game || activeGame.remotePlay else { return }
        let saved = activeGame.requiresSourceConfirmation || activeGame.capture?.isValid != true ? nil : activeGame.capture
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let fallbackSize: CGSize
        switch saved {
        case .display(let display) where display.frame.width <= 10_000 && display.frame.height <= 10_000:
            fallbackSize = CaptureSource.pixelSize(display.frame.size, scale: scale)
        case .window(let window) where window.size.width <= 10_000 && window.size.height <= 10_000:
            fallbackSize = CaptureSource.subtitleSize(surface: CaptureSource.pixelSize(window.size, scale: scale),
                                                      region: window.region)
        default:
            fallbackSize = CGSize(width: 1920, height: 320)
        }
        preparedRecognition = Task {
            if let saved, CGPreflightScreenCaptureAccess(), let source = try? await Self.savedCapture(saved).1 {
                return await SubtitleCapture.prepareRecognition(size: source.subtitleSize)
            }
            return await SubtitleCapture.prepareRecognition(size: fallbackSize)
        }
    }

    private static func savedCapture(_ selection: GameCapture) async throws -> (Selection, CaptureSource) {
        switch selection {
        case .display(let saved):
            let (region, source) = try await CaptureSource.display(region: saved.frame, expectedSize: saved.displaySize) {
                CaptureSource.displayID($0.displayID) == saved.displayID
            }
            return (.display(region), source)
        case .window(let saved):
            let current = try await CaptureSource.resolve(saved)
            return (.window(current, saved), CaptureSource.window(current, region: saved.region))
        }
    }

    private func reloadProfileVoices() {
        voiceSettings = activeGame.settings.resolve(with: voice.availableSpeakers)
    }

    private func persistVoiceSettings() {
        var settings = ProfileVoiceSettings(voiceSettings)
        settings.russianVoiceID = activeGame.settings.russianVoiceID
        settings.englishVoiceID = activeGame.settings.englishVoiceID
        workspace.active.settings = settings
        workspace.save(to: defaults)
    }

    func createGame(_ name: String) {
        let name = GameWorkspace.name(name)
        guard !isPickingSource, !name.isEmpty else { return }
        let game = workspace.add(GameProfile(name: name, rosterKey: "", recognitionPreset: "Generic",
                                            settings: activeGame.settings, mode: .game, prioritizeCast: true))
        selectGame(game.id)
    }

    func renameGame(_ name: String) {
        workspace.rename(name)
        workspace.save(to: defaults)
    }

    func selectGame(_ id: UUID) {
        guard id != activeGame.id, !isPickingSource, gameProfiles.contains(where: { $0.id == id }) else { return }
        let resume = isRunning || restartingCapture
        dialoguePreparation.cancel()
        voice.cancelAudioPreparation()
        preparationID = nil
        dialoguePreparation = DialoguePreparation()
        stop(prepareForNextStart: false)
        preparedRecognition?.cancel()
        preparedRecognition = nil
        stopRegionPreview()
        isBusy = false
        needsSource = false
        workspace.select(id)
        workspace.save(to: defaults)
        queue = SubtitleQueue(mode: activeGame.mode)
        subtitle = ""
        scene = SubtitleScene()
        reloadProfileVoices()
        voice.setVolume(voiceSettings)
        prewarmVoices()
        status = BilingualText("Profile ready.", "Профиль загружен.")
        if resume { resumeProfileCapture() }
    }

    private func resumeProfileCapture() {
        guard hasCaptureSelection, !activeGame.requiresSourceConfirmation else {
            promptForSource()
            return
        }
        startSelectedCapture()
    }

    private func promptForSource() {
        status = BilingualText("Choose a capture source for this profile.", "Выбери источник захвата для этого профиля.")
        needsSource = true
    }

    func setCaptureOptions(rule: SpeakerRule, remotePlay: Bool) {
        guard rule.isValid, !isPickingSource,
              rule != activeGame.rule || remotePlay != activeGame.remotePlay else { return }
        let resume = isRunning || restartingCapture
        workspace.active.rule = rule
        workspace.active.remotePlay = remotePlay
        workspace.save(to: defaults)
        if resume {
            stop()
            isBusy = false
            resumeProfileCapture()
        }
        observeWarmup()
    }

    func setCharacterGender(_ gender: CharacterGender?, id: String) {
        characters.setGender(gender, id: id)
        workspace.save(to: defaults)
    }

    func commitCharacterImport(_ library: CharacterLibrary, rule: SpeakerRule) {
        guard library.profile == activeGame.rosterKey, rule.isValid else { return }
        characters = library
        setCaptureOptions(rule: rule, remotePlay: activeGame.remotePlay)
        workspace.save(to: defaults)
        capture?.updateCharacterAliases(characters.speakerAliases())
        refreshCharacterPlayback()
        prewarmVoices()
    }

    func importGameCopy(_ template: GameProfile, roster: CharacterRoster, id: UUID = UUID()) {
        guard !isPickingSource, template.isValid, template.rule.isValid else { return }
        var copy = template
        copy.requiresSourceConfirmation = copy.capture != nil
        let game = workspace.add(copy, id: id)
        characters.installRoster(roster, for: game.rosterKey)
        selectGame(game.id)
    }

    func setCharacterStatus(_ status: GameCharacter.Status, id: String) {
        characters.setStatus(status, id: id)
        workspace.save(to: defaults)
        refreshCharacterPlayback()
    }

    func setCharacterPlayback(_ playback: GameCharacter.Playback, id: String) {
        setCharacterPlayback(playback, ids: [id])
    }

    func setCharacterPlayback(_ playback: GameCharacter.Playback, ids: Set<String>) {
        var library = characters
        guard library.setPlayback(playback, ids: ids) else { return }
        characters = library
        workspace.save(to: defaults)
        refreshCharacterPlayback()
    }

    func mergeCharacter(_ sourceID: String, into targetID: String) {
        var merged = characters
        guard merged.merge(sourceID, into: targetID) else { return }
        do {
            let store = try dialogueStore(for: activeGame.id)
            try dialogueFiles.writes.sync { try store.mergeCharacter(sourceID, into: targetID) }
        } catch { reportDialogueError(error); return }
        characters = merged
        dialogueLibraryDidChange(profileID: activeGame.id)
        workspace.save(to: defaults)
        capture?.updateCharacterAliases(characters.speakerAliases())
        refreshCharacterPlayback()
    }

    func assignCharacterVoice(_ speaker: SubtitleSpeaker?, id: String) {
        characters.assign(speaker, id: id)
        workspace.save(to: defaults)
        if !backgroundSpeechEnabled { refreshCharacterPlayback() }
    }

    func setCharacterDefault(_ speaker: SubtitleSpeaker?, language: AppLanguage, gender: CharacterGender) {
        characters.setDefault(speaker, language: language, gender: gender)
        workspace.save(to: defaults)
        prewarmVoices()
    }

    init(defaults: UserDefaults = .standard, warmVoices: Bool = true, libraryRoot: URL? = nil, voice: SubtitleVoice? = nil,
         bundledCatalogue: URL? = GameProfilePackage.bundledGTA) {
        self.voice = voice ?? SubtitleVoice()
        interfaceLanguage = AppLanguage.load(from: defaults)
        self.dialogueFiles = ProfileDialogueFiles(root: libraryRoot ?? URL.applicationSupportDirectory
            .appending(path: "Subtitle Reader/Dialogue Libraries", directoryHint: .isDirectory))
        self.defaults = defaults
        self.warmVoices = warmVoices
        workspace = GameWorkspace.load(from: defaults, importedSpeakers: self.voice.availableSpeakers.filter { $0.backend == .piper },
                                       bundledCatalogueAvailable: bundledCatalogue != nil)
        queue = SubtitleQueue(mode: activeGame.mode)
        if let bundledCatalogue, let id = workspace.pendingBundledCatalogue {
            do {
                let roster = try GameProfilePackage.installBundledCatalogue(from: bundledCatalogue,
                                                                            to: dialogueFiles.directory(for: id))
                workspace.finishBundledCatalogue(roster: roster)
                workspace.save(to: defaults)
            } catch {
                reportDialogueError(error)
            }
        }
        reloadProfileVoices()
        if warmVoices { replayHotKey = ReplayHotKey { [weak self] in self?.repeatLastSubtitle() } }
        self.voice.onCachedAudio = { [weak self] request, file in self?.recordCachedAudio(request, at: file) }
        prewarmVoices()
        if warmVoices, let root = VoiceProcess.installedModelsDirectory,
           let active = VoiceBackend.downloadablePacks.first(where: {
               !isVoicePackInstalled($0) && VoicePackInstaller.packIsLocked($0, in: root)
           }) {
            beginVoicePackInstall(active, observeExisting: true)
        }
        if hasCaptureSelection {
            status = BilingualText("Capture saved. Open the game and press Start.", "Захват сохранён. Открой игру и нажми «Старт».")
        }
    }

    func startSelectedCapture() {
        guard let selection = activeGame.capture, !isBusy, !isRunning else { return }
        guard !activeGame.requiresSourceConfirmation else { promptForSource(); return }
        if let id = voiceAudition?.id { stopVoiceAudition(id) }
        restartingCapture = true
        let token = sessionID
        isBusy = true
        subtitle = ""
        status = BilingualText("Starting screen capture…", "Запускаю захват…")
        Task {
            guard sessionID == token else { return }
            await start(usingSavedSource: true) {
                try await Self.savedCapture(selection)
            }
        }
    }

    func selectRegion() {
        guard !isBusy, requestCaptureAccess() else { return }
        beginSelection(BilingualText("Draw a box around the subtitles.", "Выдели полосу субтитров на экране."))
        let previousRegion: SavedRegion?
        if case .display(let saved) = activeGame.capture { previousRegion = saved }
        else { previousRegion = nil }
        selector.show(initialRegion: previousRegion, language: interfaceLanguage, onRedraw: { [weak self] in
            self?.stopRegionPreview()
        }, preview: { [weak self] displayID, region in
            guard let self else { return }
            let id = self.previewID
            Task { @MainActor [weak self] in
                await self?.previewRegion(id: id) {
                    try await CaptureSource.display(region: region) { $0.displayID == displayID }.1
                }
            }
        }, completion: { [weak self] displayID, region in
            self?.stopRegionPreview()
            Task { @MainActor in
                await self?.start {
                    let (saved, source) = try await CaptureSource.display(region: region) { $0.displayID == displayID }
                    return (.display(saved), source)
                }
            }
        }, cancel: { [weak self] in
            self?.cancelSelection()
        })
    }

    func selectWindow(_ window: SCWindow) {
        guard !isBusy else { return }
        beginSelection(BilingualText("Opening the window preview…", "Открываю предпросмотр окна…"))
        Task { [self] in
            do {
                let window = try await CaptureSource.currentWindow(matching: window)
                status = BilingualText("Draw a box around the subtitles in the window preview.",
                                       "Обведи полосу субтитров на изображении окна.")
                var previous: SavedGameWindow?
                if case .window(let saved) = activeGame.capture,
                   saved.matches(bundle: window.owningApplication?.bundleIdentifier, title: window.title),
                   let resolved = try? await CaptureSource.resolve(saved), resolved.windowID == window.windowID {
                    previous = saved
                }
                let supportsNPC = queue.mode == .game && activeGame.recognitionPreset == "GTA VI"
                let nameArea = supportsNPC ? (previous?.npcRegion ?? WindowRegion.gtaNPCName) : nil
                selector.showWindow(window, initialRegion: previous?.region, npcRegion: nameArea,
                                    language: interfaceLanguage, onRedraw: { [weak self] in
                    self?.stopRegionPreview()
                }, preview: { [weak self] region in
                    guard let self else { return }
                    let id = self.previewID
                    Task { @MainActor [weak self] in
                        await self?.previewRegion(id: id) { CaptureSource.window(window, region: region) }
                    }
                }, completion: { [weak self] region, npcRegion, enabled in
                    self?.stopRegionPreview()
                    Task { @MainActor in
                        await self?.start {
                            let saved = SavedGameWindow(bundleID: window.owningApplication?.bundleIdentifier ?? "",
                                                        title: window.title ?? "", size: window.frame.size, region: region,
                                                        npcRegion: npcRegion ?? previous?.npcRegion,
                                                        npcFocusEnabled: enabled)
                            return (.window(window, saved), CaptureSource.window(window, region: region))
                        }
                    }
                }, cancel: { [weak self] in
                    self?.cancelSelection()
                }, failure: { [weak self] message in
                    self?.cancelSelection()
                    self?.status = message
                })
            } catch {
                isPickingSource = false
                isBusy = false
                status = BilingualText("Couldn't preview this window. Open it and try again. \(error.localizedDescription)",
                                       "Не удалось показать окно. Открой его и попробуй ещё раз. \(error.localizedDescription)")
            }
        }
    }

    private func beginSelection(_ message: BilingualText) {
        if isRunning || voice.isSpeaking { stop() }
        isPickingSource = true
        isBusy = true
        subtitle = ""
        status = message
    }

    private func cancelSelection() {
        isPickingSource = false
        stopRegionPreview()
        isBusy = false
        status = BilingualText("Selection canceled.", "Выбор отменён.")
    }

    func stop(prepareForNextStart: Bool = true) {
        restartingCapture = false
        isBusy = false
        isPickingSource = false
        sessionID = UUID()
        historySessionID = sessionID
        isRunning = false
        isPreparingCapture = false
        queue.clearPending()
        resetPace()
        currentSubtitle = nil
        voiceAudition = nil
        playingTrackKey = nil
        cachedPlaybackError = nil
        voice.stop()
        let oldStream = stream
        stream = nil
        capture = nil
        if let oldStream { Task { try? await oldStream.stopCapture() } }
        status = BilingualText("Stopped.", "Остановлено.")
        if prepareForNextStart { prewarmVoices() }
    }

    func previewVoice(_ language: AppLanguage) { previewVoice(language, speaker: nil, sample: nil) }

    func previewVoice(_ language: AppLanguage, speaker: SubtitleSpeaker?, sample: String?, background: Bool = false) {
        guard let speaker = speaker ?? selectedSpeaker(for: language) else { return }
        let text = sample.map { CharacterDialogue.speechText(SubtitleLine.correctingOCR($0)) }
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        playVoiceSample(text ?? language.text("Wait. Did you see that? Come on, let's go!", "Подожди. Ты видишь? Давай, поехали!"),
                        speaker: speaker, background: background)
    }

    func setMissingRecordingModel(_ model: VoiceBackend?, profileID: UUID) {
        guard profileID == activeGame.id, activeGame.missingRecordingModelID != model?.rawValue else { return }
        workspace.active.missingRecordingModel = model
        workspace.save(to: defaults)
    }

    func setVoiceTuning(_ tuning: VoiceTuning, for speaker: SubtitleSpeaker, profileID: UUID) {
        guard profileID == activeGame.id, tuning.isValid else { return }
        var profile = activeGame
        profile.setVoiceTuning(tuning, for: speaker)
        guard profile.voiceTunings != activeGame.voiceTunings else { return }
        workspace.active = profile
        workspace.save(to: defaults)
    }

    func auditionVoice(_ speaker: SubtitleSpeaker, sample: String, tuning: VoiceTuning, profileID: UUID, id: UUID) {
        let text = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard profileID == activeGame.id, tuning.isValid, !text.isEmpty, text.count <= VoiceTuning.previewLimit else { return }
        playVoiceSample(text, speaker: speaker, background: false, tuning: tuning, auditionID: id)
    }

    func stopVoiceAudition(_ id: UUID) {
        guard let audition = voiceAudition, audition.id == id else { return }
        voiceAudition = nil
        if audition.error == nil { voice.stop() }
    }

    private func playVoiceSample(_ text: String, speaker: SubtitleSpeaker, background: Bool,
                                 tuning: VoiceTuning? = nil, auditionID: UUID? = nil) {
        guard !isBusy, !isRunning, !background || backgroundSpeechEnabled,
              availableSpeakers(for: speaker.language).contains(speaker) else { return }
        stopCachedAudio()
        queue.clearPending()
        resetPace()
        voice.stop()
        voiceAudition = auditionID.map { VoiceAudition(id: $0) }
        speak(text, language: speaker.language, override: speaker, previewInBackground: background,
              tuningOverride: tuning, auditionID: auditionID)
    }

    func setInterfaceLanguage(_ language: AppLanguage) {
        interfaceLanguage = language
        language.save(to: defaults)
    }

    func setReadingMode(_ mode: ReadingMode) {
        guard queue.mode != mode else { return }
        queue.mode = mode
        capture?.setSpeakerDetection(mode == .game)
        prewarmVoices()
        workspace.active.mode = mode
        workspace.save(to: defaults)
        resetPace()
        queue.expireSilentDialogue(at: ProcessInfo.processInfo.systemUptime, backgroundRole: backgroundPriority)
        voice.updatePlaybackSpeed(currentPlaybackSpeed())
        if voice.isSpeaking && queue.count > 0 { startQueueMonitor() }
    }

    func setSpeaker(_ speaker: SubtitleSpeaker) {
        guard !isBusy, availableSpeakers(for: speaker.language).contains(speaker) else { return }
        voiceSettings.select(speaker)
        if speaker.language == .russian { workspace.active.settings.russianVoiceID = speaker.rawValue }
        else { workspace.active.settings.englishVoiceID = speaker.rawValue }
        persistVoiceSettings()
        prewarmVoices()
    }

    private var sliderProfile: VoiceSpeedProfile {
        let inGame = queue.mode == .game
        if let backend = voice.activeBackend { return VoiceSpeedProfile(backend: backend, inGame: inGame) }
        if AppLanguage.allCases.contains(where: { selectedSpeaker(for: $0)?.backend == .fish }) { return .fish }
        if AppLanguage.allCases.contains(where: { selectedSpeaker(for: $0)?.backend == .voxcpm2 }) { return .voxcpm2 }
        guard inGame else { return .standard }
        return AppLanguage.allCases.contains {
            VoiceSpeedProfile(backend: selectedSpeaker(for: $0)?.backend, inGame: true) == .gameQwen
        } ? .gameQwen : .standard
    }

    var sliderSpeed: Double { voiceSettings.speed(for: sliderProfile) }
    var defaultSliderSpeed: Double { sliderProfile.defaultSpeed }

    func setSpeed(_ speed: Double) {
        let profile = sliderProfile
        voiceSettings.setSpeed(speed, for: profile)
        persistVoiceSettings()
        voice.updatePlaybackSpeed(currentPlaybackSpeed())
    }

    func setVolume(_ volume: Double) {
        voiceSettings.setVolume(volume)
        persistVoiceSettings()
        voice.setVolume(voiceSettings)
    }

    func setBackgroundVolume(_ volume: Double) {
        voiceSettings.setBackgroundVolume(volume)
        persistVoiceSettings()
        voice.setVolume(voiceSettings)
        if !backgroundSpeechEnabled { refreshCharacterPlayback() }
    }

    var backgroundSpeechEnabled: Bool { voiceSettings.backgroundVolume > 0 }

    private func canSpeak(_ line: SubtitleLine) -> Bool {
        characters.canSpeak(line, backgroundEnabled: backgroundSpeechEnabled)
    }

    private func refreshCharacterPlayback() {
        queue.discard { !canSpeak($0) }
        if let item = currentSubtitle, canSpeak(item.subtitle) {
            voice.setBackground(characters.isBackgroundRole(item.subtitle), settings: voiceSettings)
            return
        }
        guard currentSubtitle != nil || (!backgroundSpeechEnabled && voice.isSpeakingInBackground) else { return }
        currentSubtitle = nil
        voiceAudition = nil
        voice.stop()
        playNext()
    }

    private func start(usingSavedSource: Bool = false, source prepare: () async throws -> (Selection, CaptureSource)) async {
        stopCachedAudio()
        let id = UUID()
        sessionID = id
        historySessionID = id
        dialogueFiles.beginCapture()
        defer {
            if sessionID == id {
                isPreparingCapture = false
                isBusy = false
                isPickingSource = false
                restartingCapture = false
            }
        }
        guard requestCaptureAccess() else { return }
        prewarmVoices()

        scene = SubtitleScene()
        do {
            let (selection, source) = try await prepare()
            guard sessionID == id else { return }
            var recognition: SubtitleCapture.PreparedRecognition?
            if queue.mode == .game || activeGame.remotePlay {
                isPreparingCapture = true
                status = BilingualText("Preparing recognition and voices…", "Готовлю распознавание и голоса…")
                let voiceDeadline = ContinuousClock.now.advanced(by: .seconds(12))
                recognition = await preparedRecognition?.value
                guard sessionID == id else { return }
                preparedRecognition = nil
                if recognition?.size != source.subtitleSize {
                    recognition = await SubtitleCapture.prepareRecognition(size: source.subtitleSize)
                }
                while sessionID == id, voice.isWarmingSelectedVoices, ContinuousClock.now < voiceDeadline {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard sessionID == id else { return }
            }
            let npcRegion: WindowRegion?
            if case .window(_, let saved) = selection, queue.mode == .game {
                npcRegion = saved.activeNPCRegion
            } else {
                npcRegion = nil
            }
            let capture = try SubtitleCapture(windowRegion: source.windowRegion, npcRegion: npcRegion,
                                              detectSpeakers: queue.mode == .game,
                                              characterProfile: characters.profile, characterAliases: characters.speakerAliases(),
                                              remotePlay: activeGame.remotePlay, speakerRule: activeGame.rule,
                                              recognitionPreset: activeGame.recognitionPreset,
                                              preparedRecognition: recognition) { [weak self] frame, time in
                DispatchQueue.main.async {
                    guard let self, self.sessionID == id else { return }
                    self.receive(frame, at: time)
                }
            } onFailure: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.stop()
                    self.status = message
                }
            }
            if activeGame.remotePlay {
                source.configuration.minimumFrameInterval = CMTime(value: 1, timescale: 8)
            }
            let stream = SCStream(filter: source.filter, configuration: source.configuration, delegate: capture)
            try stream.addStreamOutput(capture, type: .screen, sampleHandlerQueue: capture.queue)
            self.capture = capture
            self.stream = stream
            try await stream.startCapture()
            guard sessionID == id else {
                try? await stream.stopCapture()
                return
            }
            isRunning = true
            switch selection {
            case .display(let saved):
                workspace.active.recordCapture(.display(saved), explicitlySelected: !usingSavedSource)
                status = BilingualText("Reading subtitles. Keep them visible in the selected screen region.",
                                       "Озвучиваю субтитры. Оставь их видимыми в выбранной области экрана.")
            case .window(let window, let saved):
                workspace.active.recordCapture(.window(saved), explicitlySelected: !usingSavedSource)
                let name = window.owningApplication?.applicationName ?? ""
                status = BilingualText("Reading subtitles from \(name).",
                                       "Озвучиваю субтитры из окна \(name).")
            }
            if !usingSavedSource { workspace.save(to: defaults) }
        } catch {
            guard sessionID == id else { return }
            stop()
            isBusy = false
            isPickingSource = false
            if usingSavedSource { needsSource = true }
            status = (error as? BilingualText) ?? BilingualText(error.localizedDescription, error.localizedDescription)
        }
    }

    func requestCaptureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() { return true }
        status = BilingualText("Allow screen recording in macOS Settings and relaunch the app.", "Разреши запись экрана в настройках macOS и перезапусти приложение.")
        return false
    }

    private func previewRegion(id: UUID, source prepare: () async throws -> CaptureSource) async {
        guard previewID == id else { return }
        do {
            let source = try await prepare()
            guard previewID == id else { return }
            let capture = try SubtitleCapture(windowRegion: source.windowRegion, detectSpeakers: queue.mode == .game, characterProfile: characters.profile,
                                              characterAliases: characters.speakerAliases(), remotePlay: activeGame.remotePlay,
                                              speakerRule: activeGame.rule, recognitionPreset: activeGame.recognitionPreset,
                                              onFrame: { _, _ in }, onFailure: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.previewID == id else { return }
                    self.stopRegionPreview()
                    self.selector.showPreview(message.localized(in: self.interfaceLanguage))
                }
            }, onPreview: { [weak self] text in
                Task { @MainActor in
                    guard let self, self.previewID == id else { return }
                    let empty = self.interfaceLanguage.text("No subtitles yet. Wait for a line or redraw the region.",
                                                            "Субтитры пока не найдены. Дождись реплики или выдели область заново.")
                    self.selector.showPreview(text.isEmpty ? empty : text)
                }
            })
            let stream = SCStream(filter: source.filter, configuration: source.configuration, delegate: capture)
            try stream.addStreamOutput(capture, type: .screen, sampleHandlerQueue: capture.queue)
            try await stream.startCapture()
            guard previewID == id else {
                try? await stream.stopCapture()
                return
            }
            activePreview = (stream, capture)
        } catch {
            guard previewID == id else { return }
            stopRegionPreview()
            selector.showPreview((error as? BilingualText)?.localized(in: interfaceLanguage) ?? error.localizedDescription)
        }
    }

    private func stopRegionPreview() {
        previewID = UUID()
        let preview = activePreview
        activePreview = nil
        if let preview { Task { try? await preview.stream.stopCapture() } }
    }

    func receive(_ frame: SubtitleFrame, at time: TimeInterval) {
        queue.observeDialogue(frame.hasDialogue, at: time, backgroundRole: backgroundPriority)
        guard !frame.subtitles.isEmpty else { return }
        var captions = [String]()
        for captured in frame.subtitles {
            var dialogue = captured
            var character: GameCharacter?
            if captured.speakerLabel != nil {
                if queue.mode == .game {
                    dialogue.characterProfile = characters.profile
                    character = characters.entry(for: dialogue)
                    if (character == nil || character?.isHidden == true), characters.discover(dialogue) {
                        workspace.save(to: defaults)
                        character = characters.entry(for: dialogue)
                    }
                    if let character { dialogue.speakerLabel = character.label }
                }
            }
            if !dialogue.isObjective {
                dialogue = collectDialogue(dialogue, character: character)
            }
            captions.append(dialogue.caption)
            guard canSpeak(dialogue) else { continue }
            if captured.speakerLabel != nil && (queue.mode != .game || character?.status == .blocked) {
                dialogue.speakerLabel = nil
                dialogue.detectedSpeakerLabel = nil
                if dialogue.text == captured.text {
                    dialogue.text = CharacterDialogue.speechText(captured.caption)
                }
            }
            let line = scene.observe(dialogue, at: time)
            guard !availableSpeakers(for: line.language).isEmpty else {
                status = line.language == .russian
                    ? BilingualText("Russian voices are missing.", "Русские голоса отсутствуют.")
                    : BilingualText("English voices are missing.", "Английские голоса отсутствуют.")
                continue
            }
            queue.append(line, observedAt: time)
        }
        subtitle = captions.joined(separator: "\n")
        guard queue.hasPending else { return }
        if voice.isSpeaking {
            startQueueMonitor()
        } else {
            playNext()
        }
    }

    var canReplaySubtitle: Bool {
        queue.lastCompleted.map(canSpeak) ?? false
    }

    private var backgroundPriority: ((SubtitleLine) -> Bool)? {
        guard prioritizeCast else { return nil }
        return characters.isBackgroundRole
    }

    func repeatLastSubtitle() {
        guard !isBusy, canReplaySubtitle, queue.requestReplay() else { return }
        playNext()
    }

    private func playNext() {
        guard !voice.isSpeaking else { return }
        let languages = AppLanguage.allCases.filter { selectedSpeaker(for: $0) != nil }
        let base = sliderSpeed
        guard let item = queue.next(baseSpeed: base, backgroundRole: backgroundPriority,
                                    priorityReply: prioritizeCast ? characters.isPriorityReply : nil, where: {
            languages.contains($0.language) && canSpeak($0)
        }) else {
            resetPace()
            return
        }
        if queue.count > 0 { startQueueMonitor() }
        speak(item.subtitle.text.replacingOccurrences(of: "\n", with: " "), language: item.subtitle.language, item: item)
    }

    private func currentPlaybackSpeed() -> Double {
        let profile = VoiceSpeedProfile(backend: voice.activeBackend, inGame: queue.mode == .game)
        return currentPlaybackSpeed(profile: profile, tuning: voice.activeTuning)
    }

    private func currentPlaybackSpeed(profile: VoiceSpeedProfile, tuning: VoiceTuning) -> Double {
        let base = tuning.playbackRate(base: voiceSettings.speed(for: profile))
        let rate = currentSubtitle?.isReplay == false && profile == .standard ? pace.speed(base: base) : base
        let displayed = rate >= base + 0.01 ? (rate * 100).rounded() / 100 : nil
        if displayed != acceleratedRate { acceleratedRate = displayed }
        return rate
    }

    private func startQueueMonitor() {
        guard queueMonitor == nil else { return }
        queueMonitor = Task { @MainActor [weak self] in
            var lastTick = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if let deadline = self.queue.silenceDeadline, now >= deadline {
                    self.queue.expireSilentDialogue(at: now, backgroundRole: self.backgroundPriority)
                }
                let profile = VoiceSpeedProfile(backend: self.voice.activeBackend, inGame: self.queue.mode == .game)
                if let item = self.currentSubtitle, !item.isReplay, profile == .standard {
                    let remaining = self.voice.remainingNormalSeconds(estimate: item.estimatedSeconds)
                    self.pace.advance(remainingSeconds: remaining, queue: self.queue,
                                      base: self.voice.activeTuning.playbackRate(base: self.voiceSettings.speed(for: profile)),
                                      elapsed: now - lastTick)
                    self.voice.updatePlaybackSpeed(self.currentPlaybackSpeed())
                }
                lastTick = now
            }
        }
    }

    private func resetPace() {
        queueMonitor?.cancel()
        queueMonitor = nil
        pace = SubtitlePace()
        if acceleratedRate != nil { acceleratedRate = nil }
    }

    private func speak(_ line: String, language: AppLanguage, item: SubtitleQueue.Item? = nil,
                       override: SubtitleSpeaker? = nil, previewInBackground: Bool = false,
                       tuningOverride: VoiceTuning? = nil, auditionID: UUID? = nil) {
        let installed = availableSpeakers(for: language)
        let fallback = voiceSettings.speaker(for: language, available: installed)
        let routed = item.flatMap { characters.voice(for: $0.subtitle, available: installed, fallback: fallback) }
        guard let requestedSpeaker = override ?? routed ?? fallback else { return }
        let catalogueText = item?.subtitle.catalogueText
        var preferred: DialogueCachedTrack?
        if let catalogueText, let store = try? dialogueStore(for: activeGame.id) {
            let route = DialogueAudioRequest(text: line, speaker: requestedSpeaker, previousDialogue: item?.subtitle.previousDialogue,
                                             compactPauses: queue.mode == .game)
            if let track = try? store.preferredTrack(catalogueText: catalogueText, spokenText: route.text,
                                                     originalSpeakerID: requestedSpeaker.rawValue, language: language,
                                                     previousDialogue: route.previousDialogue, compactPauses: route.compactPauses),
               FileManager.default.fileExists(atPath: trackURL(track, profileID: activeGame.id).path) {
                preferred = track
            }
        }
        let speaker = preferred?.speaker ?? requestedSpeaker
        let tuning = tuningOverride ?? preferred?.tuning ?? activeGame.tuning(for: speaker)
        let speedProfile = VoiceSpeedProfile(backend: speaker.backend, inGame: queue.mode == .game)
        currentSubtitle = item
        if speedProfile != .standard {
            pace = SubtitlePace()
        }
        let requestedAt = ProcessInfo.processInfo.systemUptime
        let session = sessionID
        let background = item.map { characters.isBackgroundRole($0.subtitle) } ?? previewInBackground
        let speed = currentPlaybackSpeed(profile: speedProfile, tuning: tuning)
        let finished: (BilingualText?) -> Void = { [weak self] error in
            guard let self, self.sessionID == session else { return }
            self.currentSubtitle = nil
            if let auditionID {
                if self.voiceAudition?.id == auditionID {
                    self.voiceAudition = error.map { VoiceAudition(id: auditionID, error: $0) }
                }
            } else if let error {
                self.status = error
            } else if let item {
                self.queue.didFinish(item)
            }
            if self.queue.hasPending {
                Task { @MainActor [weak self] in self?.playNext() }
            } else {
                self.resetPace()
            }
        }
        if let preferred {
            voice.playCachedAudio(at: trackURL(preferred, profileID: activeGame.id), speaker: speaker, settings: voiceSettings,
                                  speed: speed, tuning: tuning, background: background, completion: finished)
            return
        }
        voice.speak(line, speaker: speaker, settings: voiceSettings, speed: speed, tuning: tuning,
                    previousDialogue: item?.subtitle.previousDialogue, compactPauses: queue.mode == .game, background: background,
                    cacheDirectory: item?.subtitle.isObjective == false ? dialogueFiles.audio(for: activeGame.id) : nil,
                    catalogueText: catalogueText, onFirstBuffer: { receivedAt, scheduledAt in
            guard let item, !item.isReplay else { return }
            let captureMS = Int((item.enqueuedAt - item.observedAt) * 1000)
            let queueMS = Int((requestedAt - item.enqueuedAt) * 1000)
            let firstPCM = Int((receivedAt - requestedAt) * 1000)
            let scheduleMS = Int((scheduledAt - receivedAt) * 1000)
            Self.speechTiming.info("voice=\(speaker.rawValue, privacy: .public) capture_ms=\(captureMS) queue_ms=\(queueMS) first_pcm_ms=\(firstPCM) schedule_ms=\(scheduleMS)")
        }, completion: finished)
    }
}

extension Reader {
    func dialogueStore(for profileID: UUID) throws -> DialogueStore {
        let store = try dialogueFiles.store(for: profileID)
        if recoveredDialogueID != profileID {
            try recoverImportedCharacters(store, profileID: profileID)
            recoveredDialogueID = profileID
        }
        return store
    }

    func dialogueLibraryDidChange(profileID: UUID) {
        if profileID == activeGame.id { dialogueRevision &+= 1 }
    }

    private func reportDialogueError(_ error: Error) {
        status = error as? BilingualText ?? BilingualText("Dialogue library: " + error.localizedDescription,
                                                          "Библиотека реплик: " + error.localizedDescription)
    }

    private func collectDialogue(_ captured: SubtitleLine, character: GameCharacter?) -> SubtitleLine {
        let profileID = activeGame.id
        let session = historySessionID
        let occurrence = captured.occurrenceID ?? UUID()
        let raw = captured.fullDialogue ?? captured.text
        let speaker = captured.detectedSpeakerLabel ?? captured.speakerLabel
        let date = Date()
        var line = captured
        do {
            let store = try dialogueStore(for: profileID)
            let final: String
            do { final = try store.correctedText(raw, language: captured.language) }
            catch { reportDialogueError(error); final = raw }
            line.catalogueText = final
            if final != raw {
                line.text = captured.speechAfterCorrection(final)
                line.originalCaption = line.speakerLabel.map { $0 + ": " + final } ?? final
            }
            let files = dialogueFiles
            files.writes.async { [weak self] in
                guard files.acceptsOccurrence(occurrence) else { return }
                do {
                    try store.record(sessionID: session, occurrenceID: occurrence, date: date, rawText: raw,
                                     finalText: final, language: captured.language,
                                     characterID: character?.status == .blocked ? nil : character?.id,
                                     rawSpeaker: speaker, rawCaption: captured.caption)
                    Task { @MainActor in self?.dialogueLibraryDidChange(profileID: profileID) }
                } catch {
                    Task { @MainActor in
                        if self?.activeGame.id == profileID { self?.reportDialogueError(error) }
                    }
                }
            }
        } catch { reportDialogueError(error) }
        return line
    }

    func ensureDialogueCharacter(named name: String, language: AppLanguage, profileID: UUID) throws -> String {
        guard let game = gameProfiles.first(where: { $0.id == profileID }) else { throw CancellationError() }
        if let entry = characters.entry(named: name, language: language, in: game.rosterKey), !entry.isHidden {
            return entry.id
        }
        let id = try characters.ensureCharacter(named: name, language: language, in: game.rosterKey)
        workspace.save(to: defaults)
        dialogueLibraryDidChange(profileID: profileID)
        return id
    }

    func syncCharactersFromTSV(profileID: UUID) async throws -> (found: Int, shown: Int, explorer: Int, history: Int) {
        guard activeGame.id == profileID, importingDialogue.insert(profileID).inserted else { throw CancellationError() }
        defer { importingDialogue.remove(profileID) }
        let store = try dialogueStore(for: profileID)
        let directoryURL = dialogueFiles.directory(for: profileID).appendingPathComponent(DialogueSpeakerDirectory.filename)
        let (directory, eligibleExplorer, historyEvidence, importedIDs) = try await Task.detached(priority: .utility) {
            let directory = try DialogueSpeakerDirectory.load(from: directoryURL)
            let explorer = try directory.map { try store.verifiedExplorerRows($0) }
            return (directory, explorer, try DialogueStore.historySpeakerEvidence(file: store.file), try store.importedCharacterIDs())
        }.value
        try Task.checkCancellation()
        guard activeGame.id == profileID else { throw CancellationError() }
        let game = activeGame.rosterKey
        var library = characters
        let previous = library.games[game] ?? [:]
        var directoryIDs: [DialogueSpeakerDirectory.Key: String] = [:]
        for item in directory?.names ?? [] {
            let id = try library.ensureCharacter(named: item.name, language: item.language, in: game)
            directoryIDs[item.identity] = id
        }
        let directoryOwners = Set(directoryIDs.values)
        let explorer = eligibleExplorer.map { rows in
            rows.compactMap { row, key -> DialogueSpeakerAttribution? in
                guard let owner = directoryIDs[key], let character = library.games[game]?[owner],
                      character.status != .blocked else { return nil }
                return DialogueSpeakerAttribution(row: row, owner: owner, name: character.label)
            }
        }
        let history = historyEvidence.compactMap { evidence -> DialogueSpeakerAttribution? in
            guard let character = evidence.verifiedCharacter(in: library, game: game, directoryOwners: directoryOwners)
            else { return nil }
            return DialogueSpeakerAttribution(row: evidence.row, owner: character.id, name: character.label)
        }
        let ids = importedIDs.union(directoryOwners).union(history.map(\.owner))
        library.showCharacters(ids, in: game)
        let shown = ids.filter { id in
            (previous[id] == nil || previous[id]?.isHidden == true) && library.games[game]?[id]?.isHidden == false
        }.count
        if shown > 0 {
            characters = library
            workspace.save(to: defaults)
            // Persist owners before adding database references. A failed refresh can be safely retried.
            _ = defaults.synchronize()
            capture?.updateCharacterAliases(characters.speakerAliases())
        }
        let linked = try await Task.detached(priority: .utility) {
            try store.refreshSpeakerOverlays(explorer: explorer, history: history)
        }.value
        dialogueLibraryDidChange(profileID: profileID)
        return (ids.count, shown, linked.explorer, linked.history)
    }

    func resetCharacterSettings(profileID: UUID) -> Int {
        guard activeGame.id == profileID else { return 0 }
        var library = characters
        let changed = library.resetCharacterSettings(in: activeGame.rosterKey)
        if changed > 0 {
            characters = library
            workspace.save(to: defaults)
            refreshCharacterPlayback()
            dialogueLibraryDidChange(profileID: profileID)
        }
        return changed
    }

    func removeAllCharacters(profileID: UUID) throws -> Int {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard !importingDialogue.contains(profileID) else { throw Self.catalogueBusy }
        let count = characters.removeAllCharacters(in: activeGame.rosterKey)
        workspace.save(to: defaults)
        refreshCharacterPlayback()
        dialogueLibraryDidChange(profileID: profileID)
        return count
    }

    private static let catalogueBusy = BilingualText("Wait for the catalogue update to finish.", "Дождитесь окончания обновления каталога.")

    func removeCatalogue(_ phrase: DialoguePhrase?, profileID: UUID) async throws {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard importingDialogue.insert(profileID).inserted else { throw Self.catalogueBusy }
        defer { importingDialogue.remove(profileID) }
        let store = try dialogueStore(for: profileID)
        dialoguePreparation.cancel()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            dialogueFiles.writes.async { done.resume(with: Result { try store.removeCatalogue(phrase) }) }
        }
        dialogueLibraryDidChange(profileID: profileID)
    }

    func removeHistory(_ removal: DialogueHistoryRemoval, profileID: UUID) async throws {
        guard activeGame.id == profileID else { throw CancellationError() }
        let store = try dialogueStore(for: profileID)
        let current = removal.sessionID == historySessionID
        if current, case .session = removal { historySessionID = UUID() }
        try await dialogueFiles.removeHistory(removal, from: store, duringCapture: current)
        dialogueLibraryDidChange(profileID: profileID)
    }

    func importDialogueTSV(url: URL, source: String, mapping: DialogueTSVMapping, profileID: UUID) async throws -> Int {
        try await runDialogueImport(profileID: profileID) { store, resolveSpeaker in
            try store.importTSV(url: url, source: source, mapping: mapping, resolveSpeaker: resolveSpeaker)
        }
    }

    func importGTADialogue(at url: URL, profileID: UUID) async throws -> GTADialogueArchive.Result {
        guard activeGame.id == profileID, activeGame.recognitionPreset == "GTA VI" else { throw CancellationError() }
        return try await runDialogueImport(profileID: profileID) { store, resolveSpeaker in
            try GTADialogueArchive.importPair(from: url, into: store, resolveSpeaker: resolveSpeaker)
        }
    }

    private func runDialogueImport<Result: Sendable>(profileID: UUID, operation: @escaping @Sendable
        (DialogueStore, (String, AppLanguage) throws -> String?) throws -> Result) async throws -> Result {
        guard let game = gameProfiles.first(where: { $0.id == profileID }) else { throw CancellationError() }
        guard importingDialogue.insert(profileID).inserted else {
            throw BilingualText("An import is already running for this game.", "Для этой игры уже идёт импорт.")
        }
        defer { importingDialogue.remove(profileID) }
        let store = try dialogueStore(for: profileID)
        let snapshot = characters
        let work = Task.detached(priority: .utility) {
            var library = snapshot
            return try operation(store) { name, language in
                try Task.checkCancellation()
                return try library.ensureCharacter(named: name, language: language, in: game.rosterKey)
            }
        }
        let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        recoveredDialogueID = nil
        try recoverImportedCharacters(store, profileID: profileID)
        dialogueLibraryDidChange(profileID: profileID)
        return result
    }

    private func recoverImportedCharacters(_ store: DialogueStore, profileID: UUID) throws {
        let pending = try store.pendingRoster()
        guard !pending.isEmpty, let game = gameProfiles.first(where: { $0.id == profileID }) else { return }
        var library = characters
        for speaker in pending {
            let id = try library.ensureCharacter(named: speaker.rawSpeaker, language: speaker.language, in: game.rosterKey)
            if id != speaker.characterID {
                try store.remapImportedSpeaker(source: speaker.source, rawSpeaker: speaker.rawSpeaker,
                                              language: speaker.language, to: id)
            }
        }
        characters = library
        workspace.save(to: defaults)
        if defaults.synchronize() { try store.acknowledgeRoster(batchIDs: Set(pending.map(\.batchID))) }
        if activeGame.id == profileID { capture?.updateCharacterAliases(characters.speakerAliases()) }
    }

    func prepareDialogue(characterID: String, profileID: UUID, progress: @escaping @MainActor (Int, Int) -> Void) async throws {
        guard profileID == activeGame.id, let character = characters.games[activeGame.rosterKey]?[characterID] else {
            throw CancellationError()
        }
        guard preparationID == nil else {
            throw BilingualText("Audio preparation is already running.", "Подготовка озвучки уже запущена.")
        }
        let jobID = UUID()
        preparationID = jobID
        defer { if preparationID == jobID { preparationID = nil } }
        let store = try dialogueStore(for: profileID)
        let audio = dialogueFiles.audio(for: profileID)
        let language = character.language
        let installed = availableSpeakers(for: language)
        guard let speaker = characters.voice(for: character, in: activeGame.rosterKey, available: installed,
                                             fallback: selectedSpeaker(for: language)) else {
            throw BilingualText("Install a voice for this subtitle language first.", "Установи голос для этого языка субтитров.")
        }
        let compact = queue.mode == .game
        let direction = activeGame.tuning(for: speaker).direction
        let requests = try await Task.detached(priority: .utility) {
            let custom = try store.customTracks(forOriginalSpeaker: speaker.rawValue, language: language)
            let overrides = Dictionary(grouping: custom.filter {
                $0.previousDialogue == nil && FileManager.default.fileExists(atPath: audio.appendingPathComponent($0.key + ".pcm").path)
            }, by: \.catalogueText)
            return try store.preparationPhrases(characterID: characterID).filter { $0.language == language }.compactMap { phrase -> DialogueAudioRequest? in
                let request = DialogueAudioRequest(text: phrase.text.replacingOccurrences(of: "\n", with: " "), speaker: speaker,
                                                   compactPauses: compact, voiceDirection: direction, catalogueText: phrase.text)
                if overrides[phrase.text]?.contains(where: { $0.spokenText == request.text && $0.compactPauses == request.compactPauses }) == true {
                    return nil
                }
                return request
            }
        }.value
        try Task.checkCancellation()
        guard preparationID == jobID, profileID == activeGame.id else { throw CancellationError() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                voice.prepareAudio(requests, in: audio, progress: { completed, total in
                    if self.preparationID == jobID { progress(completed, total) }
                }) { error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                }
            }
        } onCancel: {
            Task { @MainActor in if self.preparationID == jobID { self.voice.cancelAudioPreparation() } }
        }
        try Task.checkCancellation()
    }
}

extension Reader {
    func exportGamePackage(profileID: UUID, to destination: URL) async throws {
        guard !importingDialogue.contains(profileID) else {
            throw BilingualText("Wait for the TSV import to finish.", "Дождись завершения импорта TSV.")
        }
        let store = try dialogueStore(for: profileID)
        guard let game = gameProfiles.first(where: { $0.id == profileID }) else { throw CancellationError() }
        let audio = dialogueFiles.audio(for: profileID)
        let speakerDirectory = dialogueFiles.directory(for: profileID).appendingPathComponent(DialogueSpeakerDirectory.filename)
        for attempt in 0...1 {
            let roster = characters.roster(for: game.rosterKey)
            let transfer = GameTransfer.fullProfile(FullGameCopy(profile: game, roster: roster))
            let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: snapshot) }
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                dialogueFiles.writes.async { done.resume(with: Result { try store.backup(to: snapshot) }) }
            }
            do {
                try await Task.detached(priority: .utility) {
                    try GameProfilePackage.export(transfer, snapshot: snapshot, audio: audio,
                                                  speakerDirectory: speakerDirectory, to: destination)
                }.value
                return
            } catch {
                // A manual assignment can commit a newly created character while SQLite takes its snapshot.
                let current = characters.roster(for: game.rosterKey)
                if attempt == 1 || current.characters.map(\.id) == roster.characters.map(\.id) { throw error }
            }
        }
    }

    func importGamePackage(from package: URL, transfer: GameTransfer, roster: CharacterRoster,
                           destination: UUID) async throws {
        guard case .fullProfile(let copy) = transfer else {
            throw BilingualText("Choose a full profile package.", "Выбери полную копию игрового профиля.")
        }
        let id = UUID()
        let directory = dialogueFiles.directory(for: id)
        try await Task.detached(priority: .utility) {
            try GameProfilePackage.restore(from: package, expected: transfer, roster: roster, to: directory)
        }.value
        guard !isPickingSource, activeGame.id == destination else {
            try FileManager.default.removeItem(at: directory)
            throw CancellationError()
        }
        importGameCopy(copy.profile, roster: roster, id: id)
    }
}

extension Reader {
    private func trackURL(_ track: DialogueCachedTrack, profileID: UUID) -> URL {
        dialogueFiles.audio(for: profileID).appendingPathComponent(track.key).appendingPathExtension("pcm")
    }

    private func recordCachedAudio(_ request: DialogueAudioRequest, at url: URL) {
        let directory = url.deletingLastPathComponent()
        guard let profileID = UUID(uuidString: directory.deletingLastPathComponent().lastPathComponent),
              directory.standardizedFileURL == dialogueFiles.audio(for: profileID).standardizedFileURL,
              gameProfiles.contains(where: { $0.id == profileID }),
              let store = try? dialogueFiles.store(for: profileID) else { return }
        let track = DialogueCachedTrack(natural: request, key: url.deletingPathExtension().lastPathComponent)
        trackDiscovery.exclude(track.key, profileID: profileID)
        let files = dialogueFiles
        Task {
            do {
                let changed = try await files.perform {
                    guard FileManager.default.fileExists(atPath: url.path) else { return false }
                    return try store.saveTrack(track)
                }
                if changed { dialogueLibraryDidChange(profileID: profileID) }
            } catch { if activeGame.id == profileID { reportDialogueError(error) } }
        }
    }

    func cachedAudio(for phrases: [DialoguePhrase], profileID: UUID) async throws -> [Int64: [DialogueCachedTrack]] {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard !phrases.isEmpty else { return [:] }
        let store = try dialogueStore(for: profileID)
        let files = dialogueFiles
        let directory = files.audio(for: profileID)
        let discovered = try await trackDiscovery.find(phrases, profile: activeGame, speakers: voice.availableSpeakers,
                                                       voice: voice, files: files, store: store)
        try Task.checkCancellation()
        let (present, removed) = try await files.perform {
            try store.availableTracks(for: phrases, in: directory)
        }
        if removed || discovered { dialogueLibraryDidChange(profileID: profileID) }
        return present
    }

    func indexRecordedAudio(profileID: UUID) async throws {
        guard activeGame.id == profileID else { throw CancellationError() }
        let store = try dialogueStore(for: profileID)
        let directory = dialogueFiles.audio(for: profileID)
        let profile = activeGame
        if try await dialogueFiles.perform({ try store.removeMissingTrackReferences(in: directory) }) {
            dialogueLibraryDidChange(profileID: profileID)
        }
        try Task.checkCancellation()
        guard activeGame.id == profileID else { throw CancellationError() }
        try await trackDiscovery.scan(profile: profile, speakers: voice.availableSpeakers, voice: voice,
                                      files: dialogueFiles, store: store) {
            self.dialogueLibraryDidChange(profileID: profileID)
        }
    }

    func reconcileHistoryAudio(session: UUID, profileID: UUID) async throws {
        let store = try dialogueStore(for: profileID)
        var cursor: Int64 = 0
        while true {
            try Task.checkCancellation()
            let afterID = cursor
            let batch = try await dialogueFiles.perform {
                try store.sessionAudioPhrases(session: session, afterID: afterID, limit: 100)
            }
            guard let last = batch.last else { return }
            _ = try await cachedAudio(for: batch, profileID: profileID)
            cursor = last.id
        }
    }

    private static let trackBusy = BilingualText("Stop reading or wait for audio preparation to finish.",
                                                  "Останови чтение или дождись окончания подготовки озвучки.")

    func checkTrackAction(profileID: UUID) throws {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard !isRunning, !isBusy, !isPreparingCapture, preparationID == nil else { throw Self.trackBusy }
    }

    func playCachedAudio(_ track: DialogueCachedTrack, profileID: UUID) throws {
        try checkTrackAction(profileID: profileID)
        let url = trackURL(track, profileID: profileID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BilingualText("This recording is missing. Regenerate it to listen.", "Файл дорожки отсутствует. Пересоздай её для прослушивания.")
        }
        voice.stop()
        voiceAudition = nil
        cachedPlaybackError = nil
        playingTrackKey = track.key
        let tuning = track.tuning ?? activeGame.tuning(for: track.speaker)
        let speedProfile = VoiceSpeedProfile(backend: track.speaker.backend, inGame: queue.mode == .game)
        voice.playCachedAudio(at: url, speaker: track.speaker, settings: voiceSettings,
                              speed: tuning.playbackRate(base: voiceSettings.speed(for: speedProfile)), tuning: tuning) { [weak self] error in
            guard let self, self.activeGame.id == profileID, self.playingTrackKey == track.key else { return }
            self.playingTrackKey = nil
            self.cachedPlaybackError = error
        }
    }

    func stopCachedAudio() {
        if playingTrackKey != nil { voice.stop() }
        playingTrackKey = nil
        cachedPlaybackError = nil
    }

    func deleteCachedAudio(_ track: DialogueCachedTrack, for phrase: DialoguePhrase? = nil, profileID: UUID) async throws {
        try checkTrackAction(profileID: profileID)
        if playingTrackKey == track.key { stopCachedAudio() }
        let store = try dialogueStore(for: profileID)
        let url = trackURL(track, profileID: profileID)
        try await dialogueFiles.perform {
            try store.deleteTrack(track, for: phrase)
            do {
                if try !store.isTrackKeyReferenced(track.key), FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
            } catch {
                try store.saveTrack(track)
                throw error
            }
        }
        trackDiscovery.exclude(track.key, profileID: profileID)
        dialogueLibraryDidChange(profileID: profileID)
    }

    func defaultTrackSpeaker(for phrase: DialoguePhrase, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let fallback = voiceSettings.speaker(for: phrase.language, available: available)
        guard phrase.speakers.count == 1, let id = phrase.speakers.first?.characterID,
              let character = characters.games[activeGame.rosterKey]?[id] else { return fallback }
        return characters.voice(for: character, in: activeGame.rosterKey, available: available, fallback: fallback)
    }

    func generateCachedAudio(for phrase: DialoguePhrase, replacing previous: DialogueCachedTrack?, speaker: SubtitleSpeaker,
                             tuning: VoiceTuning, profileID: UUID) async throws {
        try checkTrackAction(profileID: profileID)
        let installed = availableSpeakers(for: phrase.language)
        guard speaker.language == phrase.language, installed.contains(speaker), tuning.isValid else {
            throw BilingualText("Choose an installed voice for this subtitle language.", "Выбери установленный голос для языка реплики.")
        }
        if let previous, previous.catalogueText != phrase.text || previous.speaker.language != phrase.language { throw CancellationError() }
        let store = try dialogueStore(for: profileID)
        let files = dialogueFiles
        let jobID = UUID()
        preparationID = jobID
        defer { if preparationID == jobID { preparationID = nil } }
        stopCachedAudio()
        if let audition = voiceAudition { stopVoiceAudition(audition.id) }
        let text = previous?.spokenText ?? phrase.text.replacingOccurrences(of: "\n", with: " ")
        let compact = previous?.compactPauses ?? (queue.mode == .game)
        let request = DialogueAudioRequest(text: text, speaker: speaker, previousDialogue: previous?.previousDialogue,
                                           compactPauses: compact, voiceDirection: tuning.direction, catalogueText: phrase.text)
        let originalSpeaker = defaultTrackSpeaker(for: phrase, available: installed) ?? speaker
        let naturalRequest = DialogueAudioRequest(text: text, speaker: originalSpeaker, compactPauses: compact,
                                                  voiceDirection: activeGame.tuning(for: originalSpeaker).direction)
        let route: String
        if let previous { route = previous.routeKey }
        else {
            route = try await voice.naturalCacheKey(for: naturalRequest)
        }
        let key = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let replacement = DialogueCachedTrack(key: key, routeKey: route, catalogueText: phrase.text,
                                              spokenText: previous?.spokenText ?? naturalRequest.text, speaker: speaker,
                                              previousDialogue: previous?.previousDialogue,
                                              compactPauses: previous?.compactPauses ?? naturalRequest.compactPauses,
                                              tuning: tuning, originalSpeakerID: previous?.originalSpeakerID ?? originalSpeaker.rawValue)
        let url = trackURL(replacement, profileID: profileID)
        let oldURL = previous.map { trackURL($0, profileID: profileID) }
        try Task.checkCancellation()
        guard activeGame.id == profileID, preparationID == jobID else { throw CancellationError() }
        try await voice.renderCachedAudio(request, to: url)
        do {
            try Task.checkCancellation()
            guard activeGame.id == profileID, preparationID == jobID else { throw CancellationError() }
            try await files.perform {
                guard try store.saveTrack(replacement, replacing: previous, for: phrase) else {
                    throw BilingualText("A recording was already saved. Select it to regenerate.", "Дорожка уже сохранена. Выбери её для перегенерации.")
                }
                if let previous, let oldURL {
                    do {
                        if try !store.isTrackKeyReferenced(previous.key), FileManager.default.fileExists(atPath: oldURL.path) {
                            try FileManager.default.removeItem(at: oldURL)
                        }
                    } catch {
                        try store.saveTrack(previous, replacing: replacement)
                        throw error
                    }
                }
            }
        } catch {
            // A concurrent edit can reject publication after synthesis. This private file belongs to this job.
            if (try? store.isTrackKeyReferenced(key)) == false { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        trackDiscovery.exclude(key, profileID: profileID)
        dialogueLibraryDidChange(profileID: profileID)
    }
}
