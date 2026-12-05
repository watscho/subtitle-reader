import AudioToolbox
import CryptoKit
import Foundation
@testable import ReaderCore

/// Repack a verified 48 kHz profile with AAC while retaining the audio keys and catalogue.
@main
struct CompressProfileAudio {
    private static let rate = 48_000.0
    private static let bitRate: UInt32 = 48_000

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            throw DialogueDatabaseError("Usage: compress-profile SOURCE.srpack OUTPUT.srpack")
        }
        let source = URL(fileURLWithPath: args[1])
        let destination = URL(fileURLWithPath: args[2])
        let files = FileManager.default
        guard !files.fileExists(atPath: destination.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        let package = files.temporaryDirectory.appendingPathComponent("profile-aac-" + UUID().uuidString)
        defer { try? files.removeItem(at: package) }
        log("Verifying and unpacking source archive")
        try ProfileArchive.unpack(source, to: package)
        let audio = package.appendingPathComponent("audio")
        let tracks = try files.contentsOfDirectory(at: audio, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        guard !tracks.isEmpty else { throw DialogueDatabaseError("The archive has no audio tracks") }
        let progress = Progress(total: tracks.count)
        let workers = min(8, ProcessInfo.processInfo.activeProcessorCount)
        DispatchQueue.concurrentPerform(iterations: workers) { index in
            let scratch = package.appendingPathComponent("encode-\(index).m4a")
            defer { try? FileManager.default.removeItem(at: scratch) }
            for position in stride(from: index, to: tracks.count, by: workers) {
                if progress.failed { break }
                autoreleasepool {
                    let track = tracks[position]
                    do {
                        try encode(track, scratch: scratch)
                        progress.complete()
                    } catch {
                        progress.fail("\(track.lastPathComponent) · \(error)")
                    }
                }
            }
        }
        if let issue = progress.issue { throw DialogueDatabaseError(issue) }
        log("Writing profile with \(tracks.count) AAC \(bitRate / 1000) kbps tracks")
        try ProfileArchive.write(package: package, to: destination)
        log("Profile written to \(destination.path)")
    }

    private static func encode(_ track: URL, scratch: URL) throws {
        let reader = try DialogueAudioFile.Reader(track)
        guard reader.rate == rate else { throw DialogueDatabaseError("Expected mono audio at 48 kHz") }
        let decodedSize = reader.remaining
        var format = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatMPEG4AAC,
            mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 0, mBytesPerFrame: 0,
            mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &format), "AAC stream format")
        var opened: ExtAudioFileRef?
        try check(ExtAudioFileCreateWithURL(scratch as CFURL, kAudioFileM4AType, &format,
            nil, AudioFileFlags.eraseFile.rawValue, &opened), "Create M4A")
        guard let file = opened else { throw CocoaError(.fileWriteUnknown) }
        var active = true
        defer { if active { ExtAudioFileDispose(file) } }

        format = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
            mBitsPerChannel: 16, mReserved: 0)
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                         UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &format), "PCM input")
        var converter: AudioConverterRef?
        size = UInt32(MemoryLayout<AudioConverterRef?>.size)
        try check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter), "AAC converter")
        guard let converter else { throw CocoaError(.fileWriteUnknown) }
        var bitrate = bitRate
        try check(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate,
                                            UInt32(MemoryLayout<UInt32>.size), &bitrate), "AAC bitrate")
        var config: OpaquePointer?
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig,
                                         UInt32(MemoryLayout<OpaquePointer?>.size), &config), "Apply AAC bitrate")
        var audioFile: AudioFileID?
        size = UInt32(MemoryLayout<AudioFileID?>.size)
        try check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioFile, &size, &audioFile), "M4A file")
        guard let audioFile else { throw CocoaError(.fileWriteUnknown) }
        // Reserve only the space needed for this clip's packet table.
        var duration = Double(decodedSize) / (2 * rate)
        try check(AudioFileSetProperty(audioFile, kAudioFilePropertyReserveDuration,
                                       UInt32(MemoryLayout<Double>.size), &duration), "M4A packet table")
        while let packet = try reader.next() {
            let status = packet.data.withUnsafeBytes { bytes in
                var buffer = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1,
                    mDataByteSize: UInt32(bytes.count), mData: UnsafeMutableRawPointer(mutating: bytes.baseAddress)))
                return ExtAudioFileWrite(file, UInt32(bytes.count / 2), &buffer)
            }
            try check(status, "Encode audio")
        }
        let finished = ExtAudioFileDispose(file)
        active = false
        try check(finished, "Finish M4A")

        let encoded = try Data(contentsOf: scratch)
        var header = Data("SRAAC001".utf8)
        withUnsafeBytes(of: UInt32(rate).littleEndian) { header.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt64(encoded.count).littleEndian) { header.append(contentsOf: $0) }
        header.append(contentsOf: track.deletingPathExtension().lastPathComponent.utf8)
        header.append(contentsOf: SHA256.hash(data: encoded))
        header.append(encoded)
        try header.write(to: track, options: .atomic)
        let converted = try DialogueAudioFile.Reader(track)
        guard converted.remaining == decodedSize else {
            throw DialogueDatabaseError("AAC duration changed from \(decodedSize / 2) to \(converted.remaining / 2) frames")
        }
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw DialogueDatabaseError("\(step) failed (\(status))") }
    }

    private static func log(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    private final class Progress: @unchecked Sendable {
        private let lock = NSLock()
        private let total: Int
        private var count = 0
        private var failure: String?
        var failed: Bool { issue != nil }
        var issue: String? { lock.withLock { failure } }

        init(total: Int) { self.total = total }

        func complete() {
            lock.withLock {
                count += 1
                if count % 5000 == 0 || count == total { log("Encoded \(count)/\(total)") }
            }
        }

        func fail(_ issue: String) {
            lock.withLock { if failure == nil { failure = issue } }
        }
    }
}
