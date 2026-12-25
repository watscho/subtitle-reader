import AppKit
import Combine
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
    @State private var readerWindowCount = 0
    @State private var showsCharacters = false
    @State private var showsWindowPicker = false
    @State private var openedProfile: ProfileOpenRequest?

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

                ReaderVoiceGroup(reader: reader)

                VStack(alignment: .leading, spacing: 6) {
                    Text(language.text("Offline voice packs", "Пакеты голосов для офлайн-озвучки"))
                        .font(.callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    OfflineVoicePacks(reader: reader)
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
                    ReaderVoiceStatus(reader: reader)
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
            .onOpenURL { url in
                guard url.isFileURL, [ProfileArchive.fileExtension, GameProfilePackage.fileExtension].contains(url.pathExtension.lowercased()) else { return }
                openedProfile = ProfileOpenRequest(url: url)
            }
            .sheet(item: $openedProfile) { request in
                ProfileOpenView(reader: reader, request: request)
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
            "Game uses character voices and skips dialogue still waiting three seconds after recognition. Skipped lines stay in history.",
            "«Игра» озвучивает персонажей разными голосами и пропускает реплики, которые ждут озвучки три секунды после распознавания. Они остаются в истории."
        )
        let movie = language.text("Movie reads all recognized lines in order.",
                                  "«Кино» читает все распознанные реплики по порядку.")
        return InfoPopoverButton(title: title, paragraphs: [game, movie])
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
    @Published private(set) var voiceStartup: VoiceStartup?
    private var voiceStartupObservation: AnyCancellable?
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
    // Auditioning a saved file must never cancel a live utterance or its queue completion.
    private lazy var trackPlayer = SubtitleVoice(processes: [:])
    private var stream: SCStream?
    private var capture: SubtitleCapture?
    private var preparedRecognition: Task<SubtitleCapture.PreparedRecognition?, Never>?
    enum WarmupState { case idle, warming, ready, unavailable }
    @Published private(set) var warmupState = WarmupState.idle
    private var warmupMonitor: Task<Void, Never>?
    private var nextDialogueVoiceWarmup: TimeInterval = 0
    private var sessionID = UUID()
    private var historySessionID = UUID()
    private var scene = SubtitleScene()
    private var dialogueScenes = DialogueSceneTracker()
    private var dialogueLanguage = DialogueLanguage()
    private let regionPreview = RegionPreviewCoordinator()
    private var replayHotKey: ReplayHotKey?
    @Published private var currentSubtitle: SubtitleQueue.Item?
    private var libraryQueuedOccurrences = RecentPlaybackIDs()
    private var warmStartSeconds: [VoiceBackend: TimeInterval] = [:]
    private var pace = SubtitlePace()
    private var queueMonitor: Task<Void, Never>?
    private var preparedReply: SubtitleQueue.Item?

    var replayButtonTitle: String {
        let title = interfaceLanguage.text("Repeat", "Повторить")
        return replayHotKey == nil ? title : "\(title) \(ReplayHotKey.label)"
    }

    var replayButtonHelp: String {
        if replayHotKey == nil { return interfaceLanguage.text("Global shortcut unavailable.", "Глобальное сочетание недоступно.") }
        return interfaceLanguage.text("Repeat the last completed subtitle.", "Повторить последнюю полностью озвученную реплику.")
    }

    var hasVoices: Bool { !selectableSpeakers.isEmpty }

    var hasCaptureSelection: Bool { activeGame.capture != nil }

    var isChangingVoicePacks: Bool { voicePackDownload != nil || voicePackRemoval != nil }

    var selectableSpeakers: [SubtitleSpeaker] {
        voice.availableSpeakers.filter {
            $0.backend != voicePackRemoval && (packSelections[$0.backend]?.contains($0.rawValue) ?? true)
        }
    }

    func availableSpeakers(for language: AppLanguage) -> [SubtitleSpeaker] {
        selectableSpeakers.filter { $0.language == language }
    }

    func selectedSpeaker(for language: AppLanguage) -> SubtitleSpeaker? {
        voiceSettings.speaker(for: language, available: availableSpeakers(for: language))
    }

    var installedVoiceBackends: Set<VoiceBackend> { Set(voice.availableSpeakers.map(\.backend)) }

    func isVoicePackInstalled(_ backend: VoiceBackend) -> Bool {
        voice.availableSpeakers.contains { $0.backend == backend }
    }

    @Published private(set) var packSelections: [VoiceBackend: Set<String>] = [:]

    func installedPackLanguages(_ backend: VoiceBackend) -> Set<AppLanguage> {
        Set(voice.availableSpeakers.filter { $0.backend == backend }.map(\.language))
    }

    private func installedIDs(_ backend: VoiceBackend) -> Set<String> {
        Set(voice.availableSpeakers.filter { $0.backend == backend }.map(\.rawValue))
    }

    func initialSelection(for backend: VoiceBackend) -> Set<String> {
        let installed = installedIDs(backend)
        if !installed.isEmpty { return installed.intersection(packSelections[backend] ?? installed) }
        let voices = backend.packVoices
        let local = voices.filter { $0.language == interfaceLanguage }
        return Set((local.isEmpty ? voices : local).map(\.rawValue))
    }

    func missingLanguages(for backend: VoiceBackend, selection: Set<String>) -> Set<AppLanguage> {
        let missing = selection.subtracting(installedIDs(backend))
        return Set(backend.packVoices.filter { missing.contains($0.rawValue) }.map(\.language))
    }

    private func saveSelection(_ ids: Set<String>, for backend: VoiceBackend) {
        packSelections[backend] = ids
        defaults.set(ids.sorted(), forKey: backend.selectionKey)
        defaults.removeObject(forKey: backend.pendingKey)
    }

    func configurePack(_ backend: VoiceBackend, selection ids: Set<String>) {
        guard !isChangingVoicePacks, VoiceBackend.downloadablePacks.contains(backend),
              !ids.isEmpty, ids.isSubset(of: backend.packVoices.map(\.rawValue)) else { return }
        let missing = missingLanguages(for: backend, selection: ids)
        if missing.isEmpty {
            saveSelection(ids, for: backend)
            reloadProfileVoices()
            refreshRecognitionReadiness()
            return
        }
        defaults.set(ids.sorted(), forKey: backend.pendingKey)
        beginVoicePackInstall(backend, sileroLanguage: backend == .silero && missing.count == 1 ? missing.first : nil)
    }

    private func beginVoicePackInstall(_ backend: VoiceBackend, observeExisting: Bool = false, sileroLanguage: AppLanguage? = nil) {
        voicePackDownload = backend
        let title = backend.title
        let installing = BilingualText("Installing \(title)…", "Устанавливаю \(title)…")
        voicePackStatus = observeExisting ? installing : VoicePackInstaller.Phase.preparing.message(for: title)
        Task {
            defer {
                defaults.removeObject(forKey: backend.pendingKey)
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
                        try await VoicePackInstaller.install(backend, in: root, script: script, sileroLanguage: sileroLanguage, progress: updateProgress)
                    } catch VoicePackInstaller.Failure.alreadyInstalling {
                        voicePackStatus = installing
                        try await VoicePackInstaller.observeInstall(backend, in: root, progress: updateProgress)
                    }
                }
                guard isVoicePackInstalled(backend) else { throw VoicePackInstaller.Failure.installationFailed }
                if let pending = defaults.stringArray(forKey: backend.pendingKey) {
                    guard Set(pending).isSubset(of: installedIDs(backend)) else { throw VoicePackInstaller.Failure.installationFailed }
                    saveSelection(Set(pending), for: backend)
                }
                reloadProfileVoices()
                refreshRecognitionReadiness()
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
        refreshRecognitionReadiness()
        let title = backend.title
        voicePackStatus = BilingualText("Removing \(title)…", "Удаляю \(title)…")
        Task {
            defer {
                voicePackRemoval = nil
                refreshRecognitionReadiness()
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

    // OCR preparation can run while the user chooses the capture source.
    private func refreshRecognitionReadiness(prewarmSpeech: Bool = true) {
        warmupMonitor?.cancel()
        guard warmVoices, !isRunning, !isBusy, hasVoices else {
            warmupState = .idle
            return
        }
        let requested = prewarmSpeech ? prewarmCaptureVoices(selectingSource: !hasCaptureSelection) : []
        prewarmRecognition()
        let recognition = (queue.mode == .game || activeGame.remotePlay) ? preparedRecognition : nil
        warmupState = .warming
        warmupMonitor = Task { [weak self, weak voice] in
            let ocrReady = await recognition?.value != nil || recognition == nil
            // Do not delay starting capture or playing saved files while a model loads.
            while !Task.isCancelled && requested.contains(where: { voice?.isWorkerWarming($0) == true }) {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard !Task.isCancelled, let self else { return }
            let speechReady = requested.allSatisfy { self.voice.isWorkerReady($0) }
            self.warmupState = ocrReady && speechReady && self.hasVoices ? .ready : .unavailable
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
        preparedRecognition = Task.detached(priority: .userInitiated) {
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
                                            settings: ProfileVoiceSettings(VoiceSettings()), mode: .game, prioritizeCast: true))
        selectGame(game.id)
    }

    func renameGame(_ name: String) {
        workspace.rename(name)
        workspace.save(to: defaults)
    }

    func deleteGame(_ id: UUID) throws {
        guard id == activeGame.id, !isPickingSource else { throw CancellationError() }
        guard let next = gameProfiles.first(where: { $0.id != id }) else {
            throw BilingualText("Keep at least one profile.", "Нужен хотя бы один профиль.")
        }
        guard !importingDialogue.contains(id) else { throw Self.catalogueBusy }
        dialoguePreparation.cancel()
        voice.cancelAudioPreparation()
        stop(prepareForNextStart: false)
        try dialogueFiles.trashLibrary(for: id)
        switchGame(next.id, removing: id)
    }

    func selectGame(_ id: UUID) { switchGame(id, removing: nil) }

    private func switchGame(_ id: UUID, removing removedID: UUID?) {
        guard id != activeGame.id, !isPickingSource, gameProfiles.contains(where: { $0.id == id }) else { return }
        let resume = isRunning || restartingCapture
        dialoguePreparation.cancel()
        voice.cancelAudioPreparation()
        preparationID = nil
        dialoguePreparation = DialoguePreparation()
        stop(prepareForNextStart: false)
        preparedRecognition?.cancel()
        preparedRecognition = nil
        regionPreview.stop()
        isBusy = false
        needsSource = false
        workspace.select(id)
        if let removedID { workspace.removeInactiveProfile(removedID) }
        workspace.save(to: defaults)
        queue = SubtitleQueue(mode: activeGame.mode)
        subtitle = ""
        scene = SubtitleScene()
        reloadProfileVoices()
        voice.setVolume(voiceSettings)
        if playingTrackKey != nil { trackPlayer.setVolume(voiceSettings) }
        refreshRecognitionReadiness()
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
        refreshRecognitionReadiness()
    }

    func setLibraryOnly(_ enabled: Bool) {
        guard enabled != (activeGame.libraryOnly == true) else { return }
        cancelPreparedReply()
        workspace.active.libraryOnly = enabled ? true : nil
        voice.setTeraGameSession(isRunning && queue.mode == .game && !enabled)
        libraryQueuedOccurrences = RecentPlaybackIDs()
        workspace.save(to: defaults)
        if enabled {
            queue.discard { savedAudio(for: $0) == nil }
            if currentSubtitle != nil { voice.preventLiveGeneration() }
            if currentSubtitle != nil, voice.isSynthesizing {
                currentSubtitle = nil
                voice.stop(releaseIdle: true)
                playNext()
            } else {
                voice.releaseIdleSpeechWorkers()
            }
        } else if isRunning {
            prewarmCaptureVoices()
        }
        if !isRunning { refreshRecognitionReadiness() }
    }

    @discardableResult
    private func prewarmCaptureVoices(duringDialogueAt time: TimeInterval? = nil,
                                      starting: Bool = false, selectingSource: Bool = false) -> Set<VoiceBackend> {
        guard warmVoices, activeGame.libraryOnly != true,
              queue.mode == .game || activeGame.remotePlay else { return [] }
        if let time {
            guard time >= nextDialogueVoiceWarmup else { return [] }
            // Recent confirmed dialogue is a reason to keep the model resident. Empty frames do not extend it.
            nextDialogueVoiceWarmup = time + 15
        }
        let speakers = selectableSpeakers
        var requested = Set(AppLanguage.allCases.compactMap {
            voiceSettings.speaker(for: $0, available: speakers)?.backend
        })
        if queue.mode == .game && !selectingSource {
            let game = activeGame.rosterKey
            let library = characters
            for language in AppLanguage.allCases {
                for gender in CharacterGender.allCases {
                    if let selected = library.defaultVoice(gender, language: language, available: speakers, game: game) {
                        requested.insert(selected.backend)
                    }
                }
            }
            if let cast = library.games[game] {
                let ids = Set(cast.values.compactMap { entry in
                    entry.status == .blocked || entry.playback == .muted ? nil : entry.voiceID
                })
                for speaker in speakers where ids.contains(speaker.rawValue) { requested.insert(speaker.backend) }
            }
        }
        // Start a selected Silero or TeraTTSv2 voice while the user chooses a source. Wait for
        // capture intent before reserving memory for a large model or the cast.
        requested.formIntersection(selectingSource ? [.silero, .terattsv2] : [.silero, .terattsv2, .voxcpm2])
        // A new line can follow a minute of saved recordings, so dialogue keeps a selected TeraTTSv2 ready.
        // During a memory warning only its own speech does.
        if time != nil, voice.memoryPressure != .normal { requested.remove(.terattsv2) }
        for backend in requested {
            voice.prewarm(backend, extendIdleLifetime: starting || time != nil)
        }
        return requested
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
        refreshRecognitionReadiness()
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
        setCharacterStatus(status, ids: [id])
    }

    func setCharacterStatus(_ status: GameCharacter.Status, ids: Set<String>) {
        var library = characters
        var changed = false
        for id in ids where library.setStatus(status, id: id) { changed = true }
        guard changed else { return }
        characters = library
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
        assignCharacterVoice(speaker, ids: [id])
    }

    func assignCharacterVoice(_ speaker: SubtitleSpeaker?, ids: Set<String>) {
        var library = characters
        var changed = false
        for id in ids where library.assign(speaker, id: id) { changed = true }
        guard changed else { return }
        cancelPreparedReply()
        characters = library
        workspace.save(to: defaults)
        if !backgroundSpeechEnabled { refreshCharacterPlayback() }
    }

    func setCharacterDefault(_ speaker: SubtitleSpeaker?, language: AppLanguage, gender: CharacterGender) {
        cancelPreparedReply()
        characters.setDefault(speaker, language: language, gender: gender)
        workspace.save(to: defaults)
        refreshRecognitionReadiness()
    }

    init(defaults: UserDefaults = .standard, warmVoices: Bool = true, libraryRoot: URL? = nil, voice: SubtitleVoice? = nil,
         bundledCatalogue: URL? = GameProfilePackage.bundledGTA) {
        self.voice = voice ?? SubtitleVoice()
        interfaceLanguage = AppLanguage.load(from: defaults)
        self.dialogueFiles = ProfileDialogueFiles(root: libraryRoot ?? URL.applicationSupportDirectory
            .appending(path: "Subtitle Reader/Dialogue Libraries", directoryHint: .isDirectory))
        self.defaults = defaults
        self.warmVoices = warmVoices
        workspace = GameWorkspace.load(from: defaults, importedSpeakers: self.voice.availableSpeakers.filter { $0.backend == .piper || $0.backend == .macos },
                                       bundledCatalogueAvailable: bundledCatalogue != nil)
        queue = SubtitleQueue(mode: activeGame.mode)
        // Start Vision alongside catalogue installation and voice discovery.
        // The preview and capture below await this same task.
        if hasVoices { prewarmRecognition() }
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
        for backend in VoiceBackend.downloadablePacks {
            if let saved = defaults.stringArray(forKey: backend.selectionKey) { packSelections[backend] = Set(saved) }
            if let pending = defaults.stringArray(forKey: backend.pendingKey), !pending.isEmpty,
               Set(pending).isSubset(of: installedIDs(backend)) {
                saveSelection(Set(pending), for: backend)
            }
        }
        reloadProfileVoices()
        if warmVoices { replayHotKey = ReplayHotKey { [weak self] in self?.repeatLastSubtitle() } }
        self.voice.onCachedAudio = { [weak self] request, file in self?.recordCachedAudio(request, at: file) }
        voiceStartupObservation = self.voice.$startup.sink { [weak self] in self?.voiceStartup = $0 }
        refreshRecognitionReadiness()
        if warmVoices, let root = VoiceProcess.installedModelsDirectory,
           let active = VoiceBackend.downloadablePacks.first(where: {
               (!isVoicePackInstalled($0) || $0 == .silero) && VoicePackInstaller.packIsLocked($0, in: root)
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
            self?.finishRegionPreview()
        }, preview: { [weak self] displayID, region in
            self?.previewRegion {
                try await CaptureSource.display(region: region) { $0.displayID == displayID }.1
            }
        }, completion: { [weak self] displayID, region in
            self?.finishRegionPreview()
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
                let supportsNPC = queue.mode == .game
                let nameArea = supportsNPC ? (previous?.npcRegion ?? WindowRegion.gtaNPCName) : nil
                selector.showWindow(window, initialRegion: previous?.region, npcRegion: nameArea,
                                    npcEnabled: previous?.activeNPCRegion != nil,
                                    language: interfaceLanguage, onRedraw: { [weak self] in
                    self?.finishRegionPreview()
                }, preview: { [weak self] region in
                    self?.previewRegion { CaptureSource.window(window, region: region) }
                }, completion: { [weak self] region, npcRegion, enabled in
                    self?.finishRegionPreview()
                    Task { @MainActor in
                        await self?.start {
                            let window = try await CaptureSource.currentWindow(matching: window)
                            let saved = SavedGameWindow(bundleID: window.owningApplication?.bundleIdentifier ?? "",
                                                        title: window.title ?? "", size: window.frame.size, region: region,
                                                        npcRegion: npcRegion ?? previous?.npcRegion,
                                                        npcFocusEnabled: supportsNPC ? enabled : previous?.npcFocusEnabled)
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
        prewarmCaptureVoices()
        isPickingSource = true
        isBusy = true
        subtitle = ""
        status = message
    }

    private func cancelSelection() {
        isPickingSource = false
        regionPreview.stop()
        warmupMonitor?.cancel()
        warmupState = .idle
        preparedRecognition?.cancel()
        preparedRecognition = nil
        isBusy = false
        voice.releaseIdleSpeechWorkers()
        status = BilingualText("Selection canceled.", "Выбор отменён.")
    }

    func stop(prepareForNextStart: Bool = true) {
        warmupMonitor?.cancel()
        warmupMonitor = nil
        restartingCapture = false
        isBusy = false
        isPickingSource = false
        sessionID = UUID()
        historySessionID = sessionID
        isRunning = false
        voice.setTeraGameSession(false)
        isPreparingCapture = false
        preparedRecognition?.cancel()
        preparedRecognition = nil
        queue.clearPending()
        nextDialogueVoiceWarmup = 0
        libraryQueuedOccurrences = RecentPlaybackIDs()
        resetPace()
        currentSubtitle = nil
        voiceAudition = nil
        stopCachedAudio()
        voice.stop(releaseIdle: true)
        let oldStream = stream
        stream = nil
        capture?.stopRecognition()
        capture = nil
        if let oldStream { Task { try? await oldStream.stopCapture() } }
        status = BilingualText("Stopped.", "Остановлено.")
        if prepareForNextStart { refreshRecognitionReadiness(prewarmSpeech: false) }
    }

    func previewVoice(_ language: AppLanguage) { previewVoice(language, speaker: nil, sample: nil) }

    func previewVoice(_ language: AppLanguage, speaker: SubtitleSpeaker?, sample: String?, background: Bool = false,
                      character: GameCharacter? = nil) {
        guard let speaker = speaker ?? selectedSpeaker(for: language) else { return }
        let text = sample.map { CharacterDialogue.speechText(SubtitleLine.correctingOCR($0)) }
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        playVoiceSample(text ?? language.text("Wait. Did you see that? Come on, let's go!", "Подожди. Ты видишь? Давай, поехали!"),
                        speaker: speaker, background: background, tuning: character?.tuning(for: speaker))
    }

    func setMissingRecordingModel(_ model: VoiceBackend?, profileID: UUID) {
        guard profileID == activeGame.id, activeGame.missingRecordingModelID != model?.rawValue else { return }
        workspace.active.missingRecordingModel = model
        workspace.save(to: defaults)
    }

    func setVoiceTuning(_ tuning: VoiceTuning, for speaker: SubtitleSpeaker, profileID: UUID, characterID: String? = nil) {
        guard profileID == activeGame.id, tuning.isValid else { return }
        if let characterID {
            var value = tuning
            value.normalizeDirection(for: speaker.backend)
            characters.setTuning(value == activeGame.tuning(for: speaker) ? nil : value, for: speaker, id: characterID)
            workspace.save(to: defaults)
            return
        }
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
        voice.setTeraGameSession(isRunning && mode == .game && activeGame.libraryOnly != true)
        capture?.setSpeakerDetection(mode == .game)
        refreshRecognitionReadiness()
        workspace.active.mode = mode
        workspace.save(to: defaults)
        resetPace()
        queue.expireSilentDialogue(at: ProcessInfo.processInfo.systemUptime, backgroundRole: backgroundPriority)
        voice.updatePlaybackSpeed(currentPlaybackSpeed())
        if voice.isSpeaking && queue.count > 0 { startQueueMonitor() }
    }

    func setSpeaker(_ speaker: SubtitleSpeaker) {
        guard !isBusy, availableSpeakers(for: speaker.language).contains(speaker) else { return }
        cancelPreparedReply()
        voiceSettings.select(speaker)
        if speaker.language == .russian { workspace.active.settings.russianVoiceID = speaker.rawValue }
        else { workspace.active.settings.englishVoiceID = speaker.rawValue }
        persistVoiceSettings()
        refreshRecognitionReadiness()
    }

    private var sliderProfile: VoiceSpeedProfile {
        VoiceSpeedProfile(backend: selectedSpeaker(for: interfaceLanguage)?.backend, inGame: queue.mode == .game)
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
        if playingTrackKey != nil { trackPlayer.setVolume(voiceSettings) }
    }

    func setBackgroundVolume(_ volume: Double) {
        voiceSettings.setBackgroundVolume(volume)
        persistVoiceSettings()
        voice.setVolume(voiceSettings)
        if playingTrackKey != nil { trackPlayer.setVolume(voiceSettings) }
        if !backgroundSpeechEnabled { refreshCharacterPlayback() }
    }

    var backgroundSpeechEnabled: Bool { voiceSettings.backgroundVolume > 0 }

    private func canSpeak(_ line: SubtitleLine) -> Bool {
        characters.canSpeak(line, backgroundEnabled: backgroundSpeechEnabled)
    }

    private func refreshCharacterPlayback() {
        cancelPreparedReply()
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
        dialogueScenes = DialogueSceneTracker()
        dialogueLanguage = DialogueLanguage()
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
        voice.setTeraGameSession(queue.mode == .game && activeGame.libraryOnly != true)
        prewarmCaptureVoices(starting: true)
        refreshRecognitionReadiness()

        scene = SubtitleScene()
        do {
            let (selection, source) = try await prepare()
            guard sessionID == id else { return }
            var recognition: SubtitleCapture.PreparedRecognition?
            if queue.mode == .game || activeGame.remotePlay {
                isPreparingCapture = true
                status = BilingualText("Preparing recognition…", "Готовлю распознавание…")
                // Remote Play continuously samples and rejects stale frames.
                // With no warm-up in flight, start it on the first real crop
                // instead of blocking stream creation on a synthetic one.
                if preparedRecognition == nil && !activeGame.remotePlay {
                    preparedRecognition = Task { await SubtitleCapture.prepareRecognition(size: source.subtitleSize) }
                }
                recognition = await preparedRecognition?.value
                guard sessionID == id else { return }
                preparedRecognition = nil
            }
            let npcRegion: WindowRegion?
            if case .window(_, let saved) = selection, queue.mode == .game {
                npcRegion = saved.activeNPCRegion
            } else {
                npcRegion = nil
            }
            let readingStatus: BilingualText
            switch selection {
            case .display:
                readingStatus = BilingualText("Reading subtitles. Keep them visible in the selected screen region.",
                                              "Озвучиваю субтитры. Оставь их видимыми в выбранной области экрана.")
            case .window(let window, _):
                let name = window.owningApplication?.applicationName ?? ""
                readingStatus = BilingualText("Reading subtitles from \(name).", "Озвучиваю субтитры из окна \(name).")
            }
            let capture = try SubtitleCapture(windowRegion: source.windowRegion, npcRegion: npcRegion,
                                              detectSpeakers: queue.mode == .game,
                                              characterProfile: characters.profile, characterAliases: characters.speakerAliases(),
                                              remotePlay: activeGame.remotePlay, speakerRule: activeGame.rule,
                                              recognitionPreset: activeGame.recognitionPreset,
                                              preparedRecognition: recognition,
                                              onRecovery: { [weak self] recovering in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.status = recovering
                        ? BilingualText("Restarting text recognition…", "Восстанавливаю распознавание…")
                        : readingStatus
                }
            }) { [weak self] frame, time in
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
            let stream = try capture.makeStream(for: source)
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
            case .window(_, let saved):
                workspace.active.recordCapture(.window(saved), explicitlySelected: !usingSavedSource)
            }
            status = readingStatus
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

    private func finishRegionPreview() {
        guard queue.mode == .game || activeGame.remotePlay else {
            regionPreview.stop()
            return
        }
        if let prepared = regionPreview.finishForCapture() {
            preparedRecognition = Task { prepared }
        }
    }

    private func previewRegion(source prepare: @escaping @MainActor () async throws -> CaptureSource) {
        regionPreview.start(makeStream: { [weak self, game = activeGame, detectSpeakers = queue.mode == .game, characters] deliver in
            let source = try await prepare()
            try Task.checkCancellation()
            let prepared = await self?.preparedRecognition?.value
            try Task.checkCancellation()
            self?.preparedRecognition = nil
            return try ScreenRegionPreview(source: source, game: game, detectSpeakers: detectSpeakers,
                                           characters: characters, prepared: prepared, deliver: deliver)
        }, display: { [weak self] message in
            guard let self else { return }
            selector.showPreview(message.localized(in: interfaceLanguage))
        })
    }

    func receive(_ frame: SubtitleFrame, at time: TimeInterval) {
        queue.observeDialogue(frame.hasDialogue, at: time, backgroundRole: backgroundPriority)
        var corrections: [String] = []
        for var line in frame.speakerCorrections {
            if preparedReply?.subtitle.occurrenceID == line.occurrenceID { cancelPreparedReply() }
            let character = resolveDialogueCharacter(&line)
            queue.correctQueuedSpeaker(with: line)
            corrections.append(collectDialogue(line, character: character, speakerOnly: true).caption)
        }
        if !corrections.isEmpty { subtitle = corrections.joined(separator: "\n") }
        guard !frame.subtitles.isEmpty else { return }
        if frame.subtitles.contains(where: { !$0.isObjective }) { prewarmCaptureVoices(duringDialogueAt: time) }
        var captions = [String]()
        for captured in frame.subtitles {
            var dialogue = captured
            let isStray = settleLanguage(of: &dialogue, at: time)
            let character = resolveDialogueCharacter(&dialogue)
            if !dialogue.isObjective {
                dialogue = collectDialogue(dialogue, character: character)
            }
            captions.append(dialogue.caption)
            guard !isStray, canSpeak(dialogue) else { continue }
            if captured.speakerLabel != nil && (queue.mode != .game || character?.status == .blocked) {
                dialogue.speakerLabel = nil
                dialogue.detectedSpeakerLabel = nil
                if dialogue.text == captured.text {
                    dialogue.text = CharacterDialogue.speechText(captured.caption)
                }
            }
            var line = scene.observe(dialogue, at: time)
            if activeGame.libraryOnly == true {
                if let id = line.occurrenceID, libraryQueuedOccurrences.contains(id) { continue }
                if line.fullDialogue != nil, let whole = line.catalogueText { line.text = whole }
                guard savedAudio(for: line) != nil else { continue }
                if let id = line.occurrenceID { libraryQueuedOccurrences.insert(id) }
            } else if availableSpeakers(for: line.language).isEmpty, savedAudio(for: line) == nil {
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
            if queue.mode == .game && queueMonitor == nil {
                updatePace(at: ProcessInfo.processInfo.systemUptime, elapsed: 0.05)
            }
            startQueueMonitor()
        } else {
            playNext()
        }
    }

    /// Returns true for a sign or misread text in the middle of a Russian dialogue. It stays in the history but is not spoken.
    private func settleLanguage(of line: inout SubtitleLine, at time: TimeInterval) -> Bool {
        guard queue.mode == .game, !line.isObjective else { return false }
        let text = line.fullDialogue ?? line.text
        switch dialogueLanguage.read(line, at: time, isRussianGameText: {
            (try? dialogueStore(for: activeGame.id).isGameText(text, language: .russian)) == true
        }) {
        case .asDetected: return false
        case .russian:
            line.language = .russian
            if let text = DialogueLanguage.cyrillicHesitation(line.text) {
                line.originalCaption = line.caption
                line.text = text
                line.fullDialogue = line.fullDialogue.map { DialogueLanguage.cyrillicHesitation($0) ?? $0 }
            }
            return false
        case .stray: return true
        }
    }

    private func resolveDialogueCharacter(_ dialogue: inout SubtitleLine) -> GameCharacter? {
        guard dialogue.speakerLabel != nil, queue.mode == .game else { return nil }
        dialogue.characterProfile = characters.profile
        var character = characters.entry(for: dialogue)
        if (character == nil || character?.isHidden == true), characters.discover(dialogue) {
            workspace.save(to: defaults)
            character = characters.entry(for: dialogue)
        }
        if let character { dialogue.speakerLabel = character.label }
        return character
    }

    var canReplaySubtitle: Bool {
        guard let last = queue.lastCompleted, canSpeak(last) else { return false }
        return activeGame.libraryOnly != true || savedAudio(for: last) != nil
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
        // The synthesis layer rechecks the chosen voice and file key after
        // priority, replay, corrections and expiry have run at dequeue.
        preparedReply = nil
        let speakers = selectableSpeakers
        let libraryOnly = activeGame.libraryOnly == true
        // Reuse successful lookups within this dequeue only. Profile or track choices
        // can change while the preceding line is playing.
        var recordings: [UUID: DialogueCachedTrack] = [:]
        let base = sliderSpeed
        let now = ProcessInfo.processInfo.systemUptime
        expireQueuedDialogue(at: now)
        guard let item = queue.next(at: now, baseSpeed: base, backgroundRole: backgroundPriority,
                                    priorityReply: prioritizeCast ? characters.isPriorityReply : nil, startup: { line in
            if libraryOnly { return 0.01 }
            let available = speakers.filter { $0.language == line.language }
            let fallback = voiceSettings.speaker(for: line.language, available: available)
            let speaker = characters.voice(for: line, available: available, fallback: fallback) ?? fallback
            guard let backend = speaker?.backend else { return 0.13 }
            if let observed = warmStartSeconds[backend] { return observed }
            switch backend {
            case .silero: return 0.04
            case .voxcpm2: return 0.50
            default: return 0.13
            }
        }, where: { line in
            guard canSpeak(line) else { return false }
            if !libraryOnly && speakers.contains(where: { $0.language == line.language }) { return true }
            if libraryOnly, let id = line.occurrenceID, recordings[id] != nil { return true }
            guard let track = savedAudio(for: line) else { return false }
            if libraryOnly, let id = line.occurrenceID { recordings[id] = track }
            return true
        }) else {
            resetPace()
            return
        }
        if queue.count > 0 { startQueueMonitor() }
        speak(item.subtitle.text.replacingOccurrences(of: "\n", with: " "), language: item.subtitle.language,
              item: item, recording: item.subtitle.occurrenceID.flatMap { recordings[$0] })
    }

    private func expireQueuedDialogue(at time: TimeInterval) {
        guard let deadline = queue.dialogueDeadline, time >= deadline else { return }
        let count = queue.discardExpiredDialogue(at: time)
        Self.speechTiming.info("event=expired_game_dialogue count=\(count)")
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
        let interval: Duration = queue.mode == .game ? .milliseconds(50) : .milliseconds(100)
        queueMonitor = Task { @MainActor [weak self] in
            var lastTick = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.expireQueuedDialogue(at: now)
                if let deadline = self.queue.silenceDeadline, now >= deadline {
                    self.queue.expireSilentDialogue(at: now, backgroundRole: self.backgroundPriority)
                }
                self.updatePace(at: now, elapsed: now - lastTick)
                lastTick = now
            }
        }
    }

    private func cancelPreparedReply() {
        preparedReply = nil
        voice.cancelNext()
    }

    private func updatePace(at now: TimeInterval, elapsed: TimeInterval) {
        let profile = VoiceSpeedProfile(backend: voice.activeBackend, inGame: queue.mode == .game)
        guard let item = currentSubtitle, !item.isReplay, profile == .standard else { return }
        let remaining = voice.remainingNormalSeconds(estimate: item.estimatedSeconds)
        if queue.mode == .game { prepareReply(remaining: remaining) }
        pace.advance(remainingSeconds: remaining, queue: queue,
                     base: voice.activeTuning.playbackRate(base: voiceSettings.speed(for: profile)),
                     elapsed: elapsed, at: now, nextDuration: preparedReply == nil ? nil : voice.nextDuration,
                     backgroundRole: voice.isSpeakingInBackground ? nil : backgroundPriority)
        voice.setReplyWaiting(pace.replyWaiting)
        voice.updatePlaybackSpeed(currentPlaybackSpeed())
    }

    private func prepareReply(remaining: TimeInterval) {
        let next = queue.nextForPreparation
        if let preparedReply {
            if preparedReply.enqueuedAt == next?.enqueuedAt && preparedReply.subtitle == next?.subtitle { return }
            cancelPreparedReply()
        }
        guard let next, remaining > 0.08, activeGame.libraryOnly != true, voice.canPrepareNext else { return }
        // Try a given head once, including a cache hit or unsupported voice.
        preparedReply = next
        let line = next.subtitle
        guard canSpeak(line), !characters.isBackgroundRole(line), savedAudio(for: line) == nil else { return }
        let installed = availableSpeakers(for: line.language)
        let fallback = voiceSettings.speaker(for: line.language, available: installed)
        guard let speaker = characters.voice(for: line, available: installed, fallback: fallback) ?? fallback,
              speaker.backend == .silero else { return }
        let request = DialogueAudioRequest(text: line.text.replacingOccurrences(of: "\n", with: " "),
                                           speaker: speaker, catalogueText: line.catalogueText)
        guard preferredRecording(for: request, character: characters.entry(for: line)) == nil else { return }
        voice.prepareNext(request, in: dialogueFiles.audio(for: activeGame.id))
    }

    private func resetPace() {
        cancelPreparedReply()
        queueMonitor?.cancel()
        queueMonitor = nil
        pace = SubtitlePace()
        if acceleratedRate != nil { acceleratedRate = nil }
    }

    private func preferredRecording(for route: DialogueAudioRequest, character: GameCharacter?) -> DialogueCachedTrack? {
        guard let text = route.catalogueText, let store = try? dialogueStore(for: activeGame.id),
              let track = try? store.preferredTrack(catalogueText: text, spokenText: route.text,
                                                    originalSpeakerID: route.speaker.rawValue, language: route.speaker.language,
                                                    previousDialogue: route.previousDialogue, compactPauses: route.compactPauses,
                                                    characterID: character?.status == .blocked ? nil : character?.id),
              FileManager.default.fileExists(atPath: trackURL(track, profileID: activeGame.id).path) else { return nil }
        return track
    }

    private func speak(_ line: String, language: AppLanguage, item: SubtitleQueue.Item? = nil,
                       recording: DialogueCachedTrack? = nil,
                       override: SubtitleSpeaker? = nil, previewInBackground: Bool = false,
                       tuningOverride: VoiceTuning? = nil, auditionID: UUID? = nil) {
        let installed = availableSpeakers(for: language)
        let fallback = voiceSettings.speaker(for: language, available: installed)
        let routed = item.flatMap { characters.voice(for: $0.subtitle, available: installed, fallback: fallback) }
        let imported = recording ?? item.flatMap { savedAudio(for: $0.subtitle) }
        if item != nil, activeGame.libraryOnly == true, imported == nil {
            playNext()
            return
        }
        guard let requestedSpeaker = override ?? routed ?? fallback ?? imported?.speaker else {
            cancelPreparedReply()
            return
        }
        let character = item.flatMap { characters.entry(for: $0.subtitle) }
        let catalogueText = item?.subtitle.catalogueText
        let route = DialogueAudioRequest(text: line, speaker: requestedSpeaker, previousDialogue: item?.subtitle.previousDialogue,
                                         compactPauses: queue.mode == .game, catalogueText: catalogueText)
        let preferred = imported ?? preferredRecording(for: route, character: character)
        let speaker = preferred?.speaker ?? requestedSpeaker
        let tuning = tuningOverride ?? preferred?.tuning ?? character?.tuning(for: speaker) ?? activeGame.tuning(for: speaker)
        let speedProfile = VoiceSpeedProfile(backend: speaker.backend, inGame: queue.mode == .game)
        currentSubtitle = item
        if speedProfile != .standard {
            pace = SubtitlePace()
        }
        let requestedAt = ProcessInfo.processInfo.systemUptime
        let workerReady = voice.isWorkerReady(speaker.backend)
        let session = sessionID
        let background = item.map { characters.isBackgroundRole($0.subtitle) } ?? previewInBackground
        let speed = currentPlaybackSpeed(profile: speedProfile, tuning: tuning)
        let finishTurn: (BilingualText?, Bool) -> Void = { [weak self] error, skipped in
            guard let self, self.sessionID == session else { return }
            self.currentSubtitle = nil
            if let auditionID {
                if self.voiceAudition?.id == auditionID {
                    self.voiceAudition = error.map { VoiceAudition(id: auditionID, error: $0) }
                }
            } else if let error {
                self.status = error
            } else if let item, !skipped {
                self.queue.didFinish(item)
            }
            if self.queue.hasPending {
                Task { @MainActor [weak self] in self?.playNext() }
            } else {
                self.resetPace()
            }
        }
        let finished: (BilingualText?) -> Void = { finishTurn($0, false) }
        let reportTiming: (TimeInterval, TimeInterval) -> Void = { [weak self] receivedAt, scheduledAt in
            guard let self, let item, !item.isReplay, let source = self.voice.playbackSource else { return }
            let captureMS = Int((item.enqueuedAt - item.observedAt) * 1000)
            let queueMS = Int((requestedAt - item.enqueuedAt) * 1000)
            let firstPCM = Int((receivedAt - requestedAt) * 1000)
            let scheduleMS = Int((scheduledAt - receivedAt) * 1000)
            if source == .synthesis, workerReady {
                let sample = min(1, scheduledAt - requestedAt)
                let previous = self.warmStartSeconds[speaker.backend] ?? sample
                self.warmStartSeconds[speaker.backend] = previous * 0.75 + sample * 0.25
            }
            let route = source.rawValue
            let occurrence = item.subtitle.occurrenceID?.uuidString ?? "none"
            let kind = item.subtitle.isObjective ? "objective" : "dialogue"
            Self.speechTiming.info("voice=\(speaker.rawValue, privacy: .public) capture_ms=\(captureMS) queue_ms=\(queueMS) first_pcm_ms=\(firstPCM) schedule_ms=\(scheduleMS) route=\(route, privacy: .public) kind=\(kind, privacy: .public) worker_ready=\(workerReady, privacy: .public) occurrence=\(occurrence, privacy: .public)")
        }
        if let preferred {
            voice.playCachedAudio(at: trackURL(preferred, profileID: activeGame.id), speaker: speaker, settings: voiceSettings,
                                  speed: speed, tuning: tuning, background: background, onFirstBuffer: reportTiming,
                                  completion: finished)
            return
        }
        let automaticDialogue = item?.isReplay == false && item?.subtitle.isObjective == false
        let compactPauses = queue.mode == .game && (speaker.backend != .silero || automaticDialogue)
        voice.speak(line, speaker: speaker, settings: voiceSettings, speed: speed, tuning: tuning,
                    previousDialogue: item?.subtitle.previousDialogue, compactPauses: compactPauses, background: background,
                    cacheDirectory: item?.subtitle.isObjective == false ? dialogueFiles.audio(for: activeGame.id) : nil,
                    catalogueText: catalogueText, onSkipped: item == nil ? nil : { finishTurn(nil, true) },
                    onFirstBuffer: reportTiming, completion: finished)
    }
}

extension Reader {
    func dialogueStore(for profileID: UUID) throws -> DialogueStore {
        guard gameProfiles.contains(where: { $0.id == profileID }) else { throw CancellationError() }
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

    private func collectDialogue(_ captured: SubtitleLine, character: GameCharacter?, speakerOnly: Bool = false) -> SubtitleLine {
        let profileID = activeGame.id
        let session = historySessionID
        let occurrence = captured.occurrenceID ?? UUID()
        let raw = captured.fullDialogue ?? captured.text
        let speaker = captured.detectedSpeakerLabel ?? captured.speakerLabel
        let date = Date()
        var line = captured
        line.occurrenceID = occurrence
        do {
            let store = try dialogueStore(for: profileID)
            let final: String
            do { final = speakerOnly ? raw : try store.correctedText(raw, language: captured.language) }
            catch { reportDialogueError(error); final = raw }
            line.catalogueText = final
            if !speakerOnly {
                line.scenes = dialogueScenes.observe(final, scenes: (try? store.scenes(for: final, language: captured.language)) ?? [],
                                                     at: ProcessInfo.processInfo.systemUptime)
            }
            if final != raw {
                line.text = captured.speechAfterCorrection(final)
                line.originalCaption = line.speakerLabel.map { $0 + ": " + final } ?? final
            }
            let files = dialogueFiles
            files.writes.async { [weak self] in
                guard files.acceptsOccurrence(occurrence) else { return }
                do {
                    let characterID = character?.status == .blocked ? nil : character?.id
                    if speakerOnly {
                        guard let speaker, try store.correctSpeaker(sessionID: session, occurrenceID: occurrence,
                                                                    language: captured.language, characterID: characterID,
                                                                    rawSpeaker: speaker, rawCaption: captured.caption) else { return }
                    } else {
                        try store.record(sessionID: session, occurrenceID: occurrence, date: date, rawText: raw,
                                         finalText: final, language: captured.language, characterID: characterID,
                                         rawSpeaker: speaker, rawCaption: captured.caption)
                    }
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

    func syncCharactersFromTSV(profileID: UUID, language: AppLanguage? = nil) async throws -> (found: Int, shown: Int, explorer: Int, history: Int) {
        guard activeGame.id == profileID, importingDialogue.insert(profileID).inserted else { throw CancellationError() }
        defer { importingDialogue.remove(profileID) }
        let store = try dialogueStore(for: profileID)
        let directoryURL = dialogueFiles.directory(for: profileID).appendingPathComponent(DialogueSpeakerDirectory.filename)
        let (directory, eligibleExplorer, historyEvidence, importedIDs) = try await Task.detached(priority: .utility) {
            let directory = try DialogueSpeakerDirectory.load(from: directoryURL)
            let explorer = try directory.map { try store.verifiedExplorerRows($0, language: language) }
            return (directory, explorer, try DialogueStore.historySpeakerEvidence(file: store.file), try store.importedCharacterIDs(language: language))
        }.value
        try Task.checkCancellation()
        guard activeGame.id == profileID else { throw CancellationError() }
        let game = activeGame.rosterKey
        var library = characters
        let previous = library.games[game] ?? [:]
        var directoryIDs: [DialogueSpeakerDirectory.Key: String] = [:]
        for item in directory?.names ?? [] where language == nil || item.language == language {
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
            guard language == nil || evidence.row.language == language, let character = evidence.verifiedCharacter(in: library, game: game, directoryOwners: directoryOwners)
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
            try store.refreshSpeakerOverlays(explorer: explorer, history: history, language: language)
        }.value
        dialogueLibraryDidChange(profileID: profileID)
        return (ids.count, shown, linked.explorer, linked.history)
    }

    func resetCharacterSettings(profileID: UUID, language: AppLanguage? = nil) -> Int {
        guard activeGame.id == profileID else { return 0 }
        var library = characters
        let changed = library.resetCharacterSettings(in: activeGame.rosterKey, language: language)
        if changed > 0 {
            characters = library
            workspace.save(to: defaults)
            refreshCharacterPlayback()
            dialogueLibraryDidChange(profileID: profileID)
        }
        return changed
    }

    func removeAllCharacters(profileID: UUID, language: AppLanguage? = nil) throws -> Int {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard !importingDialogue.contains(profileID) else { throw Self.catalogueBusy }
        let count = characters.removeAllCharacters(in: activeGame.rosterKey, language: language)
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
        let tuning = character.tuning(for: speaker) ?? activeGame.tuning(for: speaker)
        let requests = try await Task.detached(priority: .utility) {
            let custom = try store.customTracks(forOriginalSpeaker: speaker.rawValue, language: language)
            let overrides = Dictionary(grouping: custom.filter {
                ($0.characterID == nil || $0.characterID == characterID) && $0.previousDialogue == nil && FileManager.default.fileExists(atPath: audio.appendingPathComponent($0.key + ".pcm").path)
            }, by: \.catalogueText)
            return try store.preparationPhrases(characterID: characterID).filter { $0.language == language }.compactMap { phrase -> DialogueAudioRequest? in
                let request = DialogueAudioRequest(text: phrase.text.replacingOccurrences(of: "\n", with: " "), speaker: speaker,
                                                   compactPauses: compact, tuning: tuning, catalogueText: phrase.text)
                if overrides[phrase.text]?.contains(where: { $0.spokenText == request.text && ($0.isImported || $0.compactPauses == request.compactPauses) }) == true {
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
    func exportGamePackage(profileID: UUID, options: ProfileExportOptions = .full, to destination: URL) async throws {
        guard !importingDialogue.contains(profileID) else {
            throw BilingualText("Wait for the TSV import to finish.", "Дождись завершения импорта TSV.")
        }
        let store = try dialogueStore(for: profileID)
        guard let game = gameProfiles.first(where: { $0.id == profileID }) else { throw CancellationError() }
        let audio = dialogueFiles.audio(for: profileID)
        let speakerDirectory = dialogueFiles.directory(for: profileID).appendingPathComponent(DialogueSpeakerDirectory.filename)
        for attempt in 0...1 {
            let roster = characters.roster(for: game.rosterKey)
            let transfer = options.transfer(game: game, roster: roster)
            let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: snapshot) }
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                dialogueFiles.writes.async { done.resume(with: Result { try store.backup(to: snapshot) }) }
            }
            do {
                try await Task.detached(priority: .utility) {
                    try options.filter(snapshot: snapshot)
                    try GameProfilePackage.export(transfer, snapshot: snapshot, audio: audio,
                                                  speakerDirectory: speakerDirectory, options: options, to: destination)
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
                           destination: UUID, options: ProfileExportOptions = .full, reading: Bool = true,
                           readyProfileID: String? = nil) async throws {
        guard case .fullProfile(let copy) = transfer else {
            throw BilingualText("Choose a full profile package.", "Выбери полную копию игрового профиля.")
        }
        func canInstall() -> Bool {
            !Task.isCancelled && !isPickingSource && activeGame.id == destination
                && (readyProfileID.map { id in !gameProfiles.contains { $0.readyProfileID == id } } ?? true)
        }
        guard canInstall() else { throw CancellationError() }
        let id = UUID()
        let directory = dialogueFiles.directory(for: id)
        let job = Task.detached(priority: .utility) {
            try GameProfilePackage.restore(from: package, expected: transfer, roster: roster, options: options, to: directory)
        }
        try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        guard canInstall() else {
            try FileManager.default.removeItem(at: directory)
            throw CancellationError()
        }
        var template = copy.template(options: options, reading: reading)
        template.readyProfileID = readyProfileID
        importGameCopy(template, roster: roster, id: id)
    }

    func mergeGameProfile(_ document: ImportDocument, into id: UUID, options: ProfileExportOptions,
                          reading: Bool, plan: RosterImportPlan, packRule: SpeakerRule? = nil,
                          replacing: [RecordingConflict] = []) async throws -> Int {
        guard let game = gameProfiles.first(where: { $0.id == id }), let roster = plan.roster,
              !isPickingSource else { throw CancellationError() }
        guard importingDialogue.insert(id).inserted else { throw Self.catalogueBusy }
        defer { importingDialogue.remove(id) }
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staging) }
        var skipped = 0
        if let package = document.packageURL, case .fullProfile(let copy) = document.file,
           options.recordings || options.catalogue || options.history {
            let store = try dialogueStore(for: id)
            let ids = plan.characterIDs
            try await Task.detached(priority: .userInitiated) {
                try GameProfilePackage.restore(from: package, expected: document.file, roster: copy.roster,
                                               options: options, to: staging)
            }.value
            skipped = try await dialogueFiles.perform {
                try store.mergeProfile(from: staging, characterIDs: ids, replacing: options.recordings ? replacing : [])
            }
        }
        if options.characters {
            // Keep local edits and any speakers detected while staging the import.
            var merged = roster
            let local = characters.roster(for: game.rosterKey)
            let byID = Dictionary(uniqueKeysWithValues: local.characters.map { ($0.id, $0) })
            merged.characters = roster.characters.map { entry in
                guard var current = byID[entry.id] else { return entry }
                current.aliases = entry.aliases
                return current
            }
            let known = Set(merged.characters.map(\.id))
            merged.characters += local.characters.filter { !known.contains($0.id) }
            merged.defaultVoices = local.defaultVoices
            if case .fullProfile(let copy) = document.file {
                merged.defaultVoices.merge(copy.roster.defaultVoices) { current, _ in current }
            }
            characters.installRoster(merged, for: game.rosterKey)
        }
        if case .fullProfile(let copy) = document.file {
            if activeGame.id == id && (reading || options.screen) { stop(prepareForNextStart: false) }
            workspace.applyImportedSettings(copy.profile, to: id, reading: reading, screen: options.screen)
        } else if let packRule {
            var updated = game
            updated.rule = packRule
            workspace.applyImportedSettings(updated, to: id, reading: true, screen: false)
        }
        workspace.save(to: defaults)
        if activeGame.id == id {
            if reading {
                queue = SubtitleQueue(mode: activeGame.mode)
                reloadProfileVoices()
                voice.setVolume(voiceSettings)
            }
            capture?.updateCharacterAliases(characters.speakerAliases())
            refreshCharacterPlayback()
            refreshRecognitionReadiness()
            dialogueLibraryDidChange(profileID: id)
        }
        return skipped
    }
}

extension Reader {
    func savedAudio(for line: SubtitleLine) -> DialogueCachedTrack? {
        guard let text = line.catalogueText,
              text.split(whereSeparator: \.isWhitespace) == line.text.split(whereSeparator: \.isWhitespace),
              let store = try? dialogueStore(for: activeGame.id) else { return nil }
        let imported = (try? store.importedTracks(for: text, language: line.language, scenes: line.scenes)) ?? []
        if let track = imported.first(where: {
            $0.isImported && FileManager.default.fileExists(atPath: trackURL($0, profileID: activeGame.id).path)
        }) { return track }

        let character = characters.entry(for: line)
        let gender = character.flatMap { characters.effectiveGender($0, in: activeGame.rosterKey) }
        let assigned = character?.voiceID ?? gender.flatMap { characters.defaultVoiceID($0, language: line.language) }
        let desired = assigned ?? (line.language == .russian ? activeGame.settings.russianVoiceID : activeGame.settings.englishVoiceID)
        if activeGame.libraryOnly == true {
            return (try? store.libraryRecordings(for: text, language: line.language, characterID: character?.id,
                                                 preferredVoice: desired))?.first {
                FileManager.default.fileExists(atPath: trackURL($0, profileID: activeGame.id).path)
            }
        }
        let available = availableSpeakers(for: line.language)
        guard !available.contains(where: { $0.rawValue == desired }),
              let track = try? store.soleFullRecording(for: text, language: line.language, characterID: character?.id),
              available.isEmpty || track.originalSpeakerID == desired || track.speaker.rawValue == desired,
              FileManager.default.fileExists(atPath: trackURL(track, profileID: activeGame.id).path) else { return nil }
        return track
    }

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

    func checkTrackAction(profileID: UUID, allowsReading: Bool = false) throws {
        guard activeGame.id == profileID else { throw CancellationError() }
        guard allowsReading || !isRunning, !isBusy, !isPreparingCapture, preparationID == nil else { throw Self.trackBusy }
    }

    func playCachedAudio(_ track: DialogueCachedTrack, profileID: UUID, phrase: DialoguePhrase? = nil) throws {
        try checkTrackAction(profileID: profileID, allowsReading: true)
        let url = trackURL(track, profileID: profileID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BilingualText("This recording is missing. Regenerate it to listen.", "Файл дорожки отсутствует. Пересоздай её для прослушивания.")
        }
        if let audition = voiceAudition { stopVoiceAudition(audition.id) }
        cachedPlaybackError = nil
        playingTrackKey = track.key
        let tuning = track.tuning ?? phrase.map { trackTuning(for: track.speaker, phrase: $0) } ?? activeGame.tuning(for: track.speaker)
        let speedProfile = VoiceSpeedProfile(backend: track.speaker.backend, inGame: queue.mode == .game)
        trackPlayer.playCachedAudio(at: url, speaker: track.speaker, settings: voiceSettings,
                              speed: tuning.playbackRate(base: voiceSettings.speed(for: speedProfile)), tuning: tuning) { [weak self] error in
            guard let self, self.activeGame.id == profileID, self.playingTrackKey == track.key else { return }
            self.playingTrackKey = nil
            self.cachedPlaybackError = error
        }
    }

    func stopCachedAudio() {
        if playingTrackKey != nil { trackPlayer.stop() }
        playingTrackKey = nil
        cachedPlaybackError = nil
    }

    func deleteCachedAudio(_ track: DialogueCachedTrack, for phrase: DialoguePhrase? = nil, profileID: UUID) async throws {
        try checkTrackAction(profileID: profileID, allowsReading: true)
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

    func trackTuning(for speaker: SubtitleSpeaker, phrase: DialoguePhrase) -> VoiceTuning {
        if phrase.speakers.count == 1, let id = phrase.speakers.first?.characterID,
           let value = characters.games[activeGame.rosterKey]?[id]?.tuning(for: speaker) { return value }
        return activeGame.tuning(for: speaker)
    }

    func defaultTrackSpeaker(for phrase: DialoguePhrase, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let fallback = voiceSettings.speaker(for: phrase.language, available: available)
        guard phrase.speakers.count == 1, let id = phrase.speakers.first?.characterID,
              let character = characters.games[activeGame.rosterKey]?[id] else { return fallback }
        return characters.voice(for: character, in: activeGame.rosterKey, available: available, fallback: fallback)
    }

    private func editedTrackRequest(for phrase: DialoguePhrase, replacing previous: DialogueCachedTrack?,
                                    speaker: SubtitleSpeaker, tuning: VoiceTuning, profileID: UUID) throws -> DialogueAudioRequest {
        try checkTrackAction(profileID: profileID)
        guard speaker.language == phrase.language, availableSpeakers(for: phrase.language).contains(speaker), tuning.isValid else {
            throw BilingualText("Choose an installed voice for this subtitle language.", "Выбери установленный голос для языка реплики.")
        }
        if let previous, previous.catalogueText != phrase.text || previous.speaker.language != phrase.language { throw CancellationError() }
        let text = previous?.spokenText ?? phrase.text.replacingOccurrences(of: "\n", with: " ")
        return DialogueAudioRequest(text: text, speaker: speaker, previousDialogue: previous?.previousDialogue,
                                    compactPauses: previous?.compactPauses ?? (queue.mode == .game),
                                    tuning: tuning, catalogueText: phrase.text)
    }

    func auditionTrack(for phrase: DialoguePhrase, replacing previous: DialogueCachedTrack?, speaker: SubtitleSpeaker,
                       tuning: VoiceTuning, profileID: UUID, id: UUID) throws {
        let request = try editedTrackRequest(for: phrase, replacing: previous, speaker: speaker, tuning: tuning, profileID: profileID)
        stopCachedAudio()
        if let audition = voiceAudition { stopVoiceAudition(audition.id) }
        voiceAudition = VoiceAudition(id: id)
        let speedProfile = VoiceSpeedProfile(backend: speaker.backend, inGame: queue.mode == .game)
        voice.speak(request, settings: voiceSettings, speed: tuning.playbackRate(base: voiceSettings.speed(for: speedProfile)),
                    tuning: tuning) { [weak self] error in
            guard let self, self.voiceAudition?.id == id else { return }
            self.voiceAudition = error.map { VoiceAudition(id: id, error: $0) }
        }
    }

    func generateCachedAudio(for phrase: DialoguePhrase, replacing previous: DialogueCachedTrack?, speaker: SubtitleSpeaker,
                             tuning: VoiceTuning, profileID: UUID) async throws {
        let request = try editedTrackRequest(for: phrase, replacing: previous, speaker: speaker, tuning: tuning, profileID: profileID)
        guard previous?.isImported != true else { throw CancellationError() }
        let installed = availableSpeakers(for: phrase.language)
        let store = try dialogueStore(for: profileID)
        let files = dialogueFiles
        let jobID = UUID()
        preparationID = jobID
        defer { if preparationID == jobID { preparationID = nil } }
        stopCachedAudio()
        if let audition = voiceAudition { stopVoiceAudition(audition.id) }
        let text = previous?.spokenText ?? phrase.text.replacingOccurrences(of: "\n", with: " ")
        let compact = previous?.compactPauses ?? (queue.mode == .game)
        let originalSpeaker = defaultTrackSpeaker(for: phrase, available: installed) ?? speaker
        let naturalRequest = DialogueAudioRequest(text: text, speaker: originalSpeaker, compactPauses: compact,
                                                  tuning: trackTuning(for: originalSpeaker, phrase: phrase))
        let route: String
        if let previous { route = previous.routeKey }
        else {
            route = try await voice.naturalCacheKey(for: naturalRequest)
        }
        let key = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let owner = phrase.speakers.count == 1 ? phrase.speakers.first?.characterID : nil
        let personal = owner.flatMap { characters.games[activeGame.rosterKey]?[$0]?.tuning(for: speaker) }
        let replacement = DialogueCachedTrack(key: key, routeKey: route, catalogueText: phrase.text,
                                              spokenText: previous?.spokenText ?? naturalRequest.text, speaker: speaker,
                                              previousDialogue: previous?.previousDialogue,
                                              compactPauses: previous?.compactPauses ?? naturalRequest.compactPauses,
                                              tuning: tuning, originalSpeakerID: previous?.originalSpeakerID ?? originalSpeaker.rawValue,
                                              characterID: previous?.characterID ?? (personal == nil ? nil : owner))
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
