import Foundation

@main
@MainActor
struct VoicePressureSynthesisTests {
    static func main() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let bin = root.appendingPathComponent("venv/bin")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appendingPathComponent("python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        try Data([1]).write(to: root.appendingPathComponent("v5_6_ru.pt"))
        let script = root.appendingPathComponent("worker.py")
        // The worker holds each requested line after its first packet until released by the test.
        try #"""
import base64, json, sys, time
from pathlib import Path
if sys.argv[-1] == "delivery":
    # Hold a genuine cache-key lookup on the disk queue to exercise publication ordering.
    root = Path(__file__).parent
    (root / "disk busy").touch()
    for _ in range(1000):
        if (root / "release disk").exists(): break
        time.sleep(.01)
    else: sys.exit(1)
    print("neutral")
    sys.exit()
root = Path(sys.argv[1])
print('{"ready":true}', flush=True)
for line in sys.stdin:
    r = json.loads(line)
    with (root / "requests").open("a") as log:
        print(r["text"], file=log)
    data = base64.b64encode(bytes([23, 0]) * 1024).decode()
    print(json.dumps({"id": r["id"], "pcm": data, "finished": False}), flush=True)
    while not (root / r["text"]).exists():
        time.sleep(.01)
    print(json.dumps({"id": r["id"], "finished": True}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)
        let process = VoiceProcess(.silero, installedModels: nil, developmentRuntime: root, script: script)
        defer { process.unload() }
        let keyProcess = VoiceProcess(.qwenDesign, installedModels: nil, developmentRuntime: root, script: script)
        let engine = DialogueAudioSynthesis(processes: [.silero: process, .qwenDesign: keyProcess])
        let cache = root.appendingPathComponent("cache")
        func req(_ text: String) -> DialogueAudioRequest { .init(text: text, speaker: .kseniya) }
        func release(_ text: String) throws { try Data().write(to: root.appendingPathComponent(text)) }
        func calls() -> [String] {
            ((try? String(contentsOf: root.appendingPathComponent("requests"), encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
        }
        func partials() -> [String] {
            ((try? files.contentsOfDirectory(atPath: cache.path)) ?? []).filter { $0.hasSuffix(".partial") }
        }
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else { throw NSError(domain: message, code: 1) }
        }
        func until(_ description: String, _ condition: () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(5)
            while !condition() {
                try check(Date() < deadline, "Timeout: " + description + " requests: " + calls().joined(separator: ", "))
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        var published: [String] = []
        engine.onCachedAudio = { request, _ in published.append(request.text) }
        var packets = 0, finishes = 0, failures = 0
        var skipped: [String] = []
        func live(_ text: String, in directory: URL?) {
            engine.speak(req(text), in: directory, capacity: { true }, skipped: { skipped.append(text) }) { event in
                switch event {
                case .audio: packets += 1
                case .finished: finishes += 1; engine.endLive()
                case .failed: failures += 1; engine.endLive()
                }
            }
        }

        // A transient critical signal grants unfinished live synthesis time to finish.
        live("saved", in: cache)
        try await until("first packet") { packets == 1 }
        engine.setMemoryPressure(.warning)
        engine.cancelLiveIfMemoryPressureIsCritical()
        engine.setMemoryPressure(.critical)
        engine.setMemoryPressure(.normal)
        engine.cancelLiveIfMemoryPressureIsCritical()
        try release("saved")
        try await until("completed live") { finishes == 1 }
        try check(calls() == ["saved"] && skipped.isEmpty, "Transient pressure cut playback short")

        // An active live miss is skipped only on a persistent critical signal, even with PCM in its spool.
        live("unfinished", in: cache)
        try await until("partial live audio") { packets == 2 && !partials().isEmpty }
        engine.setMemoryPressure(.critical)
        try check(skipped.isEmpty, "Critical signal preempted the idle cleanup grace period")
        engine.cancelLiveIfMemoryPressureIsCritical()
        engine.cancelLiveIfMemoryPressureIsCritical()
        try await until("cancelled live spool") { partials().isEmpty }
        try check(skipped == ["unfinished"] && !published.contains("unfinished") && failures == 0,
                  "Critical cancellation failed to yield one quiet skip")

        live("no directory", in: nil)
        live("critical lookup", in: cache)
        engine.setMemoryPressure(.normal) // disk lookup callback has not yet run
        try await until("late critical miss skipped") { skipped.contains("critical lookup") }
        try check(skipped == ["unfinished", "no directory", "critical lookup"] && calls() == ["saved", "unfinished"],
                  "A missing line submitted under pressure started after recovery")

        engine.setMemoryPressure(.critical)
        live("saved", in: cache)
        engine.cancelLiveIfMemoryPressureIsCritical()
        try await until("cache hit under pressure") { finishes == 2 }
        try check(packets == 3 && failures == 0 && calls() == ["saved", "unfinished"], "Cache hit needed synthesis")

        // A manual batch resumes at the unfinished line. Recovery does not resurrect the skipped live line.
        var progress: [Int] = []
        var batchDone = false
        engine.prepare([req("saved"), req("manual"), req("last")], in: cache,
                       progress: { done, _ in progress.append(done) }) { error in
            precondition(error == nil); batchDone = true
        }
        engine.setMemoryPressure(.normal)
        try await until("manual partial") { calls().last == "manual" && !partials().isEmpty }
        engine.setMemoryPressure(.critical)
        try await until("paused manual spool") { partials().isEmpty }
        try check(progress == [0, 1] && !batchDone && !published.contains("manual"), "Lost batch cursor")
        engine.setMemoryPressure(.warning)
        try release("manual"); try release("last")
        // Disk round trip while at warning. The paused batch cannot race a new worker.
        live("saved", in: cache)
        try await until("cache hit at warning") { finishes == 3 }
        try check(calls().filter { $0 == "manual" }.count == 1, "Batch restarted before normal pressure")
        engine.setMemoryPressure(.normal)
        try await until("batch completion") { batchDone }
        try check(progress == [0, 1, 2, 3] && Array(calls().suffix(3)) == ["manual", "manual", "last"],
                  "Batch restarted completed items or lost unfinished work")

        let output = cache.appendingPathComponent(String(repeating: "a", count: 64) + ".pcm")
        let render = Task { try await engine.renderCachedAudio(req("edit"), to: output) }
        try await until("manual edit partial") { !partials().isEmpty }
        engine.setMemoryPressure(.critical)
        try await until("edit unpublished") { partials().isEmpty }
        try check(!files.fileExists(atPath: output.path), "Partial regenerated track published")
        live("saved", in: cache)
        try await until("saved playback while edit paused") { finishes == 4 }
        try release("edit")
        engine.setMemoryPressure(.normal)
        try await render.value
        try DialogueAudioFile.validate(output)
        try check(Array(calls().suffix(2)) == ["edit", "edit"], "Paused manual edit did not resume")

        engine.setMemoryPressure(.critical)
        let cancelURL = cache.appendingPathComponent(String(repeating: "b", count: 64) + ".pcm")
        let cancel = Task { try await engine.renderCachedAudio(req("cancel parked"), to: cancelURL) }
        await Task.yield()
        cancel.cancel()
        do {
            try await cancel.value
            throw NSError(domain: "Parked render ignored task cancellation", code: 1)
        } catch is CancellationError {}
        engine.setMemoryPressure(.normal)
        try check(!calls().contains("cancel parked") && !files.fileExists(atPath: cancelURL.path) && failures == 0,
                  "Cancelled edit was restarted")

        // Replacing or stopping a line in the grace period must not orphan a worker still
        // generating it. In normal operation a cancelled Silero request may finish in place.
        let beforeStop = packets
        live("stopped before recheck", in: nil)
        try await until("line to stop") { packets > beforeStop }
        engine.setMemoryPressure(.critical)
        engine.endLive()
        engine.cancelLiveIfMemoryPressureIsCritical()
        try check(!process.isReady, "Stopped turn kept its generating Silero worker under critical pressure")

        // Pressure can arrive between end of generation and atomic publication. A cache hit
        // during that interval must leave the completed manual edit intact.
        engine.setMemoryPressure(.normal)
        let commitURL = cache.appendingPathComponent(String(repeating: "c", count: 64) + ".pcm")
        let committing = Task { try await engine.renderCachedAudio(req("commit"), to: commitURL) }
        try await until("manual commit spool") { !partials().isEmpty }
        let key = Task { try await engine.naturalCacheKey(for: .init(text: "Other", speaker: .qwenDesignRussian,
                                                                     previousDialogue: "Earlier")) }
        try await until("disk busy") { files.fileExists(atPath: root.appendingPathComponent("disk busy").path) }
        try release("commit")
        try await until("manual synthesis finished") { !process.isGenerating }
        engine.setMemoryPressure(.critical)
        var played = false
        engine.playCachedAudio(at: output, capacity: { true }) { event in
            if case .finished = event { played = true; engine.endLive() }
        }
        try release("release disk")
        _ = try await key.value
        try await committing.value
        try DialogueAudioFile.validate(commitURL)
        try await until("existing track played during publication") { played }
        engine.setMemoryPressure(.normal)
        let oldCalls = calls()
        live("library-only lookup", in: cache)
        engine.preventLiveGeneration()
        try await until("library-only cache miss skipped") { skipped.last == "library-only lookup" }
        let beforeLibraryHit = finishes
        live("saved", in: cache)
        engine.preventLiveGeneration()
        try await until("library-only cache hit played") { finishes == beforeLibraryHit + 1 }
        try check(calls() == oldCalls, "Changing mode during the lookup launched live synthesis")

        // A saved line can keep playing after the decoder has handed all its
        // packets to the player. Hold that turn open while the next one runs.
        func holdPlayback() async throws {
            var handedOff = false
            engine.speak(req("saved"), in: cache, capacity: { true }) { event in
                if case .finished = event { handedOff = true }
            }
            try await until("existing line handed to player") { handedOff }
        }
        process.prewarm()
        try await until("resident Silero") { process.isReady }
        try await holdPlayback()
        engine.prepareNext(req("ahead"), in: cache)
        engine.prepareNext(req("too far"), in: cache)
        try await until("private spool") { calls().last == "ahead" && !partials().isEmpty }
        try release("ahead")
        try await until("ready before dequeue") { engine.nextDuration != nil }
        try check(engine.nextSampleRate == 24_000, "Lost the prepared reply's sample rate")
        try check(!published.contains("ahead") && partials().count == 1, "Premature publication")
        let prior = finishes
        engine.endLive(keepNext: true)
        live("ahead", in: cache)
        try await until("joined completed spool") { finishes == prior + 1 }
        try check(calls().filter { $0 == "ahead" }.count == 1 && !calls().contains("too far") &&
                  published.filter { $0 == "ahead" }.count == 1, "Duplicate preparation or publication")
        try check(engine.nextSampleRate == nil, "A dequeued recording still looks ready")

        try await holdPlayback()
        engine.prepareNext(req("ahead"), in: cache)
        try await until("cached reply sample rate") { engine.nextSampleRate == 24_000 }
        engine.cancelNext()
        try check(engine.nextDuration == nil && engine.nextSampleRate == nil, "A cancelled reply still looks ready")
        engine.endLive()

        try await holdPlayback()
        engine.prepareNext(req("in flight"), in: cache)
        try await until("in-flight spool") { !partials().isEmpty }
        engine.endLive(keepNext: true)
        let beforeJoin = packets
        live("in flight", in: cache)
        try await until("joined first packet") { packets == beforeJoin + 1 }
        try release("in flight")
        try await until("joined terminal event") { finishes == prior + 2 }
        try check(calls().filter { $0 == "in flight" }.count == 1, "Restarted a joined request")

        try await holdPlayback()
        engine.prepareNext(req("corrected"), in: cache)
        try release("corrected")
        try await until("private corrected line") { engine.nextDuration != nil }
        engine.endLive(keepNext: true)
        live("saved", in: cache)
        try await until("different line replaced the spool") { finishes == prior + 3 && partials().isEmpty }
        try check(!published.contains("corrected"), "Wrong voice entered the cache")

        try await holdPlayback()
        engine.prepareNext(req("pressure"), in: cache)
        try await until("speculative pressure packet") { !partials().isEmpty }
        engine.setMemoryPressure(.critical)
        engine.cancelLiveIfMemoryPressureIsCritical()
        try await until("speculative spool removed") { partials().isEmpty }
        engine.endLive()
        try check(!published.contains("pressure") && failures == 0, "Pressure leaked speculative audio")
        print("Voice pressure tests passed for live cache hits, skipped lines, manual preparation and track regeneration.")
    }
}
