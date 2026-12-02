import Darwin
import Foundation

@MainActor
final class VoiceProcess {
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
    }

    private struct Response: Decodable {
        let id: UUID?
        let pcm: Data?
        let finished: Bool?
        let sampleRate: Double?
        let ready: Bool?
    }

    private let backend: VoiceBackend
    private let installedModels: URL?
    private let developmentRuntime: URL
    private let script: URL?

    private var runtime: URL {
        Self.resolveRuntime(for: backend, installedModels: installedModels, developmentRuntime: developmentRuntime)
    }

    init(_ backend: VoiceBackend) {
        self.backend = backend
        installedModels = Self.installedModelsDirectory
        let bundle = Bundle.main
        let project = bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        if backend == .silero {
            developmentRuntime = project.appendingPathComponent(".silero", isDirectory: true)
        } else {
            developmentRuntime = project.appendingPathComponent(".voice-models").appendingPathComponent(backend.rawValue, isDirectory: true)
        }
        let worker = backend == .silero ? "silero_worker" : "experimental_worker"
        script = bundle.url(forResource: worker, withExtension: "py")
    }

    private var process: Process?
    private var processRuntime: URL?
    private var input: FileHandle?
    private var output: FileHandle?
    private var received = Data()
    private var pending: (id: UUID, receive: (Event) -> Void)?
    private var timeout: DispatchWorkItem?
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
        AppLanguage.allCases.allSatisfy { hasRuntime(at: runtime, backend: backend, language: $0) }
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
        case .piper:
            ["runtime-ready"]
        }
    }

    var isWarming: Bool { process?.isRunning == true && !ready }
    var isReady: Bool { process?.isRunning == true && ready }

    func prewarm() {
        let runtime = runtime
        if process?.isRunning == true, processRuntime == runtime || pending != nil { return }
        guard !availableSpeakers.isEmpty, let script else { return }
        closeProcess()

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let outputHandle = output.fileHandleForReading
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = runtime.appendingPathComponent("venv/bin/python")
        process.arguments = ["-I", "-B", script.path, runtime.path]
        if backend != .silero {
            process.arguments?.append(backend.rawValue)
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        outputHandle.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, let process, self.process === process else { return }
                if data.isEmpty {
                    self.closeProcess()
                } else {
                    self.receive(data)
                }
            }
        }

        do {
            try process.run()
            self.process = process
            processRuntime = runtime
            self.input = input.fileHandleForWriting
            self.output = outputHandle
        } catch {
            outputHandle.readabilityHandler = nil
        }
    }

    func request(id: UUID, text: String, speaker: SubtitleSpeaker, previousDialogue: String? = nil,
                 compactPauses: Bool = false,
                 receive: @escaping (Event) -> Void) {
        prewarm()
        let request = Request(id: id, text: text, speaker: speaker.rawValue,
                              previousDialogue: backend == .qwenDesign ? previousDialogue : nil,
                              compactPauses: compactPauses)
        guard availableSpeakers.contains(speaker), let input, process?.isRunning == true,
              var message = try? JSONEncoder().encode(request) else {
            receive(.failed)
            return
        }
        message.append(0x0A)
        pending = (id, receive)
        do {
            try input.write(contentsOf: message)
        } catch {
            closeProcess()
            return
        }

        startTimeout(for: id)
    }

    private func startTimeout(for id: UUID) {
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pending?.id == id else { return }
            self.closeProcess()
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }

    func cancel() {
        let wasPending = pending != nil
        pending = nil
        timeout?.cancel()
        timeout = nil
        if wasPending, backend != .silero { closeProcess() }
    }

    func unload() {
        closeProcess()
    }

    private func receive(_ data: Data) {
        received.append(data)
        while let newline = received.firstIndex(of: 0x0A) {
            let line = Data(received[..<newline])
            received.removeSubrange(...newline)
            guard let response = try? JSONDecoder().decode(Response.self, from: line) else { continue }
            if response.ready == true { ready = true }
            guard let pending, response.id == pending.id else { continue }
            let isFinal = response.finished != false
            if isFinal {
                self.pending = nil
                timeout?.cancel()
                timeout = nil
            } else {
                startTimeout(for: pending.id)
            }
            if let pcm = response.pcm { pending.receive(.audio(pcm, sampleRate: response.sampleRate ?? 24000)) }
            if isFinal {
                pending.receive(response.finished == true || response.pcm != nil ? .finished : .failed)
            }
        }
    }

    private func closeProcess() {
        let pending = pending
        self.pending = nil
        timeout?.cancel()
        timeout = nil
        output?.readabilityHandler = nil
        try? input?.close()
        if let process, process.isRunning { process.terminate() }
        process = nil
        processRuntime = nil
        ready = false
        input = nil
        output = nil
        received.removeAll()
        pending?.receive(.failed)
    }
}
