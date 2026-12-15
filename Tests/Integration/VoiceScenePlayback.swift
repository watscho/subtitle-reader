import AppKit
import Combine
import Foundation
@testable import ReaderCore

/// Run from the project root with SUBTITLE_TEST_VOICE_SCENES=ru or en on a Mac with Silero and an audio output.
@main @MainActor
struct VoiceScenePlayback {
    private struct Cue {
        let scene: String, at: Double, role: String, text: String
    }
    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }

    static func main() async throws {
        guard let raw = ProcessInfo.processInfo.environment["SUBTITLE_TEST_VOICE_SCENES"],
              let language = AppLanguage(rawValue: raw) else { return }
        defer { fflush(stdout) }
        print("\(raw) voice scene process \(ProcessInfo.processInfo.processIdentifier)")
        _ = NSApplication.shared
        let files = FileManager.default
        let suite = "VoiceScenePlayback-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = files.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? files.removeItem(at: root) }
        let project = URL(fileURLWithPath: files.currentDirectoryPath)
        let fixture = try String(contentsOf: project.appending(path: "Tools/voice-benchmark/scenes.tsv"), encoding: .utf8)
        let cues = try fixture.split(separator: "\n").dropFirst().map { line -> Cue in
            let f = line.split(separator: "\t")
            guard f.count == 5, let at = Double(f[1]) else { throw Failure("Malformed scene") }
            return Cue(scene: String(f[0]), at: at, role: String(f[2]), text: String(f[language == .russian ? 3 : 4]))
        }
        guard cues.count == 23 else { throw Failure("Unexpected fixture size") }

        // Count launches independently of the app's readiness flags. The wrapper then execs
        // the installed interpreter and Silero worker with the original arguments and weights.
        let source = VoiceProcess.resolveRuntime(for: .silero, installedModels: VoiceProcess.installedModelsDirectory,
                                                  developmentRuntime: project.appending(path: ".silero"))
        let bin = root.appending(path: "venv/bin")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        for asset in ["v3_en.pt", "v5_6_ru.pt"] {
            try files.createSymbolicLink(at: root.appending(path: asset), withDestinationURL: source.appending(path: asset))
        }
        let launcher = bin.appending(path: "python")
        let python = source.appending(path: "venv/bin/python").path.replacingOccurrences(of: "'", with: "'\\''")
        let log = root.appending(path: "launches")
        try "#!/bin/sh\necho launch >> \"$(dirname \"$0\")/../../launches\"\nexec '\(python)' \"$@\"\n"
            .write(to: launcher, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcher.path)
        func launches() -> Int {
            ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        let worker = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root,
                                  script: project.appending(path: "Voice/silero_worker.py"))
        let voice = SubtitleVoice(processes: [.silero: worker])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root.appending(path: "library"),
                            voice: voice, bundledCatalogue: nil)
        defer { reader.stop(prepareForNextStart: false); worker.unload() }
        reader.setInterfaceLanguage(language)
        reader.setReadingMode(.game)
        reader.prioritizeCast = true
        reader.setVolume(0)
        reader.setBackgroundVolume(0.5)
        if let path = ProcessInfo.processInfo.environment["SUBTITLE_TEST_STORY"] {
            guard language == .russian else { throw Failure("The Mandy and Jason scene uses Russian subtitles") }
            try await replayStory(path, reader: reader, voice: voice, worker: worker)
            guard launches() == 1 else { throw Failure("Expected one Silero launch across both passes") }
            return
        }
        let labels = ["jason": language.text("Jason", "Джейсон"), "lucia": language.text("Lucia", "Лусия"),
                      "background": language.text("Vendor", "Продавец")]
        func speaker(_ role: String) -> SubtitleSpeaker {
            if role == "jason" { return language == .russian ? .aidar : .jamie }
            return language == .russian ? .kseniya : .alex
        }
        for (role, label) in labels {
            let id = try reader.ensureDialogueCharacter(named: label, language: language, profileID: reader.activeGame.id)
            reader.assignCharacterVoice(speaker(role), id: id)
            reader.setCharacterPlayback(role == "background" ? .background : .foreground, id: id)
        }
        let audio = reader.dialogueFiles.audio(for: reader.activeGame.id)
        var completed = [String]()
        let subscription = reader.$queue.sink { queue in
            if let text = queue.lastCompleted?.text, text != completed.last { completed.append(text) }
        }
        defer { subscription.cancel() }
        func frame(_ cue: Cue) throws -> SubtitleFrame {
            guard let line = CharacterDialogue.parse(labels[cue.role]! + ": " + cue.text),
                  line.text == cue.text, reader.characters.isPriorityReply(line) == (cue.role != "background")
            else { throw Failure("Incorrect cast routing: " + cue.text) }
            return SubtitleFrame(hasDialogue: true, subtitles: [line])
        }
        func replay(_ scene: String, critical: Bool) async throws {
            let lines = cues.filter { $0.scene == scene }
            let start = ContinuousClock.now
            let from = completed.count
            for cue in lines {
                try await Task.sleep(until: start.advanced(by: .seconds(cue.at)), tolerance: .milliseconds(1), clock: .continuous)
                reader.receive(try frame(cue), at: ProcessInfo.processInfo.systemUptime)
                if critical { voice.confirmCriticalPressure() }
            }
            try await Task.sleep(until: start.advanced(by: .seconds(lines.last!.at + 2)), clock: .continuous)
            reader.receive(SubtitleFrame(hasDialogue: false, subtitles: []), at: ProcessInfo.processInfo.systemUptime)
            while voice.isSpeaking || reader.queue.hasPending {
                if critical { voice.confirmCriticalPressure() }
                if start.duration(to: .now) > .seconds(60) { throw Failure("Playback did not drain: " + scene) }
                try await Task.sleep(for: .milliseconds(50))
            }
            let heard = Array(completed.dropFirst(from))
            let ids = heard.map { text in lines.firstIndex { $0.text == text }.map { $0 + 1 } ?? 0 }
            print("\(raw) \(critical ? "critical cache" : "normal live") \(scene): completed \(heard.count)/\(lines.count), fixture rows \(ids), elapsed \(start.duration(to: .now)), launches \(launches())")
            guard !heard.isEmpty, ids.allSatisfy({ $0 > 0 }), Set(heard).count == heard.count else {
                throw Failure("Missing or unexpected playback: \(reader.status.english)")
            }
            if scene == "station", heard != lines.map(\.text) { throw Failure("Quiet station line did not finish") }
            if scene == "market", heard.filter({ text in lines.contains { $0.text == text && $0.role != "background" } }) != lines.filter({ $0.role != "background" }).map(\.text) {
                throw Failure("A market cast line was skipped")
            }
        }

        for scene in ["station", "junction", "market"] { try await replay(scene, critical: false) }
        var rendered = 0, audioSeconds: [String: Double] = [:]
        try files.createDirectory(at: audio, withIntermediateDirectories: true)
        for cue in cues {
            let request = DialogueAudioRequest(text: cue.text, speaker: speaker(cue.role), compactPauses: true)
            let url = audio.appending(path: (try await voice.naturalCacheKey(for: request)) + ".pcm")
            if !files.fileExists(atPath: url.path) {
                try await voice.renderCachedAudio(request, to: url)
                rendered += 1
            }
            let recording = try DialogueAudioFile.Reader(url) // Validates the header and complete PCM digest.
            // The file retains every sample. Measure the expected Game playback
            // separately so that the truncation check still covers the last word.
            let pauses = SileroPauseFilter()
            var rawBytes = 0, playableBytes = 0
            while let packet = try recording.next() {
                rawBytes += packet.data.count
                playableBytes += pauses.process(packet.data).count
            }
            playableBytes += pauses.finish().count
            guard recording.rate == Double(SileroPauseFilter.sampleRate), playableBytes > 0,
                  rawBytes == playableBytes + 2 * pauses.removedSamples else {
                throw Failure("Invalid cached line: " + cue.text)
            }
            audioSeconds[cue.text] = Double(playableBytes) / (2 * recording.rate)
        }
        voice.handleMemoryPressure(.critical)
        voice.confirmCriticalPressure()
        guard !worker.isReady, !worker.isWarming, !worker.isGenerating else { throw Failure("Worker did not unload") }
        let prior = launches()
        guard prior > 0 else { throw Failure("Live workload did not use the instrumented worker") }
        for scene in ["station", "junction", "market"] { try await replay(scene, critical: true) }

        // With no competing subtitles, every row must reach the player's dataPlayedBack
        // completion, including lines intentionally omitted by the dense queue above.
        let speed = reader.voiceSettings.speed(for: .standard)
        for cue in cues {
            let start = ProcessInfo.processInfo.systemUptime, count = completed.count
            reader.receive(try frame(cue), at: start)
            repeat {
                voice.confirmCriticalPressure()
                try await Task.sleep(for: .milliseconds(20))
                if ProcessInfo.processInfo.systemUptime - start > 15 { throw Failure("Cached line did not finish: " + cue.text) }
            } while voice.isSpeaking || reader.queue.hasPending
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            guard completed.count == count + 1, completed.last == cue.text,
                  elapsed >= audioSeconds[cue.text]! / speed - 0.15 else { throw Failure("Cached playback truncated: " + cue.text) }
        }
        guard launches() == prior, !worker.isGenerating, !worker.isWarming, !worker.isReady else {
            throw Failure("Critical replay of cached audio launched Silero")
        }
        print("\(raw): validated 23 PCM files, filled \(rendered) missing files. All 23 cached lines also played individually under critical pressure, with no worker launch.")
    }

    /// Feed the same confirmed OCR events to a warm worker and to its saved audio.
    /// The source video, frames and transcript stay outside the repository.
    private static func replayStory(_ path: String, reader: Reader, voice: SubtitleVoice, worker: VoiceProcess) async throws {
        struct Frame: Decodable {
            struct Event: Decodable { let name, text: String }
            let t, ready: Double
            let events: [Event]
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let frames = try data.split(separator: 10).map { try JSONDecoder().decode(Frame.self, from: $0) }
        let extended = ProcessInfo.processInfo.environment["SUBTITLE_TEST_LONG_STORY"] == "1"
        let cast: [String: SubtitleSpeaker] = ["Джейсон": .aidar, "Мэнди": .kseniya, "Берт": .eugene]
        // The shorter fixture is embedded in the longer exchange. Check speakers
        // independently of the OCR output without storing the video or transcript.
        let short = "МДМДМДМММДМ"
        let expected = extended ? "ДМДМДДДМД" + short + "ДМДМДМББ" : short
        for (name, speaker) in cast {
            let id = try reader.ensureDialogueCharacter(named: name, language: .russian, profileID: reader.activeGame.id)
            reader.assignCharacterVoice(speaker, id: id)
            reader.setCharacterPlayback(.foreground, id: id)
        }
        let cues = try frames.filter { !$0.events.isEmpty }.map { frame -> (Frame, SubtitleLine) in
            guard frame.events.count == 1, let event = frame.events.first, cast[event.name] != nil,
                  frame.t >= 0, frame.ready >= frame.t, frame.ready < (extended ? 90 : 30),
                  let line = CharacterDialogue.parse(event.name + ": " + event.text.replacingOccurrences(of: "\n", with: " ")),
                  reader.characters.isPriorityReply(line) else { throw Failure("Unexpected story event at \(frame.t)") }
            return (frame, line)
        }
        guard String(cues.compactMap({ $0.0.events.first?.name.first })) == expected else {
            throw Failure("Expected \(expected.count) story lines in speaker order, got \(cues.count)")
        }
        var completed = [String]()
        let subscription = reader.$queue.sink { queue in
            if let text = queue.lastCompleted?.text, text != completed.last { completed.append(text) }
        }
        defer { subscription.cancel() }
        voice.prewarm(.silero)
        let deadline = ContinuousClock.now.advanced(by: .seconds(40))
        while !worker.isReady {
            guard ContinuousClock.now < deadline else { throw Failure("Silero did not warm up") }
            try await Task.sleep(for: .milliseconds(50))
        }
        for cached in [false, true] {
            if cached {
                voice.handleMemoryPressure(.critical)
                voice.confirmCriticalPressure()
                guard !worker.isReady else { throw Failure("Worker did not unload") }
            }
            let offset = completed.count
            let start = ProcessInfo.processInfo.systemUptime
            let epoch = ContinuousClock.now
            var latest = 0.0
            for (frame, line) in cues {
                try await Task.sleep(until: epoch.advanced(by: .seconds(frame.ready)), tolerance: .milliseconds(1), clock: .continuous)
                latest = max(latest, ProcessInfo.processInfo.systemUptime - start - frame.ready)
                reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: start + frame.t)
                if cached { voice.confirmCriticalPressure() }
            }
            while voice.isSpeaking || reader.queue.hasPending {
                guard epoch.duration(to: .now) < .seconds((cues.last?.0.ready ?? 0) + 30) else { throw Failure("Story did not drain") }
                try await Task.sleep(for: .milliseconds(30))
            }
            let heard = Array(completed.dropFirst(offset))
            print("Story cached=\(cached) completed=\(heard.count)/\(cues.count) max delivery delay=\(latest * 1000) ms")
            guard heard == cues.map({ $0.1.text }) else { throw Failure("Story playback differs from the confirmed lines") }
        }
    }
}
