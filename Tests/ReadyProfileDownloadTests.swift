import CryptoKit
import Foundation

@main
struct ReadyProfileDownloadTests {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        try await checkCheckpoint(in: root)
        try checkOutdated(in: root)
        if CommandLine.arguments.count == 2 {
            try await checkNetworkProgress(URL(string: CommandLine.arguments[1])!, in: root)
        }
    }

    private static func checkCheckpoint(in root: URL) async throws {
        let first = Data("first archive part".utf8), second = Data("second archive part".utf8)
        let contents = first + second
        let parts = [
            ReadyGameProfile.Part(url: URL(string: "https://example.com/first")!, bytes: Int64(first.count)),
            ReadyGameProfile.Part(url: URL(string: "https://example.com/second")!, bytes: Int64(second.count))
        ]
        let profile = fixture(parts, contents: contents)
        let archive = root.appending(path: "fixture.srpack")
        try (first + second.prefix(3)).write(to: archive)
        try await ReadyProfileDownload.download(profile, to: archive, transfer: { part, start, offset, output, report in
            precondition(part.url.lastPathComponent == "second")
            precondition(start == first.count && offset == 3)
            try output.write(contentsOf: second.dropFirst(Int(offset)))
            report(start + part.bytes)
        }) { _ in }
        let downloaded = try Data(contentsOf: archive)
        precondition(downloaded == contents)

        try Data(repeating: 0, count: contents.count).write(to: archive)
        do {
            try await ReadyProfileDownload.download(profile, to: archive, transfer: { _, _, _, _, _ in
                fatalError("An already complete file should be verified locally")
            }) { _ in }
            fatalError("Accepted corrupt audio")
        } catch is BilingualText {}
        precondition(ReadyProfileDownload.savedBytes(at: archive) == 0)
        try ReadyProfileDownload.discard(at: archive)
        precondition(!FileManager.default.fileExists(atPath: archive.path))
        print("Ready profile download: saved checkpoints, ordered parts, SHA-256 and discard passed")
    }

    private static func checkOutdated(in root: URL) throws {
        let current = fixture([], contents: Data("current".utf8)), old = fixture([], contents: Data("old".utf8))
        let kept = ReadyProfileDownload.archive(for: current, in: root), outdated = ReadyProfileDownload.archive(for: old, in: root)
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        let other = kept.deletingLastPathComponent().appending(path: "notes.txt")
        for url in [kept, outdated, other] { try Data([1]).write(to: url) }
        ReadyProfileDownload.discardOutdated(in: root, keeping: [current])
        precondition(FileManager.default.fileExists(atPath: kept.path) && FileManager.default.fileExists(atPath: other.path))
        precondition(!FileManager.default.fileExists(atPath: outdated.path))
        print("Ready profile download: only partial files of replaced archives are removed")
    }

    /// The HTTP fixture serves a known length slowly enough to show intermediate progress.
    private static func checkNetworkProgress(_ base: URL, in root: URL) async throws {
        let data = Data(repeating: 120, count: 9 * 1024 * 1024)
        let bytes = Int64(data.count)
        let part = ReadyGameProfile.Part(url: base.appending(path: "file"), bytes: bytes)
        let archive = root.appending(path: "network.srpack")
        let fixture = self.fixture([part], contents: data)
        let live = ProgressProbe()
        let task = Task {
            try await ReadyProfileDownload.download(fixture, to: archive) { live.record($0) }
        }
        defer { task.cancel() }
        let deadline = ContinuousClock.now + .seconds(3)
        while !live.hasIntermediateCount(below: bytes) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard live.hasIntermediateCount(below: bytes) else {
            throw BilingualText("No byte counts arrived during the download.",
                                "Счётчик байтов не обновлялся во время загрузки.")
        }
        task.cancel()
        do {
            try await task.value
            fatalError("Pause did not reach the transfer")
        } catch is CancellationError {}
        let checkpoint = ReadyProfileDownload.savedBytes(at: archive)
        precondition(checkpoint > 0 && checkpoint < bytes)

        // Reopen the saved file through a fresh downloader. The server rejects requests without Range.
        let resumedPart = ReadyGameProfile.Part(url: base.appending(path: "resume"), bytes: bytes)
        let resumed = self.fixture([resumedPart], contents: data)
        try await ReadyProfileDownload.download(resumed, to: archive) { _ in }
        let downloaded = try Data(contentsOf: archive)
        precondition(downloaded == data)

        // A server that ignores Range must replace the current part instead of appending to it.
        try data.prefix(Int(checkpoint)).write(to: archive)
        let restartedPart = ReadyGameProfile.Part(url: base.appending(path: "full"), bytes: bytes)
        try await ReadyProfileDownload.download(self.fixture([restartedPart], contents: data),
                                                to: archive) { _ in }
        let restarted = try Data(contentsOf: archive)
        precondition(restarted == data)
        try ReadyProfileDownload.discard(at: archive)
        precondition(!FileManager.default.fileExists(atPath: archive.path))

        let droppedPart = ReadyGameProfile.Part(url: base.appending(path: "drop"), bytes: bytes)
        do {
            try await ReadyProfileDownload.download(self.fixture([droppedPart], contents: data),
                                                    to: archive) { _ in }
            fatalError("A truncated response should fail")
        } catch {}
        let afterDrop = ReadyProfileDownload.savedBytes(at: archive)
        precondition(afterDrop > 0 && afterDrop < bytes)
        try await ReadyProfileDownload.download(resumed, to: archive) { _ in }
        let recovered = try Data(contentsOf: archive)
        precondition(recovered == data)
        print("Ready profile download: live progress, pause, HTTP resume, full-response fallback, discard and reconnect passed")
    }

    private static func fixture(_ parts: [ReadyGameProfile.Part], contents: Data) -> ReadyGameProfile {
        let checksum = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
        return ReadyGameProfile(id: "fixture", title: BilingualText("Example", "Пример"),
                                recordings: 1, parts: parts, sha256: checksum)
    }

    private final class ProgressProbe: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [Int64] = []

        func record(_ count: Int64) { lock.withLock { counts.append(count) } }

        func hasIntermediateCount(below total: Int64) -> Bool {
            lock.withLock { counts.contains { $0 > 0 && $0 < total } }
        }
    }
}
