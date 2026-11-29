import Foundation

@main
struct VoiceRuntimeTests {
    @MainActor
    static func main() throws {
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
        try Data("English model".utf8).write(to: downloadedSilero.appendingPathComponent("v3_en.pt"))
        precondition(sileroRuntime() == downloadedSilero)
        try files.removeItem(at: downloadedSilero)
        precondition(sileroRuntime() == developmentSilero)

        print("Installed voice packs work outside the checkout, with fallback for incomplete packs.")
    }
}
