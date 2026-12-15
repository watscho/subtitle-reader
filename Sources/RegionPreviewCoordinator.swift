import ScreenCaptureKit

@MainActor
protocol RegionPreviewStream {
    func start() async throws
    func stop() async
}

/// Owns the OCR preview of the selected rectangle. The full-window image is owned by RegionSelector.
@MainActor
final class RegionPreviewCoordinator {
    typealias Delivery = @MainActor (Result<String, Error>) -> Void

    private var request: UUID?
    private var starting: Task<Void, Never>?
    private var active: RegionPreviewStream?

    @discardableResult
    func start(makeStream: @escaping @MainActor (@escaping Delivery) async throws -> RegionPreviewStream,
               display: @escaping @MainActor (BilingualText) -> Void) -> Task<Void, Never> {
        stop()
        let id = UUID()
        request = id
        let deliver: Delivery = { [weak self] result in
            guard let self, request == id else { return }
            switch result {
            case .success(let text):
                display(text.isEmpty ? BilingualText("No subtitles yet. Wait for a line or redraw the region.",
                                                      "Субтитры пока не найдены. Дождись реплики или выдели область заново.")
                                     : BilingualText(text, text))
            case .failure(let error):
                stop()
                display((error as? BilingualText) ?? BilingualText(error.localizedDescription, error.localizedDescription))
            }
        }
        let task = Task {
            defer { if request == id { starting = nil } }
            do {
                try Task.checkCancellation()
                let stream = try await makeStream(deliver)
                try Task.checkCancellation()
                try await stream.start()
                // ScreenCaptureKit can finish starting even after the selection was dismissed.
                guard request == id else { await stream.stop(); return }
                active = stream
            } catch {
                deliver(.failure(error))
            }
        }
        starting = task
        return task
    }

    func finishForCapture() -> SubtitleCapture.PreparedRecognition? {
        let prepared = (active as? ScreenRegionPreview)?.finishRecognition()
        stop()
        return prepared
    }

    func stop() {
        request = nil
        starting?.cancel()
        starting = nil
        if let active { Task { await active.stop() } }
        active = nil
    }
}

@MainActor
final class ScreenRegionPreview: RegionPreviewStream {
    private let stream: SCStream
    // SCStream does not own the output for the lifetime of the preview.
    private let capture: SubtitleCapture

    init(source: CaptureSource, game: GameProfile, detectSpeakers: Bool, characters: CharacterLibrary,
         prepared: SubtitleCapture.PreparedRecognition? = nil,
         deliver: @escaping RegionPreviewCoordinator.Delivery) throws {
        capture = try SubtitleCapture(windowRegion: source.windowRegion, detectSpeakers: detectSpeakers,
                                      characterProfile: characters.profile, characterAliases: characters.speakerAliases(),
                                      remotePlay: game.remotePlay, speakerRule: game.rule, recognitionPreset: game.recognitionPreset,
                                      preparedRecognition: prepared,
                                      onFrame: { _, _ in }, onFailure: { message in
            Task { @MainActor in deliver(.failure(message)) }
        }, onPreview: { text in
            Task { @MainActor in deliver(.success(text)) }
        })
        stream = SCStream(filter: source.filter, configuration: source.configuration, delegate: capture)
        try stream.addStreamOutput(capture, type: .screen, sampleHandlerQueue: capture.queue)
    }

    func start() async throws { try await stream.startCapture() }
    func finishRecognition() -> SubtitleCapture.PreparedRecognition? { capture.finishPreview() }
    func stop() async { capture.stopRecognition(); try? await stream.stopCapture() }
}
