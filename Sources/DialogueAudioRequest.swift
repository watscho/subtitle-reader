import CryptoKit
import Darwin
import Foundation

struct DialogueAudioRequest: Hashable {
    let text: String
    let speaker: SubtitleSpeaker
    let previousDialogue: String?
    let compactPauses: Bool
    let voiceDirection: String?
    let catalogueText: String?

    init(text: String, speaker: SubtitleSpeaker, previousDialogue: String? = nil, compactPauses: Bool = false,
         tuning: VoiceTuning, catalogueText: String? = nil) {
        let direction = speaker.backend.supportsVoiceDirection && tuning.usesAutomaticDirection
            ? VoiceDirectionPreset.inferred(from: text).prompt : tuning.direction
        self.init(text: text, speaker: speaker, previousDialogue: previousDialogue, compactPauses: compactPauses,
                  voiceDirection: direction, catalogueText: catalogueText)
    }

    init(text: String, speaker: SubtitleSpeaker, previousDialogue: String? = nil, compactPauses: Bool = false,
         voiceDirection: String? = nil, catalogueText: String? = nil) {
        self.speaker = speaker
        self.text = speaker.backend == .silero ? text : text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.previousDialogue = speaker.backend == .qwenDesign && speaker.language == .russian
            && previousDialogue?.isEmpty == false ? previousDialogue : nil
        self.compactPauses = compactPauses && [.qwenDesign, .qwen].contains(speaker.backend)
        self.voiceDirection = VoiceTuning.modelDirection(voiceDirection, for: speaker.backend)
        self.catalogueText = catalogueText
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
    private static let hexDigits = Array("0123456789abcdef".utf8)

    func key(for request: DialogueAudioRequest, assets files: [URL],
             worker: (python: URL, script: URL)?) throws -> String {
        try Self.key(for: request, delivery: delivery(for: request, worker: worker),
                     assetFields: assetFields(for: files))
    }

    private func assetFields(for files: [URL]) throws -> [String] {
        try files.flatMap { file in [file.lastPathComponent, try fingerprint(file)] }
    }

    /// Build 47 used the previous experimental worker with the same pinned voice assets.
    /// Only discovery tries that fingerprint. New speech always uses the installed worker.
    func discoveryAssets(for files: [URL]) throws -> [[String]] {
        let current = try assetFields(for: files)
        guard let worker = files.firstIndex(where: { $0.lastPathComponent == "experimental_worker.py" })
        else { return [current] }
        var previous = current
        previous[worker * 2 + 1] = "fa02bad2a848fcc435a80ae305cdeb0228fb901e756c3e8f6b242df117ed53bc"
        return current == previous ? [current] : [current, previous]
    }

    static func key(for request: DialogueAudioRequest, delivery: String, assetFields: [String]) throws -> String {
        var fields = ["subtitle-reader-pcm-v1", request.text, request.speaker.language.rawValue,
                      request.speaker.backend.rawValue, request.speaker.rawValue,
                      request.compactPauses ? "compact" : "normal", delivery]
        if let direction = request.voiceDirection { fields += ["voice-direction", direction] }
        if request.speaker.backend == .macos { fields.append(ProcessInfo.processInfo.operatingSystemVersionString) }
        fields += assetFields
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
        var value = Self.hex(hash.finalize())
        // Build 83 changes only which Silero languages get downloaded. The pinned models,
        // voices and synthesis dependencies are identical to build 82 for every backend.
        if url.lastPathComponent == "install_voice_pack.sh",
           value == "6a63ea1f4ea37ddd45d0958c06b518e774e1f9e72b9d8a365dfa3bc15bf9d033" {
            value = "9581b0af9a65f47c29ee27f397c1a7ef5d0dcac4fcf62b1c41292eefc50c15e9"
        }
        // Build 134 adds XTTS-v2, F5-TTS and ESpeech. The packs from builds 125–133 install the same files.
        if url.lastPathComponent == "install_voice_pack.sh",
           value == "46fe81374c76632117ed4c86d071c852dfd899e326a4e3157de0383ee03be5f2" {
            value = "ff6be5d9682e988d0531fb6963f758e08df8b3419291a127604af8d5d3c053a2"
        }
        assets[url] = (stamp, value)
        return value
    }

    private static func hex(_ bytes: SHA256.Digest) -> String {
        var result = [UInt8]()
        result.reserveCapacity(64)
        for byte in bytes {
            result.append(hexDigits[Int(byte >> 4)])
            result.append(hexDigits[Int(byte & 15)])
        }
        return String(decoding: result, as: UTF8.self)
    }
}

/// Reuse model fingerprints between catalogue pages without occupying the playback disk queue.
actor DialogueAudioDiscovery {
    private let keys = DialogueAudioKeys()

    func matches(for requests: [DialogueAudioRequest], assets: [SubtitleSpeaker: [URL]], in directory: URL,
                 among candidateKeys: Set<String>?) throws -> [(DialogueAudioRequest, String)] {
        try Task.checkCancellation()
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: directory.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
        var candidates = Set(names.filter { $0.hasSuffix(".pcm") && $0.utf8.count == 68 }.map { String($0.dropLast(4)) })
        if let candidateKeys { candidates.formIntersection(candidateKeys) }
        guard !candidates.isEmpty else { return [] }
        let assetSets = try assets.mapValues { try keys.discoveryAssets(for: $0) }
        var verified: [String: Bool] = [:]
        var matches: [(DialogueAudioRequest, String)] = []
        for request in requests {
            try Task.checkCancellation()
            // The worker's scene_delivery can produce these two context-dependent key values.
            let deliveries = request.speaker.backend == .qwenDesign && request.speaker.language == .russian
                ? ["", "focused", "pleading"] : [""]
            for fields in assetSets[request.speaker] ?? [] {
                for delivery in deliveries {
                    let key = try DialogueAudioKeys.key(for: request, delivery: delivery, assetFields: fields)
                    guard candidates.contains(key) else { continue }
                    if verified[key] == nil {
                        let url = directory.appendingPathComponent(key).appendingPathExtension("pcm")
                        verified[key] = (try? DialogueAudioFile.validate(url)) != nil
                    }
                    if verified[key] == true { matches.append((request, key)) }
                }
            }
        }
        return matches
    }
}
