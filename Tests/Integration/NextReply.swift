import AppKit
@testable import ReaderCore

/// Keep the first voice audible to the player (at zero output volume) while
/// observing exactly when the worker receives the next confirmed reply.
@main @MainActor
struct NextReply {
    private static func wait(_ reason: String, until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < end else { throw NSError(domain: reason, code: 1) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func main() async throws {
        _ = NSApplication.shared
        let files = FileManager.default
        let suite = "NextReply-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? files.removeItem(at: root) }
        let bin = root.appending(path: "venv/bin")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appending(path: "python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        try Data([1]).write(to: root.appending(path: "v5_6_ru.pt"))
        let script = root.appending(path: "worker.py")
        try #"""
import base64, json, sys
from pathlib import Path
root = Path(sys.argv[1])
with (root / "launches").open("a") as f:
    print("launch", file=f)
print('{"ready":true}', flush=True)
for line in sys.stdin:
    r = json.loads(line)
    with (root / "calls").open("a") as f:
        print(r["speaker"], r["text"], file=f)
    count = 48000 if r["text"].startswith("Первая") else 6000
    pcm = bytes([50, 0])*count
    if r["text"] == "Первая фраза.":
        pcm = bytes([0, 40])*count + bytes(2*4800)
    if r["text"] == "Проверка пауз.":
        word = bytes([0, 40])*3600
        pcm = word + bytes(2*28800) + word
    print(json.dumps({"id": r["id"], "pcm": base64.b64encode(pcm).decode()}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)
        let process = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script)
        let voice = SubtitleVoice(processes: [.silero: process])
        // This tiny fixture requires an idle worker. The pressure tests cover
        // cancellation and unloading when the system reports a warning.
        voice.handleMemoryPressure(.normal)
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root.appending(path: "library"),
                            voice: voice, bundledCatalogue: nil)
        defer { reader.stop(prepareForNextStart: false) }
        reader.setReadingMode(.game)
        reader.setVolume(0)
        reader.setSpeaker(.aidar)
        func calls() -> [String] {
            let text = try? String(contentsOf: root.appending(path: "calls"), encoding: .utf8)
            return (text ?? "").split(separator: "\n").map(String.init)
        }
        func send(_ text: String) {
            var line = SubtitleLine(text: text)!
            line.occurrenceID = UUID()
            reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: ProcessInfo.processInfo.systemUptime)
        }
        send("Первая фраза.")
        try await wait("First voice did not start") { calls().count == 1 && voice.isSpeaking && !voice.isSynthesizing }
        send("Вторая фраза.")
        try await wait("Missing second request") { calls().count >= 2 }
        precondition(reader.queue.lastCompleted == nil && reader.queue.count == 1,
                     "The second synthesis waited for the first playback to finish")
        try await wait("Playback did not drain") { !voice.isSpeaking && !reader.queue.hasPending }
        precondition(reader.queue.lastCompleted?.text == "Вторая фраза.")
        precondition(calls() == ["aidar Первая фраза.", "aidar Вторая фраза."])
        precondition(abs(voice.remainingNormalSeconds(estimate: 0) - 0.25) < 0.0001,
                     "A previous buffer callback ended the following reply")
        print("PASS prepared one reply during playback and played it once")

        func launches() throws -> Int {
            try String(contentsOf: root.appending(path: "launches"), encoding: .utf8)
                .split(separator: "\n").count
        }
        send("Первая фраза при предупреждении.")
        try await wait("Missing active speech") { calls().count == 3 && voice.isSpeaking && !voice.isSynthesizing }
        let before = try launches()
        voice.handleMemoryPressure(.warning)
        precondition(process.isReady && !voice.canPrepareNext, "Warning unloaded the voice during dialogue")
        send("Следующая фраза.")
        try await wait("Queued voice did not finish") { !voice.isSpeaking && !reader.queue.hasPending }
        let after = try launches()
        precondition(before == after && calls().count == 4)
        precondition(reader.queue.lastCompleted?.text == "Следующая фраза.")
        try await wait("Warning kept idle voice resident") { !process.isReady && !process.isWarming }
        send("Снова говорим.")
        try await wait("Voice did not restart") { calls().count == 5 && !voice.isSpeaking }
        precondition(process.isReady)
        voice.handleMemoryPressure(.critical)
        precondition(!process.isReady && !process.isWarming)
        print("PASS warning reused active Silero, idle and critical pressure released it")

        voice.handleMemoryPressure(.normal)
        let phrase = "Проверка пауз."
        let request = DialogueAudioRequest(text: phrase, speaker: .aidar)
        let key = try await voice.naturalCacheKey(for: request)
        let audio = reader.dialogueFiles.audio(for: reader.activeGame.id).appending(path: key + ".pcm")
        func checkPlayback(_ seconds: Double) async throws {
            precondition(voice.isSpeaking)
            try await wait("Pause fixture did not finish") { !voice.isSpeaking && !reader.queue.hasPending }
            precondition(reader.queue.lastCompleted?.text == phrase)
            // Once the player stops the sample clock is unavailable. The
            // normal-speed estimate then reports the complete scheduled PCM.
            let scheduled = voice.remainingNormalSeconds(estimate: 0)
            precondition(abs(scheduled - seconds) < 0.0001, "Scheduled \(scheduled), expected \(seconds)")
        }
        send(phrase)
        try await checkPlayback(0.425)
        let original = try Data(contentsOf: audio)
        let recording = try DialogueAudioFile.Reader(audio)
        precondition(recording.duration == 1.5)
        reader.repeatLastSubtitle()
        try await checkPlayback(1.5)
        reader.setReadingMode(.movie)
        send(phrase)
        try await checkPlayback(1.5)
        reader.setReadingMode(.game)
        send(phrase)
        try await checkPlayback(0.425)
        let afterPlayback = try Data(contentsOf: audio)
        precondition(original == afterPlayback && calls().count == 6)
        print("PASS live and cached Game pauses, full replay and Movie audio, unchanged cache")
    }
}
