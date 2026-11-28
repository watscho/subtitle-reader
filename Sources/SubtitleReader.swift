import AppKit
import ScreenCaptureKit
import SwiftUI

@main
struct SubtitleReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var reader = Reader()

    var body: some Scene {
        let language = reader.interfaceLanguage
        WindowGroup("Subtitle Reader") {
            VStack(alignment: .leading, spacing: 16) {
                Text(language.text("Subtitle Reader", "Озвучка субтитров")).font(.title2).fontWeight(.semibold)
                Text(language.text("Open a game or PS Remote Play and turn on subtitles.", "Открой игру или PS Remote Play и включи субтитры."))
                    .foregroundStyle(.secondary)

                HStack {
                    Button(language.text("Start", "Старт")) { reader.startSavedRegion() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!reader.hasVoices || reader.savedRegion == nil || reader.isBusy || reader.isRunning)
                    Button(reader.savedRegion == nil ? language.text("Select region", "Выбрать область") : language.text("Change region", "Сменить область")) {
                        reader.selectRegion()
                    }
                    .disabled(!reader.hasVoices || reader.isBusy)
                    Button(language.text("Stop", "Стоп")) { reader.stop() }
                        .disabled(!reader.isRunning)
                    Button(reader.replayButtonTitle) { reader.repeatLastSubtitle() }
                        .disabled(reader.isBusy || reader.queue.lastCompleted == nil)
                        .help(reader.replayButtonHelp)
                }

                ForEach([AppLanguage.russian, .english], id: \.self) { voiceLanguage in
                    let title = voiceLanguage == .russian
                        ? language.text("Russian voice", "Русский голос")
                        : language.text("English voice", "Английский голос")
                    let testTitle = voiceLanguage == .russian
                        ? language.text("Test Russian voice", "Проверить русский голос")
                        : language.text("Test English voice", "Проверить английский голос")
                    let speakers = reader.availableSpeakers(for: voiceLanguage)
                    HStack {
                        if speakers.isEmpty {
                            Text(title)
                            Text(language.text("Unavailable", "Недоступен")).foregroundStyle(.secondary)
                        } else {
                            Picker(title, selection: Binding(get: { reader.voiceSettings.speaker(for: voiceLanguage) },
                                                            set: reader.setSpeaker)) {
                                ForEach(speakers, id: \.self) { speaker in
                                    Text(speaker.title).tag(speaker)
                                }
                            }
                            .disabled(reader.isBusy)
                            Button { reader.previewVoice(voiceLanguage) } label: {
                                Label(testTitle, systemImage: "speaker.wave.2")
                                    .labelStyle(.iconOnly)
                            }
                            .help(testTitle)
                            .disabled(reader.isBusy || reader.isRunning)
                        }
                    }
                }

                Picker(language.text("Interface language", "Язык интерфейса"),
                       selection: Binding(get: { reader.interfaceLanguage }, set: reader.setInterfaceLanguage)) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.title).tag(language)
                    }
                }
                .disabled(reader.isBusy)

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text(language.text("Speed", "Скорость"))
                        Slider(value: Binding(get: { reader.voiceSettings.speed }, set: reader.setSpeed),
                               in: VoiceSettings.speedRange, step: 0.01) {
                            Text(language.text("Speed", "Скорость"))
                        }
                        Text(reader.voiceSettings.speed.formatted(.number.precision(.fractionLength(2)).locale(language.locale)) + "×")
                            .monospacedDigit()
                    }
                    GridRow {
                        Text(language.text("Volume", "Громкость"))
                        Slider(value: Binding(get: { reader.voiceSettings.volume }, set: reader.setVolume),
                               in: VoiceSettings.volumeRange, step: 0.01) {
                            Text(language.text("Volume", "Громкость"))
                        }
                        Text(reader.voiceSettings.volume.formatted(.percent.precision(.fractionLength(0)).locale(language.locale)))
                            .monospacedDigit()
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(reader.status.localized(in: language)).textSelection(.enabled)
                    Spacer(minLength: 0)
                    if reader.queue.count > 0 {
                        Text(language.text("Queued: \(reader.queue.count)", "В очереди: \(reader.queue.count)")).monospacedDigit()
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                Text(reader.subtitle.isEmpty ? language.text("The latest subtitle appears here", "Здесь появится последняя реплика") : reader.subtitle)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(24)
            .frame(minWidth: 505)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 525, height: 405)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class Reader: ObservableObject {
    @Published private(set) var status = BilingualText("Draw a box around the subtitles.", "Выдели на экране только полосу субтитров.")
    @Published private(set) var interfaceLanguage = AppLanguage.load()
    @Published private(set) var subtitle = ""
    @Published private(set) var isBusy = false
    @Published private(set) var isRunning = false
    @Published private(set) var savedRegion = SavedRegion.load()
    @Published private(set) var voiceSettings = VoiceSettings.load()
    @Published private(set) var queue = SubtitleQueue()

    private let selector = RegionSelector()
    private let voice = SubtitleVoice()
    private var stream: SCStream?
    private var capture: SubtitleCapture?
    private var sessionID = UUID()
    private var previewID = UUID()
    private var activePreview: (stream: SCStream, capture: SubtitleCapture)?
    private var replayHotKey: ReplayHotKey?
    private var currentSubtitle: SubtitleQueue.Item?
    private var pace = SubtitlePace()
    private var paceTask: Task<Void, Never>?

    var replayButtonTitle: String {
        let title = interfaceLanguage.text("Repeat", "Повторить")
        return replayHotKey == nil ? title : "\(title) \(ReplayHotKey.label)"
    }

    var replayButtonHelp: String {
        if replayHotKey == nil { return interfaceLanguage.text("Global shortcut unavailable.", "Глобальное сочетание недоступно.") }
        return interfaceLanguage.text("Repeat the last completed subtitle.", "Повторить последнюю полностью озвученную реплику.")
    }

    var hasVoices: Bool { !voice.availableSpeakers.isEmpty }

    func availableSpeakers(for language: AppLanguage) -> [SubtitleSpeaker] {
        voice.availableSpeakers.filter { $0.language == language }
    }

    init() {
        replayHotKey = ReplayHotKey { [weak self] in self?.repeatLastSubtitle() }
        voice.prewarm()
        if !hasVoices {
            status = BilingualText("Silero voices are missing. Install Subtitle Reader from the full disk image.",
                                   "Голоса Silero отсутствуют. Установи Subtitle Reader из полного образа.")
        } else if savedRegion != nil {
            status = BilingualText("Region saved. Open the game in the same spot and press Start.", "Область сохранена. Открой игру на прежнем месте и нажми «Старт».")
        }
    }

    func startSavedRegion() {
        guard hasVoices, let savedRegion, !isBusy, !isRunning else { return }
        isBusy = true
        subtitle = ""
        status = BilingualText("Starting screen capture…", "Запускаю захват…")
        Task {
            await start(region: savedRegion.frame, expectedSize: savedRegion.displaySize) {
                Self.persistentID(for: $0.displayID) == savedRegion.displayID
            }
        }
    }

    func selectRegion() {
        guard hasVoices, !isBusy, requestCaptureAccess() else { return }
        isBusy = true
        if isRunning || voice.isSpeaking { stop() }
        subtitle = ""
        status = BilingualText("Draw a box around the subtitles.", "Выдели полосу субтитров на экране.")
        selector.show(language: interfaceLanguage, onRedraw: { [weak self] in
            self?.stopRegionPreview()
        }, preview: { [weak self] displayID, region in
            guard let self else { return }
            let id = self.previewID
            Task { @MainActor [weak self] in
                await self?.previewRegion(region, displayID: displayID, id: id)
            }
        }, completion: { [weak self] displayID, region in
            self?.stopRegionPreview()
            Task { @MainActor in
                await self?.start(region: region) { $0.displayID == displayID }
            }
        }, cancel: { [weak self] in
            self?.stopRegionPreview()
            self?.isBusy = false
            self?.status = BilingualText("Selection canceled.", "Выбор отменён.")
        })
    }

    func stop() {
        sessionID = UUID()
        isRunning = false
        queue.clearPending()
        resetPace()
        currentSubtitle = nil
        voice.stop()
        let oldStream = stream
        stream = nil
        capture = nil
        if let oldStream { Task { try? await oldStream.stopCapture() } }
        status = BilingualText("Stopped.", "Остановлено.")
    }

    func previewVoice(_ language: AppLanguage) {
        guard !isBusy, !isRunning, !availableSpeakers(for: language).isEmpty else { return }
        queue.clearPending()
        resetPace()
        voice.stop()
        speak(language.text("Wait. Did you see that? Come on, let's go!",
                            "Подожди. Ты видишь? Давай, поехали!"), language: language)
    }

    func setInterfaceLanguage(_ language: AppLanguage) {
        interfaceLanguage = language
        language.save()
    }

    func setSpeaker(_ speaker: SubtitleSpeaker) {
        guard !isBusy, availableSpeakers(for: speaker.language).contains(speaker) else { return }
        voiceSettings.select(speaker)
        voiceSettings.save()
    }

    func setSpeed(_ speed: Double) {
        voiceSettings.setSpeed(speed)
        voiceSettings.save()
        voice.updatePlaybackSpeed(playbackSpeed)
    }

    func setVolume(_ volume: Double) {
        voiceSettings.setVolume(volume)
        voiceSettings.save()
        voice.setVolume(voiceSettings)
    }

    private func start(region: CGRect, expectedSize: CGSize? = nil,
                       onDisplay matches: (SCDisplay) -> Bool) async {
        defer { isBusy = false }
        guard requestCaptureAccess() else { return }

        let id = UUID()
        sessionID = id
        do {
            let (selection, filter, configuration) = try await Self.captureSource(
                region: region, expectedSize: expectedSize, onDisplay: matches)
            guard sessionID == id else { return }
            let capture = try SubtitleCapture { [weak self] line in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.receive(line)
                }
            } onFailure: { [weak self] message in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.stop()
                    self.status = message
                }
            }
            let stream = SCStream(filter: filter, configuration: configuration, delegate: capture)
            try stream.addStreamOutput(capture, type: .screen, sampleHandlerQueue: capture.queue)
            self.capture = capture
            self.stream = stream
            try await stream.startCapture()
            guard sessionID == id else { return }
            selection.save()
            savedRegion = selection
            isRunning = true
            status = BilingualText("Reading subtitles. Keep the game visible in the selected region.", "Слушаю субтитры. Оставь игру видимой в выбранной области.")
        } catch {
            guard sessionID == id else { return }
            stop()
            status = (error as? BilingualText) ?? BilingualText(error.localizedDescription, error.localizedDescription)
        }
    }

    private func requestCaptureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() { return true }
        status = BilingualText("Allow screen recording in macOS Settings and relaunch the app.", "Разреши запись экрана в настройках macOS и перезапусти приложение.")
        return false
    }

    private func previewRegion(_ region: CGRect, displayID: CGDirectDisplayID, id: UUID) async {
        guard previewID == id else { return }
        do {
            let (_, filter, configuration) = try await Self.captureSource(region: region) {
                $0.displayID == displayID
            }
            guard previewID == id else { return }
            let capture = try SubtitleCapture(onSubtitle: { _ in }, onFailure: { [weak self] message in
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
            let stream = SCStream(filter: filter, configuration: configuration, delegate: capture)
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

    private static func captureSource(region: CGRect, expectedSize: CGSize? = nil,
                                      onDisplay matches: (SCDisplay) -> Bool) async throws
        -> (SavedRegion, SCContentFilter, SCStreamConfiguration) {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: matches) else {
            throw BilingualText("The display is unavailable. Choose the region again.",
                                "Экран недоступен. Выбери область заново.")
        }
        let excluded = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let displaySize = filter.contentRect.size
        let selection = SavedRegion(displayID: persistentID(for: display.displayID),
                                    displaySize: expectedSize ?? displaySize, frame: region)
        guard selection.fits(displaySize: displaySize) else {
            throw BilingualText("The display size changed. Choose the region again.",
                                "Размер экрана изменился. Выбери область заново.")
        }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        let scale = min(max(CGFloat(filter.pointPixelScale), 1), 2)
        configuration.width = max(2, Int(region.width * scale) / 2 * 2)
        configuration.height = max(2, Int(region.height * scale) / 2 * 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return (selection, filter, configuration)
    }

    private static func persistentID(for displayID: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return String(displayID)
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func receive(_ line: SubtitleLine) {
        subtitle = line.text
        guard !availableSpeakers(for: line.language).isEmpty else {
            status = line.language == .russian
                ? BilingualText("Russian voices are missing.", "Русские голоса отсутствуют.")
                : BilingualText("English voices are missing.", "Английские голоса отсутствуют.")
            return
        }
        queue.append(line)
        if voice.isSpeaking {
            startPacing()
        } else {
            playNext()
        }
    }

    func repeatLastSubtitle() {
        guard !isBusy, queue.requestReplay() else { return }
        playNext()
    }

    private func playNext() {
        guard !voice.isSpeaking, let item = queue.next() else { return }
        if queue.count > 0 { startPacing() }
        speak(item.subtitle.text, language: item.subtitle.language, item: item)
    }

    private var playbackSpeed: Double {
        currentSubtitle?.isReplay == false ? pace.speed(base: voiceSettings.speed) : voiceSettings.speed
    }

    private func startPacing() {
        guard paceTask == nil else { return }
        paceTask = Task { @MainActor [weak self] in
            var lastTick = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if let item = self.currentSubtitle, !item.isReplay {
                    let remaining = self.voice.remainingNormalSeconds(estimate: item.estimatedSeconds)
                    self.pace.advance(normalSeconds: remaining + self.queue.pendingSeconds,
                                      base: self.voiceSettings.speed, elapsed: now - lastTick)
                    self.voice.updatePlaybackSpeed(self.playbackSpeed)
                }
                lastTick = now
            }
        }
    }

    private func resetPace() {
        paceTask?.cancel()
        paceTask = nil
        pace = SubtitlePace()
    }

    private func speak(_ line: String, language: AppLanguage, item: SubtitleQueue.Item? = nil) {
        currentSubtitle = item
        voice.speak(line, speaker: voiceSettings.speaker(for: language), settings: voiceSettings,
                    speed: playbackSpeed) { [weak self] error in
            guard let self else { return }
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
