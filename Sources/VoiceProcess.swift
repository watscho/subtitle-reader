import Darwin
import Foundation

@MainActor
final class VoiceProcess {
    enum StartupPhase: Equatable {
        case loading, generating
    }

    enum Event {
        case audio(Data, sampleRate: Double)
        case finished
        case failed
    }

    private struct Request: Encodable {
        let id: UUID
        let text: String
        let speaker: String
        let previousDialogue: String?
        let compactPauses: Bool
        let voiceDirection: String?
    }

    private struct Response: Decodable {
        let id: UUID?
        let pcm: Data?
        let finished: Bool?
        let sampleRate: Double?
        let ready: Bool?
    }

    /// Some models return a complete utterance in a single JSON response. Decode it on the
    /// pipe queue and deliver bounded PCM buffers to the main actor, including on a cache miss.
    private final class OutputDecoder: @unchecked Sendable {
        private var received = Data()

        func append(_ data: Data, deliver: (Response) -> Void) {
            received.append(data)
            while let newline = received.firstIndex(of: 0x0A) {
                let line = received[..<newline]
                let response = try? JSONDecoder().decode(Response.self, from: line)
                received.removeSubrange(...newline)
                guard let response else { continue }
                guard let pcm = response.pcm, !pcm.isEmpty else { deliver(response); continue }
                let maximum = 16_384
                for offset in stride(from: 0, to: pcm.count, by: maximum) {
                    let end = min(offset + maximum, pcm.count)
                    let packet = pcm.count <= maximum ? pcm : pcm.subdata(in: offset..<end)
                    deliver(Response(id: response.id, pcm: packet, finished: false,
                                     sampleRate: response.sampleRate, ready: response.ready))
                }
                if response.finished != false {
                    deliver(Response(id: response.id, pcm: nil, finished: true, sampleRate: nil, ready: nil))
                }
            }
        }
    }

    private let backend: VoiceBackend
    private let installedModels: URL?
    private let developmentRuntime: URL
    private let script: URL?
    private let scheduleIdleCheck: (TimeInterval, DispatchWorkItem) -> Void

    private var runtime: URL {
        Self.resolveRuntime(for: backend, installedModels: installedModels, developmentRuntime: developmentRuntime)
    }

    convenience init(_ backend: VoiceBackend) {
        let bundle = Bundle.main
        if backend == .macos {
            self.init(backend, installedModels: nil, developmentRuntime: bundle.bundleURL,
                      script: bundle.url(forAuxiliaryExecutable: "MacSpeechWorker"))
            return
        }
        let project = bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        let developmentRuntime = backend == .silero ? project.appendingPathComponent(".silero", isDirectory: true)
            : project.appendingPathComponent(".voice-models").appendingPathComponent(backend.rawValue, isDirectory: true)
        let worker = backend == .silero ? "silero_worker" : backend.clonesReference ? "cloning_worker" : "experimental_worker"
        self.init(backend, installedModels: Self.installedModelsDirectory, developmentRuntime: developmentRuntime,
                  script: bundle.url(forResource: worker, withExtension: "py"))
    }

    init(_ backend: VoiceBackend, installedModels: URL?, developmentRuntime: URL, script: URL?,
         scheduleIdleCheck: @escaping (TimeInterval, DispatchWorkItem) -> Void = {
             // An already-idle model whose minute elapses during Mac sleep is due on wake.
             DispatchQueue.main.asyncAfter(wallDeadline: .now() + $0, execute: $1)
         }) {
        self.backend = backend
        self.installedModels = installedModels
        self.developmentRuntime = developmentRuntime
        self.script = script
        self.scheduleIdleCheck = scheduleIdleCheck
    }

    private var process: Process?
    private var processRuntime: URL?
    private var loadedSileroLanguages = Set<AppLanguage>()
    private var input: FileHandle?
    private var output: FileHandle?
    private var pending: (id: UUID, progress: ((StartupPhase) -> Void)?, receive: (Event, @escaping () -> Void) -> Void)?
    private var resumeOutput: (() -> Void)?
    private var timeout: DispatchWorkItem?
    private var idleExpiry: DispatchWorkItem?
    private var idleTrim: DispatchWorkItem?
    // The worker is serial. Its newest submitted request includes all preceding work,
    // even when a soft Silero cancellation has detached the playback callback.
    private var generatingID: UUID?
    private var trimQueued = false
    private var ready = false

    static var installedModelsDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Subtitle Reader").appendingPathComponent("Voice Models")
    }

    static func resolveRuntime(for backend: VoiceBackend, installedModels: URL?, developmentRuntime: URL) -> URL {
        guard let installed = installedModels?.appendingPathComponent(backend.rawValue, isDirectory: true) else { return developmentRuntime }
        if backend == .piper { return installed }
        if !Self.isCompletePack(at: installed, backend: backend),
           AppLanguage.allCases.contains(where: { Self.hasRuntime(at: developmentRuntime, backend: backend, language: $0) }) {
            return developmentRuntime
        }
        return installed
    }

    var availableSpeakers: [SubtitleSpeaker] {
        guard script != nil else { return [] }
        if backend == .macos { return MacSystemVoices.speakers }
        let runtime = runtime
        if backend == .piper {
            let store = PiperVoiceStore(runtime: runtime)
            return store.isRuntimeInstalled ? store.speakers : []
        }
        if backend == .silero, runtime == installedModels?.appendingPathComponent(backend.rawValue, isDirectory: true),
           !Self.isCompletePack(at: runtime, backend: backend) { return [] }
        return SubtitleSpeaker.allCases.filter { speaker in
            speaker.backend == backend && Self.hasRuntime(at: runtime, backend: backend, language: speaker.language)
        }
    }

    var usesInstalledPack: Bool {
        guard let installed = installedModels?.appendingPathComponent(backend.rawValue, isDirectory: true) else { return false }
        return runtime == installed && !availableSpeakers.isEmpty
    }

    private static func isCompletePack(at runtime: URL, backend: VoiceBackend) -> Bool {
        if backend == .silero && FileManager.default.fileExists(atPath: runtime.appendingPathComponent(".single-language").path) {
            return AppLanguage.allCases.contains { hasRuntime(at: runtime, backend: backend, language: $0) }
        }
        return AppLanguage.allCases.allSatisfy { hasRuntime(at: runtime, backend: backend, language: $0) }
    }

    private static func hasRuntime(at runtime: URL, backend: VoiceBackend, language: AppLanguage) -> Bool {
        let files = FileManager.default
        return files.isExecutableFile(atPath: runtime.appendingPathComponent("venv/bin/python").path)
            && modelFiles(for: backend, language: language).allSatisfy {
                files.fileExists(atPath: runtime.appendingPathComponent($0).path)
            }
    }

    private static func modelFiles(for backend: VoiceBackend, language: AppLanguage) -> [String] {
        switch backend {
        case .silero:
            [language == .russian ? "v5_6_ru.pt" : "v3_en.pt"]
        case .terattsv2:
            ["teratts.py", "teratts_ruaccent.py", "unicode_indexer.json", "models/duration_predictor.onnx",
             "models/text_encoder.onnx", "models/sampler_distilled_cfg3_8step.onnx", "models/vocoder.onnx",
             "ruaccent/nn/nn_omograph/turbo3.1/model.onnx"] + ["ru_f1", "ru_f2", "ru_m1", "ru_m5"].flatMap {
                ["styles/\($0)/style_dp.npy", "styles/\($0)/style_ttl.npy"]
            }
        case .kokoro:
            ["kokoro-v1.0.int8.onnx", "voices-v1.0.bin"]
        case .qwen:
            ["model/config.json", "model/model.safetensors", "model/speech_tokenizer/model.safetensors", "reference.wav", "reference.txt"]
        case .qwenDesign:
            ["model/config.json", "model/model.safetensors", "model/speech_tokenizer/model.safetensors"]
        case .voxcpm2:
            ["model/config.json", "model/model.safetensors", "model/tokenizer.json"]
        case .fish:
            ["model/config.json", "model/model.safetensors", "model/codec.safetensors", "model/tokenizer.json", "model/tokenizer_config.json"]
        case .xtts:
            ["config.json", "vocab.json", "model.safetensors"]
        case .f5, .espeech:
            ["vocab.txt", "model.safetensors", "vocos/config.yaml", "vocos/pytorch_model.bin", "teratts_ruaccent.py",
             "ruaccent/nn/nn_omograph/turbo3.1/model.onnx"]
        case .piper:
            ["runtime-ready"]
        case .macos: []
        }
    }

    /// The installer pins every distributed model revision and runtime dependency. Imported
    /// Piper models have immutable voice UUIDs. Include the actual voice assets and worker
    /// as well so custom references, model configurations and changes in delivery invalidate PCM.
    func synthesisAssets(for speaker: SubtitleSpeaker) -> [URL] {
        if backend == .macos { return [script].compactMap { $0 } }
        let runtime = runtime
        var modelNames = Self.modelFiles(for: backend, language: speaker.language)
        if backend == .piper {
            modelNames += ["voices/\(speaker.rawValue)/model.onnx", "voices/\(speaker.rawValue)/model.onnx.json"]
        }
        var files = modelNames.map { runtime.appendingPathComponent($0) }
        guard let script else { return files }
        let resources = script.deletingLastPathComponent()
        var names = ["install_voice_pack.sh"]
        switch backend {
        case .fish, .xtts, .f5, .espeech:
            if backend.clonesReference { names.append("cloning.files") }
            names += ["fish-reference.txt", "fish-\(speaker.rawValue.contains("_female_") ? "female" : "male")-ref.wav"]
        case .voxcpm2 where speaker.language == .english:
            names.append("voxcpm2-\(speaker.rawValue.contains("_female_") ? "female" : "male")-ref.wav")
        case .qwen:
            names += ["qwen-reference-sharp.txt", "qwen-reference-sharp.wav", "qwen-reference-tense.txt", "qwen-reference-tense.wav"]
        default: break
        }
        files += [script] + names.map { resources.appendingPathComponent($0) }
        return files
    }

    var deliveryWorker: (python: URL, script: URL)? {
        script.map { (runtime.appendingPathComponent("venv/bin/python"), $0) }
    }

    var isWarming: Bool { process?.isRunning == true && !ready }
    var isReady: Bool { process?.isRunning == true && ready }
    var isGenerating: Bool { generatingID != nil }
    var releaseOnIdle = false

    private var idleLifetime: TimeInterval = 60
    private var idleSince = Date()

    func setIdleLifetime(_ seconds: TimeInterval) {
        guard seconds != idleLifetime else { return }
        idleLifetime = seconds
        if idleExpiry != nil, !isGenerating {
            scheduleIdleExpiry(elapsed: max(0, Date().timeIntervalSince(idleSince)))
        }
    }

    private func scheduleIdleExpiry(elapsed: TimeInterval = 0) {
        if elapsed == 0 { idleSince = Date() }
        idleExpiry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.unloadIfIdle() }
        idleExpiry = work
        scheduleIdleCheck(max(0, idleLifetime - elapsed), work)
    }

    func unloadIfIdle() {
        if !isGenerating { closeProcess() }
    }

    private func scheduleIdleTrim() {
        guard backend == .voxcpm2, !trimQueued else { return }
        idleTrim?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isReady, !self.isGenerating else { return }
            self.idleTrim = nil
            self.queueCacheTrim()
        }
        idleTrim = work
        scheduleIdleCheck(2, work)
    }

    /// The MLX bootstrap consumes this control between utterances. It never clears active arrays.
    func trimFreeMemory() {
        guard isGenerating else { return }
        queueCacheTrim()
    }

    private func queueCacheTrim() {
        guard !trimQueued, backend == .voxcpm2 || backend == .fish,
              let arguments = process?.arguments, arguments.count > 2,
              URL(fileURLWithPath: arguments[2]).lastPathComponent == "mlx_worker_bootstrap.py",
              let input else { return }
        // A failed advisory write does not invalidate PCM already waiting on stdout.
        if (try? input.write(contentsOf: Data("{\"control\":\"trimFreeMemory\"}\n".utf8))) != nil { trimQueued = true }
    }

    func prewarm(extendIdleLifetime: Bool = false) {
        let runtime = runtime
        let languages = backend == .silero ? Set(availableSpeakers.map(\.language)) : []
        if process?.isRunning == true, (processRuntime == runtime && languages == loadedSileroLanguages) || isGenerating {
            if extendIdleLifetime, isReady, !isGenerating { scheduleIdleExpiry() }
            return
        }
        guard !availableSpeakers.isEmpty, let script else { return }
        closeProcess()

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let outputHandle = output.fileHandleForReading
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        if backend == .macos {
            process.executableURL = script
        } else {
            process.executableURL = runtime.appendingPathComponent("venv/bin/python")
            process.arguments = ["-I", "-B", script.path, runtime.path]
            if (backend == .voxcpm2 || backend == .fish), script.lastPathComponent == "experimental_worker.py" {
                let bootstrap = script.deletingLastPathComponent().appendingPathComponent("mlx_worker_bootstrap.py")
                process.arguments?.insert(bootstrap.path, at: 2)
            }
            if backend != .silero { process.arguments?.append(backend.rawValue) }
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice


        do {
            try process.run()
            self.process = process
            processRuntime = runtime
            loadedSileroLanguages = languages
            self.input = input.fileHandleForWriting
            self.output = outputHandle
            readOutput(outputHandle, from: process)
            scheduleIdleExpiry()
        } catch {
            try? outputHandle.close()
        }
    }

    /// Read one packet at a time. A slow disk or full playback queue applies backpressure to
    /// the worker's stdout pipe instead of accumulating closures and PCM on the main queue.
    private func readOutput(_ handle: FileHandle, from process: Process) {
        DispatchQueue(label: "SubtitleReader.VoiceOutput").async { [weak self, weak process] in
            let decoder = OutputDecoder()
            while true {
                // This dispatch block lives as long as the worker. Drain
                // FileHandle's temporary buffers after each read, even when
                // the decoder is still assembling a split JSON response.
                let received = autoreleasepool {
                    let data = handle.availableData
                    guard !data.isEmpty else { return false }
                    decoder.append(data) { response in
                        let consumed = DispatchSemaphore(value: 0)
                        DispatchQueue.main.async { [weak self, weak process] in
                            guard let self, let process, self.process === process else { consumed.signal(); return }
                            self.receive(response) { consumed.signal() }
                        }
                        consumed.wait()
                    }
                    return true
                }
                if !received { break }
            }
            DispatchQueue.main.async { [weak self, weak process] in
                guard let self, let process, self.process === process else { return }
                self.closeProcess()
            }
        }
    }

    func request(id: UUID, text: String, speaker: SubtitleSpeaker, previousDialogue: String? = nil,
                 compactPauses: Bool = false, voiceDirection: String? = nil,
                 progress: ((StartupPhase) -> Void)? = nil,
                 receive: @escaping (Event, @escaping () -> Void) -> Void) {
        prewarm()
        let request = Request(id: id, text: text, speaker: speaker.rawValue,
                              previousDialogue: backend == .qwenDesign ? previousDialogue : nil,
                              compactPauses: compactPauses,
                              voiceDirection: VoiceTuning.modelDirection(voiceDirection, for: backend))
        guard availableSpeakers.contains(speaker), let input, process?.isRunning == true,
              var message = try? JSONEncoder().encode(request) else {
            receive(.failed, {})
            return
        }
        message.append(0x0A)
        idleExpiry?.cancel()
        idleExpiry = nil
        idleTrim?.cancel()
        idleTrim = nil
        generatingID = id
        trimQueued = false
        pending = (id, progress, receive)
        do {
            try input.write(contentsOf: message)
        } catch {
            closeProcess()
            return
        }

        startTimeout(for: id)
        progress?(ready ? .generating : .loading)
    }

    private func startTimeout(for id: UUID) {
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generatingID == id else { return }
            self.closeProcess()
        }
        timeout = work
        // PyTorch needs about 15 seconds to load a cloning model, and longer on a busy Mac.
        let limit: TimeInterval = backend.clonesReference && !ready ? 60 : 20
        DispatchQueue.main.asyncAfter(deadline: .now() + limit, execute: work)
    }

    func cancel(interruptImmediately: Bool = false) {
        guard let id = generatingID else { return }
        pending = nil
        resumeOutput?()
        resumeOutput = nil
        if interruptImmediately || backend != .silero { closeProcess() }
        else { startTimeout(for: id) }
    }

    func unload() {
        closeProcess()
    }

    private func receive(_ response: Response, consumed: @escaping () -> Void) {
        if response.ready == true, !ready {
            ready = true
            if !isGenerating { scheduleIdleTrim() }
            pending?.progress?(.generating)
        }
        let finishedChild = response.id != nil && response.id == generatingID && response.pcm?.isEmpty != false ? process : nil
        if finishedChild != nil {
            generatingID = nil
            timeout?.cancel()
            timeout = nil
        }
        defer {
            // The terminal event can synchronously dispatch the next request or replace
            // the child. This also runs when a detached request has no callback left.
            if let finishedChild, process === finishedChild, !isGenerating {
                if releaseOnIdle {
                    closeProcess()
                } else {
                    scheduleIdleTrim()
                    scheduleIdleExpiry()
                }
            }
        }
        guard let pending, response.id == pending.id else { consumed(); return }
        timeout?.cancel()
        timeout = nil
        if let pcm = response.pcm, !pcm.isEmpty {
            resumeOutput = consumed
            let id = pending.id
            pending.receive(.audio(pcm, sampleRate: response.sampleRate ?? 24000)) { [weak self] in
                guard let self, self.pending?.id == id, let resume = self.resumeOutput else { return }
                self.resumeOutput = nil
                self.startTimeout(for: id)
                resume()
            }
        } else {
            consumed()
            self.pending = nil
            pending.receive(response.finished == true ? .finished : .failed, {})
        }
    }

    private func closeProcess() {
        let pending = pending
        self.pending = nil
        generatingID = nil
        trimQueued = false
        idleExpiry?.cancel()
        idleExpiry = nil
        idleTrim?.cancel()
        idleTrim = nil
        resumeOutput?()
        resumeOutput = nil
        timeout?.cancel()
        timeout = nil
        try? input?.close()
        if let process, process.isRunning { process.terminate() }
        process = nil
        processRuntime = nil
        ready = false
        input = nil
        output = nil
        pending?.receive(.failed, {})
    }
}
