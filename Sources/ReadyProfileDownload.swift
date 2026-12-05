import CryptoKit
import Darwin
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
    typealias Transfer = @Sendable (ReadyGameProfile.Part, Int64, Int64, FileHandle, @escaping Progress) async throws -> Void

    static let incomplete = BilingualText("The download is incomplete or damaged. Please try again.",
                                          "Загрузка неполная или повреждена. Попробуй ещё раз.")

    static func archive(for profile: ReadyGameProfile, in library: URL) -> URL {
        library.appending(path: "Profile Downloads").appending(path: profile.sha256 + ".srpack")
    }

    static func savedBytes(at archive: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: archive.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func discard(at archive: URL) throws {
        guard FileManager.default.fileExists(atPath: archive.path) else { return }
        let output = try lockArchive(at: archive)
        defer { try? output.close() }
        try FileManager.default.removeItem(at: archive)
    }

    static func download(_ profile: ReadyGameProfile, to archive: URL,
                         transfer: Transfer = ReadyProfileTransfer.run, progress: @escaping Progress) async throws {
        try Task.checkCancellation()
        let files = FileManager.default
        try files.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: archive.path) {
            do { try Data().write(to: archive, options: .withoutOverwriting) }
            catch let error as CocoaError where error.code == .fileWriteFileExists {}
        }
        let output = try lockArchive(at: archive)
        defer {
            try? output.synchronize()
            try? output.close()
        }
        var saved = Int64(try output.seekToEnd())
        if saved > profile.bytes {
            try output.truncate(atOffset: 0)
            saved = 0
        }
        progress(saved)
        var partStart: Int64 = 0
        for part in profile.parts {
            try Task.checkCancellation()
            let partEnd = partStart + part.bytes
            if saved < partEnd {
                try await transfer(part, partStart, saved - partStart, output, progress)
                try Task.checkCancellation()
                guard try output.seekToEnd() == UInt64(partEnd) else { throw incomplete }
                try output.synchronize()
                saved = partEnd
                progress(saved)
            }
            partStart = partEnd
        }
        try Task.checkCancellation()
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        var checksum = SHA256()
        while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            checksum.update(data: chunk)
        }
        let actual = checksum.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == profile.sha256 else {
            try output.truncate(atOffset: 0)
            throw incomplete
        }
    }

    private static func lockArchive(at archive: URL) throws -> FileHandle {
        let output = try FileHandle(forWritingTo: archive)
        guard flock(output.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else {
            try? output.close()
            throw BilingualText("This profile is already being downloaded.",
                                "Этот профиль уже скачивается.")
        }
        return output
    }
}
