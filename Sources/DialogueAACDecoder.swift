import AudioToolbox
import Darwin
import Foundation

/// Decode the M4A payload directly from a checked recording. Core Audio sees only the payload.
final class DialogueAACDecoder {
    private final class Payload {
        let handle: FileHandle
        let offset: Int64
        let length: Int64

        init(handle: FileHandle, offset: Int64, length: Int64) {
            self.handle = handle
            self.offset = offset
            self.length = length
        }

        static let read: AudioFile_ReadProc = { context, position, requested, buffer, actual in
            let payload = Unmanaged<Payload>.fromOpaque(context).takeUnretainedValue()
            actual.pointee = 0
            guard position >= 0, position <= payload.length else { return kAudioFilePositionError }
            let count = Int(min(Int64(requested), payload.length - position))
            let read = pread(payload.handle.fileDescriptor, buffer, count, payload.offset + position)
            guard read >= 0 else { return kAudioFileUnspecifiedError }
            actual.pointee = UInt32(read)
            return noErr
        }

        static let size: AudioFile_GetSizeProc = { context in
            Unmanaged<Payload>.fromOpaque(context).takeUnretainedValue().length
        }
    }

    private let payload: Payload
    private let audio: AudioFileID
    private let decoder: ExtAudioFileRef
    let frames: Int64

    init(handle: FileHandle, offset: Int64, length: Int64, rate: Double) throws {
        let payload = Payload(handle: handle, offset: offset, length: length)
        let invalid = CocoaError(.fileReadCorruptFile)
        var audio: AudioFileID?
        guard AudioFileOpenWithCallbacks(Unmanaged.passUnretained(payload).toOpaque(), Payload.read, nil,
                                         Payload.size, nil, kAudioFileM4AType, &audio) == noErr,
              let audio else { throw invalid }
        var opened: ExtAudioFileRef?
        var ready = false
        defer {
            if !ready {
                if let opened { ExtAudioFileDispose(opened) }
                AudioFileClose(audio)
                withExtendedLifetime(payload) {}
            }
        }
        guard ExtAudioFileWrapAudioFileID(audio, false, &opened) == noErr, let decoder = opened else {
            throw invalid
        }
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(decoder, kExtAudioFileProperty_FileDataFormat, &size, &format) == noErr,
              format.mFormatID == kAudioFormatMPEG4AAC, format.mSampleRate == rate, format.mChannelsPerFrame == 1 else {
            throw invalid
        }
        var frames: Int64 = 0
        size = UInt32(MemoryLayout<Int64>.size)
        guard ExtAudioFileGetProperty(decoder, kExtAudioFileProperty_FileLengthFrames, &size, &frames) == noErr,
              frames > 0 else { throw invalid }
        format = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 2,
            mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        guard ExtAudioFileSetProperty(decoder, kExtAudioFileProperty_ClientDataFormat,
                                     UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &format) == noErr else {
            throw invalid
        }
        self.payload = payload
        self.audio = audio
        self.decoder = decoder
        self.frames = frames
        ready = true
    }

    deinit {
        ExtAudioFileDispose(decoder)
        AudioFileClose(audio)
        withExtendedLifetime(payload) {}
    }

    func read(upToBytes count: Int) throws -> Data {
        var frames = UInt32(count / 2)
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { bytes in
            var buffers = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 1, mDataByteSize: UInt32(count), mData: bytes.baseAddress))
            return ExtAudioFileRead(decoder, &frames, &buffers)
        }
        guard status == noErr, frames <= count / 2 else { throw CocoaError(.fileReadCorruptFile) }
        data.count = Int(frames) * 2
        return data
    }
}
