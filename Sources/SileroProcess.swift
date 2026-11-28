import Darwin
import Foundation

@MainActor
final class SileroProcess {
    private struct Request: Encodable {
        let id: UUID
        let text: String
        let speaker: String
    }

    private struct Response: Decodable {
        let id: UUID
        let pcm: Data?
    }

    private let runtime: URL = {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Silero"),
           FileManager.default.isExecutableFile(atPath: bundled.appendingPathComponent("venv/bin/python").path) {
            return bundled
        }
        return Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".silero")
    }()
    private var process: Process?
    private var loadedLanguage: AppLanguage?
    private var input: FileHandle?
    private var output: FileHandle?
    private var received = Data()
    private var pending: (id: UUID, completion: (Data?) -> Void)?

    var availableSpeakers: [SubtitleSpeaker] {
        guard FileManager.default.isExecutableFile(atPath: runtime.appendingPathComponent("venv/bin/python").path),
              Bundle.main.url(forResource: "silero_worker", withExtension: "py") != nil else { return [] }
        return SubtitleSpeaker.allCases.filter { FileManager.default.fileExists(atPath: model(for: $0.language).path) }
    }

    private func model(for language: AppLanguage) -> URL {
        runtime.appendingPathComponent(language == .russian ? "v5_6_ru.pt" : "v3_en.pt")
    }

    func prewarm(_ speaker: SubtitleSpeaker) {
        let language = speaker.language
        if loadedLanguage == language, process?.isRunning == true { return }
        guard availableSpeakers.contains(speaker),
              let script = Bundle.main.url(forResource: "silero_worker", withExtension: "py") else { return }
        closeProcess()

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let outputHandle = output.fileHandleForReading
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = runtime.appendingPathComponent("venv/bin/python")
        process.arguments = ["-I", "-B", script.path, model(for: language).path, language.rawValue]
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
            self.loadedLanguage = language
            self.input = input.fileHandleForWriting
            self.output = outputHandle
        } catch {
            outputHandle.readabilityHandler = nil
        }
    }

    func request(id: UUID, text: String, speaker: SubtitleSpeaker, completion: @escaping (Data?) -> Void) {
        prewarm(speaker)
        guard let input, process?.isRunning == true,
              var message = try? JSONEncoder().encode(Request(id: id, text: text, speaker: speaker.rawValue)) else {
            completion(nil)
            return
        }
        message.append(0x0A)
        pending = (id, completion)
        do {
            try input.write(contentsOf: message)
        } catch {
            closeProcess()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.pending?.id == id else { return }
            self.closeProcess()
        }
    }

    func cancel() {
        pending = nil
    }

    private func receive(_ data: Data) {
        received.append(data)
        while let newline = received.firstIndex(of: 0x0A) {
            let line = Data(received[..<newline])
            received.removeSubrange(...newline)
            guard let response = try? JSONDecoder().decode(Response.self, from: line),
                  let pending, response.id == pending.id else { continue }
            self.pending = nil
            pending.completion(response.pcm)
        }
    }

    private func closeProcess() {
        let pending = pending
        self.pending = nil
        output?.readabilityHandler = nil
        try? input?.close()
        if let process, process.isRunning { process.terminate() }
        process = nil
        loadedLanguage = nil
        input = nil
        output = nil
        received.removeAll()
        pending?.completion(nil)
    }
}
