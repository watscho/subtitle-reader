import AppKit
@testable import ReaderCore

/// Exercise teardown with an isolated profile and no external voice or screen.
/// The live window test covers the running ScreenCaptureKit stream separately.
@main @MainActor
struct ReaderLifetime {
    private struct Reference {
        weak var value: AnyObject?
        let name: String
    }

    private static func cycle(defaults: UserDefaults, root: URL) throws -> [Reference] {
        let voice = SubtitleVoice(processes: [:])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root,
                            voice: voice, bundledCatalogue: nil)
        reader.setReadingMode(.game)
        let store = try reader.dialogueStore(for: reader.activeGame.id)
        let capture = try SubtitleCapture(detectSpeakers: true, remotePlay: true,
                                          onFrame: { _, _ in }, onFailure: { _ in })
        var line = SubtitleLine(text: "We are home.")!
        line.occurrenceID = UUID()
        reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: ProcessInfo.processInfo.systemUptime)
        capture.stopRecognition()
        reader.stop(prepareForNextStart: false)
        let owners: [AnyObject] = [reader, voice, store, reader.dialogueFiles, capture]
        return owners.map { Reference(value: $0, name: String(describing: type(of: $0))) }
    }

    static func main() async throws {
        _ = NSApplication.shared
        let suite = "ReaderLifetime-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        var references: [Reference] = []
        for _ in 0..<100 {
            references += try autoreleasepool { try cycle(defaults: defaults, root: root) }
            await Task.yield()
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while references.contains(where: { $0.value != nil }), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let retained = references.filter { $0.value != nil }.map(\.name)
        precondition(retained.isEmpty, "Objects retained after Stop: \(retained)")
        print("PASS released all \(references.count) owners in 100 reader lifecycles")
    }
}
