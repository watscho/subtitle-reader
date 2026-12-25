import AudioToolbox
import Foundation

/// Decode in bounded chunks. Use the same checksummed PCM container as the player and profile exporter.
enum DialogueAudioImport {
    static func convert(_ source: URL, to destination: URL) throws {
        let invalid = BilingualText("This file has no readable audio. Choose a WAV, AIFF, MP3 or M4A recording.",
                                    "Не удалось прочитать звук. Выбери запись WAV, AIFF, MP3 или M4A.")
        var opened: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(source as CFURL, &opened) == noErr, let file = opened else { throw invalid }
        defer { ExtAudioFileDispose(file) }
        var format = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 2,
            mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        guard ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout.size(ofValue: format)), &format) == noErr else { throw invalid }
        let writer = try DialogueAudioFile.Writer(destination)
        var data = Data(count: DialogueAudioFile.chunkSize)
        var hasAudio = false
        while true {
            try Task.checkCancellation()
            let count = try data.withUnsafeMutableBytes { bytes -> Int in
                var frames = UInt32(bytes.count / 2)
                let buffer = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
                guard ExtAudioFileRead(file, &frames, &list) == noErr else { throw invalid }
                return Int(frames) * 2
            }
            if count == 0 { break }
            try writer.append(data.prefix(count), rate: format.mSampleRate)
            hasAudio = true
        }
        guard hasAudio else { throw invalid }
        try writer.finish(exclusive: true)
    }
}

extension Reader {
    func importAudio(from source: URL, for phrase: DialoguePhrase, replacing old: DialogueCachedTrack?, profileID: UUID) async throws {
        try checkTrackAction(profileID: profileID, allowsReading: true)
        let store = try dialogueStore(for: profileID)
        let directory = dialogueFiles.audio(for: profileID)
        let key = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let staged = staging.appendingPathComponent(key + ".pcm")
        defer { try? FileManager.default.removeItem(at: staging) }
        let conversion = Task.detached(priority: .userInitiated) { try DialogueAudioImport.convert(source, to: staged) }
        try await withTaskCancellationHandler { try await conversion.value } onCancel: { conversion.cancel() }
        try Task.checkCancellation()
        try checkTrackAction(profileID: profileID, allowsReading: true)
        // Cached playback uses this standard-speed voice descriptor without starting a synthesis engine.
        let descriptor: SubtitleSpeaker = phrase.language == .english ? .alex : .kseniya
        // Replacing a scene's recording leaves the general one and the other scenes as they are.
        let route = old.flatMap { $0.isImported ? $0.routeKey : nil } ?? DialogueCachedTrack.importRoute
        let track = DialogueCachedTrack(key: key, routeKey: route, catalogueText: phrase.text,
            spokenText: phrase.text.split(whereSeparator: \.isWhitespace).joined(separator: " "), speaker: descriptor,
            previousDialogue: nil, compactPauses: false, tuning: VoiceTuning(), originalSpeakerID: descriptor.rawValue,
            importedFilename: source.lastPathComponent)
        if let old, playingTrackKey == old.key { stopCachedAudio() }
        try await dialogueFiles.perform {
            let fm = FileManager.default
            let url = directory.appendingPathComponent(key + ".pcm")
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.moveItem(at: staged, to: url)
            do {
                guard try store.saveTrack(track, replacing: old, for: phrase) else {
                    throw BilingualText("An imported recording already exists. Select it to replace it.",
                                        "У реплики уже есть загруженная запись. Выбери её для замены.")
                }
            } catch {
                try? fm.removeItem(at: url)
                throw error
            }
            if let old, try !store.isTrackKeyReferenced(old.key) {
                try? fm.removeItem(at: directory.appendingPathComponent(old.key + ".pcm"))
            }
        }
        dialogueLibraryDidChange(profileID: profileID)
    }
}
