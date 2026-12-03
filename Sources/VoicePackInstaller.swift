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

    enum Progress: Equatable {
        case phase(Phase)
        case downloadPercent(Int)

        init?(line: String) {
            if let phase = Phase(rawValue: line) {
                self = .phase(phase)
            } else if line.hasPrefix("download "), let percent = Int(line.dropFirst("download ".count)),
                      (0...100).contains(percent) {
                self = .downloadPercent(percent)
            } else {
                return nil
            }
        }
    }

    static func install(_ backend: VoiceBackend, in root: URL, script: URL, sileroLanguage: AppLanguage? = nil,
                        progress: (Progress) -> Void) async throws {
        var arguments = [script.path, backend.rawValue, root.path]
        if backend == .silero, let sileroLanguage { arguments.append("install-" + sileroLanguage.rawValue) }
        let status = try await run(URL(fileURLWithPath: "/bin/bash"), arguments: arguments) { line in
            if let update = Progress(line: line) { progress(update) }
        }
        guard status == 0 else {
            if status == 75 { throw Failure.alreadyInstalling }
            throw Failure.installationFailed
        }
    }

    static func packIsLocked(_ backend: VoiceBackend, in root: URL) -> Bool {
        let lock = root.appendingPathComponent(".\(backend.rawValue).lock")
        let fd = open(lock.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        // The installer holds a BSD flock via lockf, even after the app closes.
        return flock(fd, LOCK_SH | LOCK_NB) == -1 && errno == EWOULDBLOCK
    }

    static func observeInstall(_ backend: VoiceBackend, in root: URL,
                               progress: (Progress) -> Void) async throws {
        let state = root.appendingPathComponent(".\(backend.rawValue).progress")
        var previous: Progress?
        while packIsLocked(backend, in: root) {
            if let line = try? String(contentsOf: state, encoding: .ascii),
               let update = Progress(line: line.trimmingCharacters(in: .newlines)), update != previous {
                previous = update
                progress(update)
            }
            try await Task.sleep(for: .milliseconds(500))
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
