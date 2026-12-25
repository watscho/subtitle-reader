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

    static let catalogue = [gtaRussian, gtaRussianNew]
    static let gtaRussian = gta(id: "gta-vi-russian-scenes", name: "Profile 1", file: "GTA-VI-Profile-1.srpack", recordings: 119_627,
                                parts: [1_600_000_000, 1_597_319_683],
                                sha256: "34984a29e7bc7f600103ab54033f4bc856904f5dfa829d261ad3caaead47dd74")
    static let gtaRussianNew = gta(id: "gta-vi-russian-2", name: "Profile 2 (new)", file: "GTA-VI-Profile-2.srpack", recordings: 350_493,
                                   parts: [1_800_000_000, 1_800_000_000, 1_800_000_000, 1_800_000_000, 1_395_603_587],
                                   sha256: "54aeec5f0570b2acde3b39347c6bac57f2a6f04152172b0463a58b9a9edb4a09")

    private static func gta(id: String, name: String, file: String, recordings: Int, parts: [Int64], sha256: String) -> Self {
        let base = URL(string: "https://github.com/watscho/subtitle-reader/releases/download/v1.7.7/")!
        return Self(id: id, title: BilingualText("GTA VI, Russian dubbing — " + name, "GTA VI, русская озвучка — " + name),
                    recordings: recordings,
                    parts: parts.enumerated().map { Part(url: base.appending(path: "\(file).part0\($0.offset + 1)"), bytes: $0.element) },
                    sha256: sha256)
    }
}

enum ReadyProfileDownload {
    typealias Progress = @Sendable (Int64) -> Void
    typealias Transfer = @Sendable (ReadyGameProfile.Part, Int64, Int64, FileHandle, @escaping Progress) async throws -> Void

    static let incomplete = BilingualText("The download is incomplete or damaged. Please try again.",
                                          "Загрузка неполная или повреждена. Попробуй ещё раз.")

    static func archive(for profile: ReadyGameProfile, in library: URL) -> URL {
        library.appending(path: "Profile Downloads").appending(path: profile.sha256 + ".srpack")
    }

    /// Partial downloads of archives that are no longer offered cannot be resumed.
    static func discardOutdated(in library: URL, keeping profiles: [ReadyGameProfile] = ReadyGameProfile.catalogue) {
        let current = Set(profiles.map { archive(for: $0, in: library).lastPathComponent })
        let folder = library.appending(path: "Profile Downloads")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasSuffix(".srpack") && !current.contains(name) {
            try? discard(at: folder.appending(path: name))
        }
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
