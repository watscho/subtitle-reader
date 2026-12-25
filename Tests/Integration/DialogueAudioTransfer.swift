import AppKit
import AVFoundation
@testable import ReaderCore

@main @MainActor
struct DialogueAudioTransferCheck {
    static func main() async throws {
        _ = NSApplication.shared
        let suite = "DialogueAudioTransfer-" + UUID().uuidString
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let voice = SubtitleVoice(processes: [:])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice, bundledCatalogue: nil)
        reader.setVolume(0)
        let id = reader.activeGame.id, store = try reader.dialogueStore(for: id)
        let line = SubtitleLine(text: "Play this recording.")!
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: Date(), rawText: line.text, finalText: line.text,
                         language: line.language, characterID: nil)
        let phrase = try store.catalog().first!
        let source = root.appendingPathComponent("Studio.wav")
        try stereoFixture(source)
        let initialSource = try Data(contentsOf: source)
        let cache = reader.dialogueFiles.audio(for: id)
        let request = DialogueAudioRequest(text: line.text, speaker: .jamie, catalogueText: line.text)
        let generated = DialogueCachedTrack(natural: request, key: String(repeating: "a", count: 64))
        let generatedURL = cache.appendingPathComponent(generated.key + ".pcm")
        let writer = try DialogueAudioFile.Writer(generatedURL)
        let samples = Data([1, 0, 255, 127, 0, 128])
        try writer.append(samples, rate: 22_050)
        try writer.finish()
        try store.saveTrack(generated, for: phrase)

        try await reader.importAudio(from: source, for: phrase, replacing: nil, profileID: id)
        let tracks = try store.tracks(for: phrase)
        let imported = tracks.first { $0.isImported }!
        precondition(tracks.contains(generated) && imported.importedFilename == "Studio.wav")
        do {
            try await reader.importAudio(from: source, for: phrase, replacing: generated, profileID: id)
            preconditionFailure("An existing imported take was displaced")
        } catch {}
        let unchanged = try store.tracks(for: phrase)
        precondition(unchanged == tracks)
        let persisted = try DialogueStore(directory: reader.dialogueFiles.directory(for: id)).tracks(for: phrase)
        precondition(persisted.contains(imported))
        // Live playback cannot synthesize or reuse the generated voice in this fixture.
        precondition(!reader.hasVoices)
        try FileManager.default.removeItem(at: source)
        reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: ProcessInfo.processInfo.systemUptime)
        precondition(voice.isSpeaking)
        try reader.playCachedAudio(imported, profileID: id, phrase: phrase)
        reader.stopCachedAudio()
        precondition(voice.isSpeaking && reader.playingTrackKey == nil)
        let deadline = ContinuousClock.now + .seconds(6)
        while voice.isSpeaking && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        precondition(reader.queue.lastCompleted?.text == line.text)

        let output = root.appendingPathComponent("Saved.wav")
        try await reader.exportAudio(generated, profileID: id, to: output)
        try verify(output, hz: 22_050, samples: samples)
        let pcm = try DialogueAudioFile.Reader(cache.appendingPathComponent(imported.key + ".pcm"))
        var importedSamples = Data()
        while let packet = try pcm.next() { importedSamples.append(packet.data) }
        precondition(!importedSamples.isEmpty && importedSamples.contains(where: { $0 != 0 }))
        try await reader.exportAudio(imported, profileID: id, to: output)
        try verify(output, hz: 48_000, samples: importedSamples)
        precondition(DialogueAudioExport.filename(for: imported) == "Studio.wav")

        try Data("not an audio file".utf8).write(to: source)
        do {
            try await reader.importAudio(from: source, for: phrase, replacing: imported, profileID: id)
            preconditionFailure("Invalid replacement accepted")
        } catch {}
        let retained = try store.tracks(for: phrase)
        precondition(retained == tracks)
        try initialSource.write(to: source)
        try await reader.importAudio(from: source, for: phrase, replacing: imported, profileID: id)
        let replacement = try store.tracks(for: phrase).first { $0.isImported }!
        precondition(replacement.key != imported.key && !FileManager.default.fileExists(atPath: cache.appendingPathComponent(imported.key + ".pcm").path))
        let saved = try Data(contentsOf: output)
        do {
            try await reader.exportAudio(imported, profileID: id, to: output)
            preconditionFailure("Export of missing track succeeded")
        } catch {}
        let kept = try Data(contentsOf: output)
        precondition(saved == kept)
        try await reader.deleteCachedAudio(replacement, for: phrase, profileID: id)
        let remaining = try store.tracks(for: phrase)
        let sourceAfter = try Data(contentsOf: source)
        precondition(remaining == [generated] && initialSource == sourceAfter)
        try await reader.importAudio(from: source, for: phrase, replacing: generated, profileID: id)
        let final = try store.tracks(for: phrase)
        precondition(final.count == 1 && final[0].isImported && !FileManager.default.fileExists(atPath: generatedURL.path))
        // A line can have its own recording for one scene. Replacing that one keeps its scene and the general recording.
        let scene = DialogueCachedTrack(key: String(repeating: "e", count: 64), routeKey: DialogueScene.route(for: "story/0567"),
                                        catalogueText: phrase.text, spokenText: final[0].spokenText, speaker: final[0].speaker,
                                        previousDialogue: nil, compactPauses: false, tuning: VoiceTuning(),
                                        originalSpeakerID: final[0].originalSpeakerID, importedFilename: "Scene.wav")
        let sceneURL = cache.appendingPathComponent(scene.key + ".pcm")
        try DialogueAudioImport.convert(source, to: sceneURL)
        try store.saveTrack(scene, for: phrase)
        try await reader.importAudio(from: source, for: phrase, replacing: scene, profileID: id)
        let both = try store.tracks(for: phrase)
        let replaced = both.first(where: \.isSceneRecording)!
        precondition(both.count == 2 && both.contains(final[0]) && replaced.routeKey == scene.routeKey && replaced.key != scene.key)
        precondition(!FileManager.default.fileExists(atPath: sceneURL.path))
        try await reader.deleteCachedAudio(replaced, for: phrase, profileID: id)
        try reader.playCachedAudio(final[0], profileID: id, phrase: phrase)
        precondition(reader.playingTrackKey == final[0].key)
        try await reader.deleteCachedAudio(final[0], for: phrase, profileID: id)
        let empty = try store.tracks(for: phrase).isEmpty
        precondition(empty && reader.playingTrackKey == nil)
        print("PASS audio import, live playback without voices, safe replacement, deletion and sample-exact WAV export")
    }

    private static func stereoFixture(_ url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 11_025)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![0][i] = Float(sin(Double(i) / 16)) * 0.2
            buffer.floatChannelData![1][i] = Float(sin(Double(i) / 12)) * 0.1
        }
        try file.write(from: buffer)
    }

    private static func verify(_ url: URL, hz: Double, samples: Data) throws {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
        precondition(file.processingFormat.sampleRate == hz && file.processingFormat.channelCount == 1)
        precondition(file.length == Int64(samples.count / 2))
        let output = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: output)
        precondition(Data(bytes: output.int16ChannelData![0], count: Int(output.frameLength) * 2) == samples)
    }
}
