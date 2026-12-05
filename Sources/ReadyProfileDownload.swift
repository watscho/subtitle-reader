import CryptoKit
import Foundation

struct ReadyGameProfile: Identifiable, Sendable {
    struct Part: Sendable {
        let url: URL
        let bytes: Int64
    }

    let id: String
    let title: BilingualText
    let recordings: Int
    let parts: [Part]
    let sha256: String
    var bytes: Int64 { parts.reduce(0) { $0 + $1.bytes } }

    static let catalogue = [gtaRussian]
    static let gtaRussian: Self = {
        let base = URL(string: "https://github.com/watscho/subtitle-reader/releases/download/v1.7.0/")!
        let name = "GTA-VI-Russian-Dubbing-AAC.srpack"
        return Self(id: "gta-vi-russian-aac", title: BilingualText("GTA VI — Russian dubbing", "GTA VI — русская озвучка"),
                    recordings: 119_627,
                    parts: [Part(url: base.appending(path: name + ".part01"), bytes: 1_600_000_000),
                            Part(url: base.appending(path: name + ".part02"), bytes: 1_588_514_718)],
                    sha256: "5d637cce803ca06469658dcf758fc7492bd7ceccd4f8b6f95d7665abaaf64b35")
    }()
}

enum ReadyProfileDownload {
    typealias Progress = @Sendable (Int64) -> Void
    typealias Fetch = @Sendable (ReadyGameProfile.Part, @escaping Progress) async throws -> URL
    private static let incomplete = BilingualText("The download is incomplete or damaged. Please try again.",
                                                  "Загрузка неполная или повреждена. Попробуй ещё раз.")

    static func download(_ profile: ReadyGameProfile, to archive: URL,
                         fetch: Fetch = fetchPart, progress: @escaping Progress) async throws {
        let files = FileManager.default
        let pending = archive.deletingLastPathComponent().appending(path: UUID().uuidString + ".partial")
        try Data().write(to: pending, options: .withoutOverwriting)
        defer { try? files.removeItem(at: pending) }
        let output = try FileHandle(forWritingTo: pending)
        defer { try? output.close() }
        var checksum = SHA256()
        var completed: Int64 = 0
        for part in profile.parts {
            try Task.checkCancellation()
            let offset = completed
            let file = try await fetch(part) { progress(offset + $0) }
            defer { try? files.removeItem(at: file) }
            let input = try FileHandle(forReadingFrom: file)
            defer { try? input.close() }
            var remaining = part.bytes
            while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try Task.checkCancellation()
                remaining -= Int64(chunk.count)
                guard remaining >= 0 else { throw incomplete }
                checksum.update(data: chunk)
                try output.write(contentsOf: chunk)
            }
            guard remaining == 0 else { throw incomplete }
            completed += part.bytes
            progress(completed)
        }
        try Task.checkCancellation()
        let actual = checksum.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == profile.sha256 else { throw incomplete }
        try output.close()
        try files.moveItem(at: pending, to: archive)
    }

    @Sendable static func fetchPart(_ part: ReadyGameProfile.Part, progress: @escaping Progress) async throws -> URL {
        var request = URLRequest(url: part.url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let delegate = DownloadProgress(limit: part.bytes, progress: progress)
        let (file, response) = try await URLSession.shared.download(for: request, delegate: delegate)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.url?.scheme == part.url.scheme else {
            try? FileManager.default.removeItem(at: file)
            throw BilingualText("Could not download the profile. Please try again.",
                                "Не удалось скачать профиль. Попробуй ещё раз.")
        }
        return file
    }

    private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        private let limit: Int64
        private let progress: Progress
        private let lock = NSLock()
        private var reported: Int64 = 0

        init(limit: Int64, progress: @escaping Progress) {
            self.limit = limit
            self.progress = progress
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {}

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            guard totalBytesWritten <= limit, totalBytesExpectedToWrite <= limit else {
                downloadTask.cancel()
                return
            }
            lock.withLock {
                guard totalBytesWritten - reported >= 4 * 1024 * 1024 else { return }
                reported = totalBytesWritten
                progress(reported)
            }
        }
    }
}
