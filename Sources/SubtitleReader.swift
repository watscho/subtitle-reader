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
                        .disabled(!reader.hasVoices || !reader.hasCaptureSelection || reader.isBusy || reader.isRunning)
                    Button(language.text("Screen region", "Область экрана")) {
                        reader.selectRegion()
                    }
                    .disabled(!reader.hasVoices || reader.isBusy)
                    Button(language.text("Window…", "Окно…")) {
                        showsWindowPicker = reader.requestCaptureAccess()
                    }
                    .help(language.text("Choose an application window", "Выбрать окно приложения"))
                    .disabled(!reader.hasVoices || reader.isBusy)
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
    @Published private(set) var interfaceLanguage = AppLanguage.load()
    @Published private(set) var subtitle = ""
    @Published private(set) var isBusy = false
    @Published private(set) var isRunning = false
    @Published private(set) var isPreparingCapture = false
    @Published private var workspace: GameWorkspace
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
    private let voice = SubtitleVoice()
    private var stream: SCStream?
    private var capture: SubtitleCapture?
    private var preparedRecognition: Task<SubtitleCapture.PreparedRecognition?, Never>?
    enum WarmupState { case idle, warming, ready, unavailable }
    @Published private(set) var warmupState = WarmupState.idle
    private var warmupMonitor: Task<Void, Never>?
    private var sessionID = UUID()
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

    func availableSpeakers(for language: AppLanguage) -> [SubtitleSpeaker] {
        voice.availableSpeakers.filter { $0.language == language && $0.backend != voicePackRemoval }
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

    func importGameCopy(_ template: GameProfile, roster: CharacterRoster) {
        guard !isPickingSource, template.isValid, template.rule.isValid else { return }
        var copy = template
        copy.requiresSourceConfirmation = copy.capture != nil
        let game = workspace.add(copy)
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
        guard characters.merge(sourceID, into: targetID) else { return }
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

    init(defaults: UserDefaults = .standard, warmVoices: Bool = true) {
        self.defaults = defaults
        self.warmVoices = warmVoices
        workspace = GameWorkspace.load(from: defaults, importedSpeakers: voice.availableSpeakers.filter { $0.backend == .piper })
        queue = SubtitleQueue(mode: activeGame.mode)
        reloadProfileVoices()
        if warmVoices { replayHotKey = ReplayHotKey { [weak self] in self?.repeatLastSubtitle() } }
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
        guard hasVoices, let selection = activeGame.capture, !isBusy, !isRunning else { return }
        guard !activeGame.requiresSourceConfirmation else { promptForSource(); return }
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
        guard hasVoices, !isBusy, requestCaptureAccess() else { return }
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
        guard hasVoices, !isBusy else { return }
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
        isRunning = false
        isPreparingCapture = false
        queue.clearPending()
        resetPace()
        currentSubtitle = nil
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
        guard !isBusy, !isRunning, !background || backgroundSpeechEnabled,
              !availableSpeakers(for: language).isEmpty else { return }
        queue.clearPending()
        resetPace()
        voice.stop()
        let text = sample.map { CharacterDialogue.speechText(SubtitleLine.correctingOCR($0)) }
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        speak(text ?? language.text("Wait. Did you see that? Come on, let's go!", "Подожди. Ты видишь? Давай, поехали!"),
              language: language, override: speaker, previewInBackground: background)
    }

    func setInterfaceLanguage(_ language: AppLanguage) {
        interfaceLanguage = language
        language.save()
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
        voice.stop()
        playNext()
    }

    private func start(usingSavedSource: Bool = false, source prepare: () async throws -> (Selection, CaptureSource)) async {
        let id = UUID()
        sessionID = id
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

    private func receive(_ frame: SubtitleFrame, at time: TimeInterval) {
        queue.observeDialogue(frame.hasDialogue, at: time, backgroundRole: backgroundPriority)
        guard !frame.subtitles.isEmpty else { return }
        subtitle = frame.subtitles.map(\.caption).joined(separator: "\n")
        for captured in frame.subtitles {
            var dialogue = captured
            if captured.speakerLabel != nil {
                if queue.mode == .game {
                    dialogue.characterProfile = characters.profile
                    if let character = characters.entry(for: dialogue) {
                        dialogue.speakerLabel = character.label
                    } else if characters.discover(dialogue) {
                        workspace.save(to: defaults)
                    }
                    guard canSpeak(dialogue) else { continue }
                }
                if queue.mode != .game || characters.entry(for: dialogue)?.status == .blocked {
                    dialogue = SubtitleLine(text: CharacterDialogue.speechText(captured.caption)) ?? captured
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

    private func currentPlaybackSpeed(for backend: VoiceBackend? = nil) -> Double {
        let profile = VoiceSpeedProfile(backend: backend ?? voice.activeBackend, inGame: queue.mode == .game)
        let base = voiceSettings.speed(for: profile)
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
                                      base: self.voiceSettings.speed(for: profile), elapsed: now - lastTick)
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
                       override: SubtitleSpeaker? = nil, previewInBackground: Bool = false) {
        let installed = availableSpeakers(for: language)
        let fallback = voiceSettings.speaker(for: language, available: installed)
        let routed = item.flatMap { characters.voice(for: $0.subtitle, available: installed, fallback: fallback) }
        guard let speaker = override ?? routed ?? fallback else { return }
        currentSubtitle = item
        if VoiceSpeedProfile(backend: speaker.backend, inGame: queue.mode == .game) != .standard {
            pace = SubtitlePace()
        }
        let requestedAt = ProcessInfo.processInfo.systemUptime
        let session = sessionID
        voice.speak(line, speaker: speaker, settings: voiceSettings,
                    speed: currentPlaybackSpeed(for: speaker.backend), previousDialogue: item?.subtitle.previousDialogue,
                    compactPauses: queue.mode == .game,
                    background: item.map { characters.isBackgroundRole($0.subtitle) } ?? previewInBackground,
                    onFirstBuffer: { receivedAt, scheduledAt in
            guard let item, !item.isReplay else { return }
            let captureMS = Int((item.enqueuedAt - item.observedAt) * 1000)
            let queueMS = Int((requestedAt - item.enqueuedAt) * 1000)
            let firstPCM = Int((receivedAt - requestedAt) * 1000)
            let scheduleMS = Int((scheduledAt - receivedAt) * 1000)
            Self.speechTiming.info("voice=\(speaker.rawValue, privacy: .public) capture_ms=\(captureMS) queue_ms=\(queueMS) first_pcm_ms=\(firstPCM) schedule_ms=\(scheduleMS)")
        }) { [weak self] error in
            guard let self, self.sessionID == session else { return }
            self.currentSubtitle = nil
            if let error {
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
    }
}
