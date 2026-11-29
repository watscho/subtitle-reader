import Foundation

@MainActor
enum VoicePackInstaller {
    enum Phase: String {
        case preparing, dependencies, weights, verifying

        func message(for pack: String) -> BilingualText {
            switch self {
            case .preparing: BilingualText("Preparing \(pack)…", "Подготовка \(pack)…")
            case .dependencies: BilingualText("Installing \(pack) dependencies…", "Устанавливаю зависимости \(pack)…")
            case .weights: BilingualText("Downloading the \(pack) model…", "Скачиваю модель \(pack)…")
            case .verifying: BilingualText("Checking the \(pack) voice…", "Проверяю голоса \(pack)…")
            }
        }
    }

    enum Failure: Error {
        case installerMissing, alreadyInstalling, installationFailed, removalFailed
    }

    static func install(_ backend: VoiceBackend, in root: URL, script: URL,
                        progress: (Phase) -> Void) async throws {
        let status = try await run(URL(fileURLWithPath: "/bin/bash"),
                                   arguments: [script.path, backend.rawValue, root.path]) { line in
            if let phase = Phase(rawValue: line) { progress(phase) }
        }
        guard status == 0 else {
            if status == 75 { throw Failure.alreadyInstalling }
            throw Failure.installationFailed
        }
    }

    static func remove(_ backend: VoiceBackend, in root: URL, script: URL) async throws {
        let status = try await run(URL(fileURLWithPath: "/bin/bash"),
                                   arguments: [script.path, backend.rawValue, root.path, "--remove"])
        guard status == 0 else {
            if status == 75 { throw Failure.alreadyInstalling }
            throw Failure.removalFailed
        }
    }

    static func run(_ executable: URL, arguments: [String],
                    outputLine: (String) -> Void = { _ in }) async throws -> Int32 {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        for try await line in output.fileHandleForReading.bytes.lines {
            outputLine(line)
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
