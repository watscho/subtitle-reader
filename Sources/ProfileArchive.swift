import CryptoKit
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let subtitleReaderArchive = UTType(exportedAs: "local.subtitlesreader.profile-archive", conformingTo: .data)
}

/// A versioned stream of a profile snapshot. Names are restricted to the package schema.
/// Each record has a one-byte name length, a UTF-8 name, a big-endian UInt64 size and its contents.
/// A zero-length name ends the stream. SHA-256 covers everything before the digest.
enum ProfileArchive {
    static let fileExtension = "srpack"
    private static let magic = Data("SRPACK1\n".utf8)
    private static let invalid = BilingualText("This profile file is damaged or uses an unsupported version.",
                                              "Файл профиля повреждён или создан в неподдерживаемой версии.")
    private static let files = FileManager.default
    private static let required = ["profile.json", DialogueStore.filename]

    private static func valid(_ name: String) -> Bool {
        if required.contains(name) || name == DialogueSpeakerDirectory.filename { return true }
        return name.hasPrefix("audio/") && name.hasSuffix(".pcm")
            && DialogueCachedTrack.isValidKey(String(name.dropFirst(6).dropLast(4)))
    }

    static func write(package: URL, to destination: URL) throws {
        let temp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard files.createFile(atPath: temp.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? files.removeItem(at: temp) }
        let output = try FileHandle(forWritingTo: temp)
        defer { try? output.close() }
        var hash = SHA256()
        func append(_ data: Data) throws {
            try output.write(contentsOf: data)
            hash.update(data: data)
        }
        try append(magic)
        var names = required
        if files.fileExists(atPath: package.appendingPathComponent(DialogueSpeakerDirectory.filename).path) {
            names.append(DialogueSpeakerDirectory.filename)
        }
        names += try files.contentsOfDirectory(atPath: package.appendingPathComponent("audio").path).sorted().map { "audio/" + $0 }
        for name in names {
            guard valid(name) else { throw invalid }
            // FileHandle returns autoreleased data. Without a pool the whole archive would stay in memory.
            try autoreleasepool {
                let input = try FileHandle(forReadingFrom: package.appendingPathComponent(name))
                defer { try? input.close() }
                let size = try input.seekToEnd()
                try input.seek(toOffset: 0)
                try append(Data([UInt8(name.utf8.count)]) + Data(name.utf8))
                try append(withUnsafeBytes(of: size.bigEndian) { Data($0) })
                func copyChunk() throws -> Bool {
                    guard let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty else { return false }
                    try Task.checkCancellation()
                    try append(chunk)
                    return true
                }
                while try autoreleasepool(invoking: copyChunk) {}
                guard try input.offset() == size else { throw invalid }
            }
        }
        try append(Data([0]))
        try output.write(contentsOf: Data(hash.finalize()))
        try output.close()
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: temp)
        } else {
            try files.moveItem(at: temp, to: destination)
        }
    }

    static func unpack(_ archive: URL, to directory: URL) throws {
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        var hash = SHA256()
        func read(_ count: Int) throws -> Data {
            guard let bytes = try input.read(upToCount: count), bytes.count == count else { throw invalid }
            hash.update(data: bytes)
            return bytes
        }
        guard try read(magic.count) == magic else { throw invalid }
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        var complete = false
        defer { if !complete { try? files.removeItem(at: directory) } }
        try files.createDirectory(at: directory.appendingPathComponent("audio"), withIntermediateDirectories: false)
        var names = Set<String>()
        func unpackRecord() throws -> Bool {
            let length = Int(try read(1)[0])
            if length == 0 { return false }
            guard let name = String(data: try read(length), encoding: .utf8), valid(name),
                  names.insert(name).inserted else { throw invalid }
            var remaining = try read(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            let url = directory.appendingPathComponent(name)
            guard files.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let output = try FileHandle(forWritingTo: url)
            defer { try? output.close() }
            while remaining > 0 {
                try Task.checkCancellation()
                try autoreleasepool {
                    let chunk = try read(Int(min(remaining, 1024 * 1024)))
                    try output.write(contentsOf: chunk)
                    remaining -= UInt64(chunk.count)
                }
            }
            try output.close()
            return true
        }
        while try autoreleasepool(invoking: unpackRecord) {}
        guard required.allSatisfy(names.contains),
              try input.read(upToCount: 32) == Data(hash.finalize()),
              try input.read(upToCount: 1)?.isEmpty != false else { throw invalid }
        complete = true
    }
}
