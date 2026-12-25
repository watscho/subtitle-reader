import Darwin
import Foundation

@main @MainActor
struct VoiceWorkerLifetimeTests {
    static func main() async throws {
        try await independentDeadlines()
        if CommandLine.arguments.contains("--real-minute") {
            try await realMinute()
        }
    }

    private final class Clock {
        private var now = 0.0
        private var timers: [(Double, DispatchWorkItem)] = []
        func schedule(after delay: Double, _ work: DispatchWorkItem) { timers.append((now + delay, work)) }
        func advance(by seconds: Double) {
            now += seconds
            let due = timers.filter { $0.0 <= now }
            timers.removeAll { $0.0 <= now }
            for (_, work) in due { work.perform() }
        }
    }

    private static func independentDeadlines() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: root.appending(path: "venv/bin"), withIntermediateDirectories: true)
        try files.createDirectory(at: root.appending(path: "model"), withIntermediateDirectories: true)
        let python = root.appending(path: "venv/bin/python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        for file in ["v5_6_ru.pt", "kokoro-v1.0.int8.onnx", "voices-v1.0.bin",
                     "model/config.json", "model/model.safetensors", "model/tokenizer.json"] {
            try Data().write(to: root.appending(path: file))
        }
        let script = root.appending(path: "worker.py")
        try #"""
import json, os, sys, time
from pathlib import Path
root = Path(sys.argv[1])
(root/(sys.argv[2] if len(sys.argv) > 2 else 'silero')).write_text(str(os.getpid()))
print('{"ready":true}', flush=True)
for line in sys.stdin:
    r = json.loads(line)
    if r == {"control": "trimFreeMemory"}:
        with (root/'trimmed').open('a') as log:
            print('trim', file=log)
        continue
    text = r['text']
    (root/('started-' + text)).touch()
    while not (root/('allow-' + text)).exists():
        time.sleep(0.005)
    if text == 'stream':
        packet = json.dumps({'id': r['id'], 'pcm': 'AQID' * 8192, 'finished': False})
        for _ in range(512):
            print(packet)
        print(json.dumps({'id': r['id'], 'finished': True}), flush=True)
        continue
    print(json.dumps({'id': r['id'], 'pcm': 'AQI='}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)

        let clock = Clock()
        func worker(_ backend: VoiceBackend) -> VoiceProcess {
            VoiceProcess(backend, installedModels: nil, developmentRuntime: root, script: script,
                         scheduleIdleCheck: clock.schedule)
        }
        func started(_ line: String) -> Bool { files.fileExists(atPath: root.appending(path: "started-" + line).path) }
        func allow(_ line: String) throws { try Data().write(to: root.appending(path: "allow-" + line)) }
        func pid(_ backend: String) throws -> pid_t {
            guard let pid = try pid_t(String(contentsOf: root.appending(path: backend), encoding: .utf8)) else {
                throw Failure("Missing child PID")
            }
            return pid
        }
        let silero = worker(.silero), kokoro = worker(.kokoro)
        defer { silero.unload(); kokoro.unload() }
        silero.prewarm()
        kokoro.prewarm()
        try await wait("Workers did not start") { silero.isReady && kokoro.isReady }
        let sileroPID = try pid("silero"), kokoroPID = try pid("kokoro")
        clock.advance(by: 40)
        var abandonedEvents = 0
        silero.request(id: UUID(), text: "abandoned", speaker: .kseniya) { _, consumed in
            abandonedEvents += 1
            consumed()
        }
        try await wait("Silero did not begin generation") { started("abandoned") }
        kokoro.prewarm() // Reselecting a resident voice does not extend its lifetime.
        clock.advance(by: 19)
        precondition(kokoro.isReady)
        clock.advance(by: 1)
        try await wait("The idle Kokoro child was not terminated") { kill(kokoroPID, 0) == -1 && errno == ESRCH }
        precondition(silero.isGenerating && silero.isReady)
        silero.cancel()
        silero.unloadIfIdle()
        clock.advance(by: 90)
        precondition(silero.isReady && silero.isGenerating, "Soft cancellation must allow Silero to drain its request")

        var completed = false
        func generate(_ text: String) {
            completed = false
            silero.request(id: UUID(), text: text, speaker: .kseniya) { event, consumed in
                if case .finished = event { completed = true }
                consumed()
            }
        }
        generate("new")
        try allow("abandoned")
        try await wait("Silero did not begin the next request") { started("new") }
        silero.unloadIfIdle()
        clock.advance(by: 61)
        precondition(abandonedEvents == 0 && silero.isGenerating && silero.isReady)
        try allow("new")
        try await wait("New request did not complete") { completed }
        precondition(!silero.isGenerating)
        clock.advance(by: 59)
        precondition(silero.isReady)
        generate("recent")
        try allow("recent")
        try await wait("Recent request did not complete") { completed }
        clock.advance(by: 59)
        precondition(silero.isReady, "A new request must reset only its own idle deadline")
        clock.advance(by: 1)
        try await wait("The Silero child did not exit at its own deadline") { kill(sileroPID, 0) == -1 && errno == ESRCH }
        generate("restarted")
        try allow("restarted")
        try await wait("Cold restart failed") { completed }
        let restartedPID = try pid("silero")
        precondition(restartedPID != sileroPID)
        silero.unloadIfIdle()
        try await wait("Pressure did not unload the idle child") { kill(restartedPID, 0) == -1 && errno == ESRCH }

        // Hold the final PCM packet so that the output reader cannot advance without a
        // consumer acknowledgement. Soft cancellation must drain it and arm idle expiry.
        var staleAcknowledgement: (() -> Void)?
        var staleTerminal = false
        silero.request(id: UUID(), text: "detached", speaker: .kseniya) { event, consumed in
            if case .audio = event { staleAcknowledgement = consumed }
            else { staleTerminal = true }
        }
        try allow("detached")
        try await wait("No PCM to cancel") { staleAcknowledgement != nil }
        silero.cancel()
        silero.unloadIfIdle()
        precondition(silero.isReady && silero.isGenerating)
        try await wait("Cancelled Silero never drained its terminal packet") { !silero.isGenerating }
        clock.advance(by: 60)
        precondition(!silero.isReady && !staleTerminal)

        // Old EOF and consumer callbacks can arrive after a replacement child starts.
        // Start that child synchronously from the failure delivered by closeProcess().
        var failed = 0
        var replacementAcknowledgement: (() -> Void)?
        completed = false
        silero.request(id: UUID(), text: "closing", speaker: .kseniya) { event, consumed in
            if case .failed = event {
                failed += 1
                silero.request(id: UUID(), text: "replacement", speaker: .kseniya) { event, consumed in
                    if case .audio = event { replacementAcknowledgement = consumed }
                    else if case .finished = event { completed = true }
                }
            }
            consumed()
        }
        try await wait("Request failed to start before close") { started("closing") }
        silero.unload()
        try await wait("Reentrant replacement failed to start") { started("replacement") }
        try allow("replacement")
        try await wait("Replacement produced no PCM") { replacementAcknowledgement != nil }
        staleAcknowledgement?()
        clock.advance(by: 61)
        try await Task.sleep(for: .milliseconds(50))
        precondition(silero.isGenerating && failed == 1 && !completed)
        replacementAcknowledgement?()
        try await wait("Old child terminated its replacement") { completed }

        // EOF would hide a growing autorelease pool. Keep the same pipe open
        // while reading 16 MiB of JSON in responses larger than one PCM packet.
        func liveBytes() -> Int {
            var stats = malloc_statistics_t()
            malloc_zone_statistics(nil, &stats)
            return Int(stats.size_in_use)
        }
        let before = liveBytes()
        var decoded = 0
        completed = false
        silero.request(id: UUID(), text: "stream", speaker: .kseniya) { event, consumed in
            if case .audio(let data, _) = event { decoded += data.count }
            if case .finished = event { completed = true }
            consumed()
        }
        try allow("stream")
        try await wait("Voice stream did not finish", seconds: 15) { completed }
        let growth = liveBytes() - before
        guard decoded == 12 * 1024 * 1024, silero.isReady, growth < 6 * 1024 * 1024 else {
            throw Failure("Decoded \(decoded) bytes with \(growth) additional live bytes before worker exit")
        }

        // Exercise the control message on the real process pipe while computation is pending.
        // The Python bootstrap's allocator operations are tested separately.
        let experimental = root.appending(path: "experimental_worker.py")
        try files.copyItem(at: script, to: experimental)
        try "import runpy, sys\nsys.argv = sys.argv[1:]\nrunpy.run_path(sys.argv[0], run_name='__main__')\n"
            .write(to: root.appending(path: "mlx_worker_bootstrap.py"), atomically: true, encoding: .utf8)
        let voxClock = Clock()
        let vox = VoiceProcess(.voxcpm2, installedModels: nil, developmentRuntime: root, script: experimental,
                               scheduleIdleCheck: voxClock.schedule)
        defer { vox.unload() }
        let trimmed = root.appending(path: "trimmed")
        func trimCount() -> Int {
            ((try? String(contentsOf: trimmed, encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        vox.prewarm()
        try await wait("Vox did not become ready") { vox.isReady }
        let warmVoxPID = try pid("voxcpm2")
        voxClock.advance(by: 2)
        try await wait("Vox did not clear its free buffers after warm-up") { trimCount() == 1 }

        func generateVox(_ text: String) {
            completed = false
            vox.request(id: UUID(), text: text, speaker: .voxFemaleRU) { event, consumed in
                if case .finished = event { completed = true }
                consumed()
            }
        }
        generateVox("between lines")
        try allow("between lines")
        try await wait("Vox did not complete its next line") { completed }
        voxClock.advance(by: 1)
        generateVox("short gap")
        try await wait("Vox did not start after a short gap") { started("short gap") }
        voxClock.advance(by: 1)
        try allow("short gap")
        try await wait("Vox did not complete after the short gap") { completed }
        try await Task.sleep(for: .milliseconds(30))
        precondition(trimCount() == 1, "A request within the grace period must cancel the pending idle trim")
        voxClock.advance(by: 2)
        try await wait("Vox did not clear its free buffers between exchanges") { trimCount() == 2 }
        let resumedVoxPID = try pid("voxcpm2")
        precondition(vox.isReady && resumedVoxPID == warmVoxPID, "Trimming must keep the model ready in the same process")

        completed = false
        vox.request(id: UUID(), text: "pressure", speaker: .voxFemaleRU) { event, consumed in
            if case .finished = event { completed = true }
            consumed()
        }
        try await wait("Vox did not start") { started("pressure") }
        vox.trimFreeMemory()
        vox.trimFreeMemory()
        vox.unloadIfIdle()
        try allow("pressure")
        try await wait("The foreground line or pressure control was lost") {
            completed && trimCount() == 3
        }
        let controlLog = try String(contentsOf: trimmed, encoding: .utf8)
        precondition(controlLog == String(repeating: "trim\n", count: 3) && vox.isReady)

        // A warning must follow the actual child across coordinator job changes. A
        // detached Silero can finish after its owner has moved on to another backend.
        silero.releaseOnIdle = true
        generate("detached at warning")
        try await wait("Silero did not start at warning") { started("detached at warning") }
        let detachedPID = try pid("silero")
        silero.cancel()
        kokoro.releaseOnIdle = true
        var otherCompleted = false
        kokoro.request(id: UUID(), text: "other backend at warning", speaker: .heart) { event, consumed in
            if case .finished = event { otherCompleted = true }
            consumed()
        }
        try await wait("Kokoro did not start at warning") { started("other backend at warning") }
        try allow("detached at warning")
        try await wait("Detached Silero remained resident at warning") { kill(detachedPID, 0) == -1 && errno == ESRCH }
        precondition(!completed && kokoro.isGenerating && kokoro.isReady)
        try allow("other backend at warning")
        try await wait("Kokoro remained resident after its last request") { otherCompleted && !kokoro.isReady }

        var terminalCount = 0
        silero.request(id: UUID(), text: "first at warning", speaker: .kseniya) { event, consumed in
            if case .finished = event {
                terminalCount += 1
                generate("next at warning")
            }
            consumed()
        }
        try await wait("Silero did not restart at warning") { started("first at warning") }
        let continuedPID = try pid("silero")
        try allow("first at warning")
        try await wait("Terminal callback did not start its next request") { started("next at warning") }
        let nextPID = try pid("silero")
        precondition(terminalCount == 1 && silero.isGenerating && nextPID == continuedPID)
        try allow("next at warning")
        try await wait("Completed worker kept its weights at warning") { completed && kill(continuedPID, 0) == -1 && errno == ESRCH }
        let manifest = URL(fileURLWithPath: "Voice/terattsv2.files")
        for line in try String(contentsOf: manifest, encoding: .utf8).split(separator: "\n") {
            let file = root.appending(path: String(line.split(separator: " ")[2]))
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: file)
        }
        let tera = worker(.terattsv2)
        let voice = SubtitleVoice(processes: [.terattsv2: tera])
        defer { voice.stop(releaseIdle: true) }
        voice.handleMemoryPressure(.warning)
        voice.prewarm(.terattsv2)
        precondition(!tera.isWarming && !tera.isReady)
        voice.setTeraGameSession(true)
        voice.prewarm(.terattsv2, extendIdleLifetime: true)
        try await wait("Tera did not warm at game start") { tera.isReady }
        let warmPID = try pid("terattsv2")
        for speaker in [SubtitleSpeaker.teraF1, .teraM1, .teraF2, .teraM5] {
            clock.advance(by: 29)
            precondition(tera.isReady)
            let text = speaker.rawValue
            tera.request(id: UUID(), text: text, speaker: speaker) { _, consumed in consumed() }
            try await wait("Tera did not start") { started(text) }
            clock.advance(by: 2)
            precondition(tera.isGenerating)
            try allow(text)
            try await wait("Tera did not finish") { !tera.isGenerating }
            let currentPID = try pid("terattsv2")
            precondition(tera.isReady && currentPID == warmPID)
        }
        clock.advance(by: 30)
        precondition(!tera.isReady)
        voice.handleMemoryPressure(.normal)
        voice.prewarm(.terattsv2)
        try await wait("Tera did not reload") { tera.isReady }
        clock.advance(by: 59)
        precondition(tera.isReady)
        clock.advance(by: 1)
        precondition(!tera.isReady)
        voice.prewarm(.terattsv2)
        try await wait("Tera did not warm before pressure change") { tera.isReady }
        voice.handleMemoryPressure(.warning)
        clock.advance(by: 29)
        precondition(tera.isReady)
        voice.handleMemoryPressure(.critical)
        precondition(!tera.isReady)
        voice.handleMemoryPressure(.warning)
        voice.prewarm(.terattsv2)
        try await wait("Tera did not warm before Stop") { tera.isReady }
        voice.stop(releaseIdle: true)
        precondition(!tera.isReady)
        print("Tera game warmup, four voices, 30/60 second idle deadlines, critical pressure and Stop passed.")
        print("Independent worker expiry, cancellation, cold restart and pressure cleanup passed.")
    }

    // Optional on a Mac with the Russian Silero pack installed.
    private static func realMinute() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let process = VoiceProcess(.silero, installedModels: VoiceProcess.installedModelsDirectory,
                                   developmentRuntime: root.appending(path: ".silero"),
                                   script: root.appending(path: "Voice/silero_worker.py"))
        defer { process.unload() }
        func generate() async throws -> Int {
            var bytes = 0
            return try await withCheckedThrowingContinuation { continuation in
                process.request(id: UUID(), text: "Всё готово.", speaker: .kseniya) { event, consumed in
                    switch event {
                    case .audio(let data, _): bytes += data.count; consumed()
                    case .finished: continuation.resume(returning: bytes)
                    case .failed: continuation.resume(throwing: Failure("Silero generation failed"))
                    }
                }
            }
        }
        let first = try await generate()
        let end = ContinuousClock.now
        guard process.isReady else { throw Failure("Silero was not ready after generating the first line") }
        // A single long sleep can wake after the deadline on a busy Mac.
        try await wait("Silero remained loaded past the 60-second deadline", seconds: 66) { !process.isReady }
        let elapsed = end.duration(to: .now)
        guard elapsed >= .seconds(59.99) else { throw Failure("Silero expired early at \(elapsed)") }
        let next = try await generate()
        guard first > 0, next > 0, process.isReady else { throw Failure("The cold restart produced no speech") }
        print("Real Silero expired after \(elapsed) idle. Both lines generated PCM (\(first), \(next) bytes).")
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private static func wait(_ message: String, seconds: Double = 5, for condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !condition() {
            if ContinuousClock.now > deadline { throw Failure(message) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
