import CryptoKit
import Darwin
import Foundation

struct DialogueAudioRequest: Hashable {
    let text: String
    let speaker: SubtitleSpeaker
    let previousDialogue: String?
    let compactPauses: Bool

    init(text: String, speaker: SubtitleSpeaker, previousDialogue: String? = nil, compactPauses: Bool = false) {
        self.speaker = speaker
        self.text = speaker.backend == .silero ? text : text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.previousDialogue = speaker.backend == .qwenDesign && speaker.language == .russian
            && previousDialogue?.isEmpty == false ? previousDialogue : nil
        self.compactPauses = compactPauses && [.qwenDesign, .qwen].contains(speaker.backend)
    }
}

/// All filesystem work and the lightweight, model-free delivery check run off the main thread.
final class DialogueAudioKeys {
    private struct Stamp: Equatable {
        let size: UInt64
        let date: Date?
        let inode: UInt64?
    }

    private var assets: [URL: (Stamp, String)] = [:]

    func key(for request: DialogueAudioRequest, assets files: [URL],
             worker: (python: URL, script: URL)?) throws -> String {
        var fields = ["subtitle-reader-pcm-v1", request.text, request.speaker.language.rawValue,
                      request.speaker.backend.rawValue, request.speaker.rawValue,
                      request.compactPauses ? "compact" : "normal", try delivery(for: request, worker: worker)]
        for file in files { fields += [file.lastPathComponent, try fingerprint(file)] }
        let bytes = try JSONEncoder().encode(fields)
        return Self.hex(SHA256.hash(data: bytes))
    }

    private func delivery(for request: DialogueAudioRequest, worker: (python: URL, script: URL)?) throws -> String {
        guard let previous = request.previousDialogue else { return "" }
        guard let worker else { throw CocoaError(.fileReadNoSuchFile) }
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = worker.python
        process.arguments = ["-I", "-B", worker.script.path, ".", "delivery"]
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(["text": request.text, "previousDialogue": previous]))
        try input.fileHandleForWriting.close()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty, data.count < 64,
              let value = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fingerprint(_ url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "absent" }
        let attr = try FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        let size = (attr[.size] as? NSNumber)?.uint64Value ?? 0
        let stamp = Stamp(size: size, date: attr[.modificationDate] as? Date,
                          inode: (attr[.systemFileNumber] as? NSNumber)?.uint64Value)
        if let (prior, value) = assets[url], prior == stamp { return value }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        if size > 8 * 1024 * 1024 {
            // Multi-GB immutable weights are identified by their pinned installer revision
            // (or Piper UUID), size and two small samples. Re-installing the same pack on
            // another Mac must retain its identity, independent of paths and timestamps.
            hash.update(data: Data(String(size).utf8))
            hash.update(data: try handle.read(upToCount: 65_536) ?? Data())
            try handle.seek(toOffset: size - 65_536)
        }
        while let chunk = try handle.read(upToCount: 131_072), !chunk.isEmpty { hash.update(data: chunk) }
        let value = Self.hex(hash.finalize())
        assets[url] = (stamp, value)
        return value
    }

    private static func hex(_ bytes: SHA256.Digest) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
