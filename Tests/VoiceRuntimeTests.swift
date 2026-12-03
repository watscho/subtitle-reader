import Foundation

@main
struct VoiceRuntimeTests {
    @MainActor
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let installed = root.appendingPathComponent("Application Support/Subtitle Reader/Voice Models")
        let development = root.appendingPathComponent("Checkout/.voice-models")
        let names = ["venv/bin/python", "kokoro-v1.0.int8.onnx", "voices-v1.0.bin"]

        func install(_ names: [String], under models: URL) throws {
            for name in names {
                let file = models.appendingPathComponent("kokoro").appendingPathComponent(name)
                try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("test package".utf8).write(to: file)
                if name == "venv/bin/python" {
                    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
                }
            }
        }

        func kokoroRuntime() -> URL {
            VoiceProcess.resolveRuntime(for: .kokoro, installedModels: installed,
                                        developmentRuntime: development.appendingPathComponent("kokoro", isDirectory: true))
        }
        precondition(kokoroRuntime() == installed.appendingPathComponent("kokoro", isDirectory: true))
        try install(names, under: development)
        try install(["venv/bin/python"], under: installed)
        precondition(kokoroRuntime() == development.appendingPathComponent("kokoro", isDirectory: true))
        try install(Array(names.dropFirst()), under: installed)
        precondition(kokoroRuntime() == installed.appendingPathComponent("kokoro", isDirectory: true))

        let developmentSilero = development.deletingLastPathComponent().appendingPathComponent(".silero", isDirectory: true)
        let downloadedSilero = installed.appendingPathComponent("silero", isDirectory: true)
        func sileroRuntime() -> URL {
            VoiceProcess.resolveRuntime(for: .silero, installedModels: installed, developmentRuntime: developmentSilero)
        }
        precondition(sileroRuntime() == downloadedSilero)
        try files.createDirectory(at: developmentSilero.appendingPathComponent("venv/bin"), withIntermediateDirectories: true)
        try Data("python".utf8).write(to: developmentSilero.appendingPathComponent("venv/bin/python"))
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: developmentSilero.appendingPathComponent("venv/bin/python").path)
        try Data("legacy Russian model".utf8).write(to: developmentSilero.appendingPathComponent("v5_6_ru.pt"))
        precondition(sileroRuntime() == developmentSilero)
        try files.copyItem(at: developmentSilero, to: downloadedSilero)
        precondition(sileroRuntime() == developmentSilero)
        let marker = downloadedSilero.appendingPathComponent(".single-language")
        try Data().write(to: marker)
        precondition(sileroRuntime() == downloadedSilero)
        let single = VoiceProcess(.silero, installedModels: installed, developmentRuntime: developmentSilero, script: marker)
        precondition(single.availableSpeakers == [.kseniya, .xenia, .aidar, .eugene])
        try files.removeItem(at: marker)
        try Data("English model".utf8).write(to: downloadedSilero.appendingPathComponent("v3_en.pt"))
        precondition(sileroRuntime() == downloadedSilero)
        try files.removeItem(at: downloadedSilero)
        precondition(sileroRuntime() == developmentSilero)

        try await checkMLXLaunchAndKeys(in: root)
        print("Installed voice packs work outside the checkout, with fallback for incomplete packs.")
    }

    @MainActor
    private static func checkMLXLaunchAndKeys(in root: URL) async throws {
        let files = FileManager.default
        let resources = root.appending(path: "Bundle resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        let script = resources.appending(path: "experimental_worker.py")
        let bootstrap = resources.appending(path: "mlx_worker_bootstrap.py")
        for file in [script, bootstrap] { try Data("fixture".utf8).write(to: file) }
        for (speaker, modelFiles) in [
            (SubtitleSpeaker.voxFemaleRU, ["config.json", "model.safetensors", "tokenizer.json"]),
            (SubtitleSpeaker.fishFemaleRU, ["config.json", "model.safetensors", "codec.safetensors", "tokenizer.json", "tokenizer_config.json"])
        ] {
            let pack = root.appending(path: speaker.backend.rawValue)
            let bin = pack.appending(path: "venv/bin")
            try files.createDirectory(at: bin, withIntermediateDirectories: true)
            let python = bin.appending(path: "python")
            try Data("#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$(dirname \"$0\")/arguments\"\nprintf '{\"ready\":true}\\n'\nread unused\n".utf8).write(to: python)
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
            try files.createDirectory(at: pack.appending(path: "model"), withIntermediateDirectories: true)
            for name in modelFiles { try Data("fixture".utf8).write(to: pack.appending(path: "model/" + name)) }
            let process = VoiceProcess(speaker.backend, installedModels: nil, developmentRuntime: pack, script: script)
            defer { process.unload() }
            // Build 70 identified PCM with precisely these synthesis resources. Adding or editing
            // the allocator bootstrap must preserve cached tracks created by the previous app.
            var oldAssets = modelFiles.map { pack.appending(path: "model/" + $0) } + [script, resources.appending(path: "install_voice_pack.sh")]
            if speaker.backend == .fish { oldAssets += ["fish-reference.txt", "fish-female-ref.wav"].map { resources.appending(path: $0) } }
            let request = DialogueAudioRequest(text: "Пошли!", speaker: speaker)
            let keys = DialogueAudioKeys()
            let original = try keys.key(for: request, assets: oldAssets, worker: process.deliveryWorker)
            let current = try keys.key(for: request, assets: process.synthesisAssets(for: speaker), worker: process.deliveryWorker)
            precondition(original == current, "An allocator-only change invalidated existing PCM")
            process.prewarm()
            let start = ContinuousClock.now
            while !process.isReady && start.duration(to: .now) < .seconds(3) { try await Task.sleep(for: .milliseconds(5)) }
            precondition(process.isReady)
            let args = try String(contentsOf: bin.appending(path: "arguments"), encoding: .utf8).split(separator: "\n").map(String.init)
            precondition(args == ["-I", "-B", bootstrap.path, script.path, pack.path, speaker.backend.rawValue],
                         "Expected MLX launch bootstrap before the unchanged synthesis script, got \(args)")
        }
    }
}
