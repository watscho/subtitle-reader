import CryptoKit
import Foundation

@main
struct ReadyProfileDownloadTests {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let first = Data("first archive part".utf8), second = Data("second archive part".utf8)
        let contents = first + second
        let parts = [
            ReadyGameProfile.Part(url: URL(string: "https://example.com/first")!, bytes: Int64(first.count)),
            ReadyGameProfile.Part(url: URL(string: "https://example.com/second")!, bytes: Int64(second.count))
        ]
        let checksum = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
        let profile = ReadyGameProfile(id: "fixture", title: BilingualText("Example", "Пример"),
                                       recordings: 1, parts: parts, sha256: checksum)
        let fetch: ReadyProfileDownload.Fetch = { part, report in
            let next = part.url.lastPathComponent == "first" ? first : second
            let temporary = root.appending(path: UUID().uuidString)
            try next.write(to: temporary)
            report(Int64(next.count))
            return temporary
        }
        let archive = root.appending(path: "fixture.srpack")
        try await ReadyProfileDownload.download(profile, to: archive, fetch: fetch) { _ in }
        let downloaded = try Data(contentsOf: archive)
        precondition(downloaded == contents)
        try files.removeItem(at: archive)

        let corrupt: ReadyProfileDownload.Fetch = { part, report in
            let temporary = try await fetch(part, report)
            if part.url.lastPathComponent == "second" {
                try Data(repeating: 0, count: second.count).write(to: temporary)
            }
            return temporary
        }
        do {
            try await ReadyProfileDownload.download(profile, to: archive, fetch: corrupt) { _ in }
            fatalError("Accepted a corrupt part")
        } catch is BilingualText {}
        let afterFailure = try files.contentsOfDirectory(atPath: root.path)
        precondition(afterFailure.isEmpty)

        let canceled = Task {
            try await ReadyProfileDownload.download(profile, to: archive, fetch: { _, _ in
                try await Task.sleep(for: .seconds(60))
                fatalError("Cancellation did not reach the downloader")
            }) { _ in }
        }
        canceled.cancel()
        do {
            try await canceled.value
            fatalError("A canceled download was published")
        } catch is CancellationError {}
        let afterCancellation = try files.contentsOfDirectory(atPath: root.path)
        precondition(afterCancellation.isEmpty)
        print("Ready profile download: ordered parts, SHA-256, temporary files and cancellation passed")
    }
}
