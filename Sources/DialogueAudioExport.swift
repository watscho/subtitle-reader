import Darwin
import Foundation

enum DialogueAudioExport {
    static func filename(for track: DialogueCachedTrack) -> String {
        let raw = track.importedFilename.map { ($0 as NSString).deletingPathExtension } ?? track.spokenText
        let disallowed = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let parts = raw.components(separatedBy: disallowed).joined(separator: " ").split(whereSeparator: \.isWhitespace)
        var name = ""
        for character in parts.joined(separator: " ") {
            guard name.utf8.count + String(character).utf8.count <= 150 else { break }
            name.append(character)
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return (name.isEmpty ? "Subtitle" : name) + ".wav"
    }

    /// Stream the original PCM samples at their recorded rate. Publish only after the WAV is complete.
    static func write(from source: URL, to destination: URL) throws {
        let input = try DialogueAudioFile.Reader(source)
        guard let size = UInt32(exactly: input.remaining), size <= UInt32.max - 36 else {
            throw BilingualText("This recording is too large for WAV.", "Запись слишком велика для формата WAV.")
        }
        var header = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { header.append(contentsOf: $0) }
        }
        append(size + 36)
        header.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // Linear PCM
        append(UInt16(1)) // Mono
        append(UInt32(input.rate))
        append(UInt32(input.rate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        header.append(contentsOf: "data".utf8)
        append(size)
        let tmp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).wav")
        try header.write(to: tmp, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let output = try FileHandle(forWritingTo: tmp)
        try output.seekToEnd()
        while let packet = try input.next() {
            try Task.checkCancellation()
            try output.write(contentsOf: packet.data)
        }
        try output.synchronize()
        try output.close()
        guard rename(tmp.path, destination.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}

extension Reader {
    func exportAudio(_ track: DialogueCachedTrack, profileID: UUID, to destination: URL) async throws {
        guard activeGame.id == profileID, DialogueCachedTrack.isValidKey(track.key) else { throw CancellationError() }
        let source = dialogueFiles.audio(for: profileID).appendingPathComponent(track.key + ".pcm")
        try await Task.detached(priority: .userInitiated) { try DialogueAudioExport.write(from: source, to: destination) }.value
    }
}
