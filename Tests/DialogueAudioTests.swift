import AVFoundation
import CryptoKit
import Darwin
import Foundation

@main
@MainActor
struct DialogueAudioTests {
    private static let files = FileManager.default

    static func main() async throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--abandon-pcm" {
            let writer = try DialogueAudioFile.Writer(URL(fileURLWithPath: CommandLine.arguments[2]))
            try writer.append(Data(repeating: 1, count: 1024), rate: 24_000)
            withExtendedLifetime(writer) { _exit(17) }
        }
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try checkFiles(in: root)
        try checkAAC(in: root)
        if CommandLine.arguments.contains("--real-voice") {
            try await checkRecordedTiming(in: root)
            try await checkOutputChange(in: root)
        }
        try checkKeys(in: root)
        try checkInstallerIdentity()
        try await checkLegacyKeys(in: root)
        try await checkScheduling(in: root)
        if CommandLine.arguments.contains("--real-voice") { try await checkRealVoice(in: root) }
        print("Dialogue audio file integrity, voice identities, effective context, streaming, reuse, preparation and cancellation passed.")
    }

    private static func checkFiles(in root: URL) throws {
        let directory = root.appendingPathComponent("files")
        let url = directory.appendingPathComponent(String(repeating: "a", count: 64) + ".pcm")
        let payload = Data(repeating: 12, count: DialogueAudioFile.chunkSize * 16)
        do {
            let writer = try DialogueAudioFile.Writer(url)
            try writer.append(payload, rate: 44_100)
            precondition(!files.fileExists(atPath: url.path))
            let prefix = try writer.read(at: 0)!
            precondition(prefix.data.count == DialogueAudioFile.chunkSize && prefix.rate == 44_100)
        }
        let abandoned = try files.contentsOfDirectory(atPath: directory.path)
        precondition(abandoned.isEmpty)
        let crashed = Process()
        crashed.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        crashed.arguments = ["--abandon-pcm", url.path]
        try crashed.run()
        crashed.waitUntilExit()
        precondition(crashed.terminationStatus == 17)
        let staleFiles = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        precondition(staleFiles.count == 1 && staleFiles[0].pathExtension == "partial")
        let unrelated = directory.appendingPathComponent(".user.partial")
        try Data("keep".utf8).write(to: unrelated)
        let partialLink = directory.appendingPathComponent(".\(UUID().uuidString).partial")
        try files.createSymbolicLink(at: partialLink, withDestinationURL: unrelated)
        let writer = try DialogueAudioFile.Writer(url)
        try writer.append(payload, rate: 44_100)
        DialogueAudioFile.removeAbandonedWrites(in: directory)
        precondition(!files.fileExists(atPath: staleFiles[0].path))
        precondition(files.fileExists(atPath: unrelated.path) && files.fileExists(atPath: partialLink.path))
        try writer.finish()
        let reader = try DialogueAudioFile.Reader(url)
        var read = Data()
        while let packet = try reader.next() {
            precondition(packet.data.count <= DialogueAudioFile.chunkSize && packet.rate == 44_100)
            read.append(packet.data)
        }
        precondition(read == payload)
        precondition(reader.duration == Double(payload.count) / (2 * 44_100))
        let link = directory.appendingPathComponent(String(repeating: "b", count: 64) + ".pcm")
        try files.createSymbolicLink(at: link, withDestinationURL: url)
        precondition((try? DialogueAudioFile.validate(link)) == nil)
        try files.removeItem(at: link)
        try files.copyItem(at: url, to: link)
        precondition((try? DialogueAudioFile.validate(link)) == nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.seek(toOffset: try handle.offset() - 1)
        try handle.write(contentsOf: Data([0]))
        try handle.close()
        precondition((try? DialogueAudioFile.validate(url)) == nil)
    }

    private static func checkAAC(in root: URL) throws {
        let pcm = root.appending(path: String(repeating: "a", count: 64) + ".pcm")
        let samples = (0..<12_000).map { frame in
            Int16(8_000 * sin(Double(frame) * 0.05)).littleEndian
        }
        try samples.withUnsafeBytes { bytes in
            let writer = try DialogueAudioFile.Writer(pcm)
            try writer.append(Data(bytes), rate: 48_000)
            try writer.finish()
        }
        let wav = root.appending(path: "tone.wav")
        try DialogueAudioExport.write(from: pcm, to: wav)
        let m4a = root.appending(path: "tone.m4a")
        let encoder = Process()
        encoder.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        encoder.arguments = ["-f", "m4af", "-d", "aac", "-b", "48000", wav.path, m4a.path]
        try encoder.run()
        encoder.waitUntilExit()
        precondition(encoder.terminationStatus == 0)
        let encoded = try Data(contentsOf: m4a)
        let key = String(repeating: "b", count: 64)
        let compressed = root.appending(path: key + ".pcm")
        var recording = Data("SRAAC001".utf8)
        withUnsafeBytes(of: UInt32(48_000).littleEndian) { recording.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt64(encoded.count).littleEndian) { recording.append(contentsOf: $0) }
        recording.append(contentsOf: key.utf8)
        recording.append(contentsOf: SHA256.hash(data: encoded))
        recording.append(encoded)
        try recording.write(to: compressed)

        let reader = try DialogueAudioFile.Reader(compressed)
        precondition(reader.remaining == 24_000 && reader.rate == 48_000)
        precondition(reader.duration == 0.25)
        var decoded = Data()
        while let packet = try reader.next() {
            precondition(packet.data.count <= DialogueAudioFile.chunkSize && packet.rate == 48_000)
            decoded.append(packet.data)
        }
        precondition(decoded.count == 24_000 && decoded.contains { $0 != 0 })
        let rekeyed = root.appending(path: String(repeating: "c", count: 64) + ".pcm")
        try files.setAttributes([.posixPermissions: 0o400], ofItemAtPath: compressed.path)
        try DialogueAudioFile.copyRekeyed(compressed, to: rekeyed)
        let copied = try Data(contentsOf: rekeyed)
        precondition(copied.prefix(20) == recording.prefix(20) && copied.dropFirst(84) == recording.dropFirst(84))
        let export = root.appending(path: "exported-aac.wav")
        try DialogueAudioExport.write(from: rekeyed, to: export)
        let exported = try Data(contentsOf: export)
        precondition(exported.count == decoded.count + 44)
        // Separate Core Audio conversions to 16-bit PCM can differ by dither at the least significant bit.
        decoded.withUnsafeBytes { expected in
            exported.withUnsafeBytes { actual in
                for offset in stride(from: 0, to: decoded.count, by: 2) {
                    let a = expected.loadUnaligned(fromByteOffset: offset, as: Int16.self)
                    let b = actual.loadUnaligned(fromByteOffset: offset + 44, as: Int16.self)
                    precondition(abs(Int(a) - Int(b)) <= 2, "AAC export changed the decoded sample")
                }
            }
        }
        recording[recording.count - 1] ^= 1
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: compressed.path)
        try recording.write(to: compressed)
        precondition((try? DialogueAudioFile.validate(compressed)) == nil)
    }

    private static func checkKeys(in root: URL) throws {
        let keys = DialogueAudioKeys()
        let script = URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent("Voice/experimental_worker.py")
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        func key(_ speaker: SubtitleSpeaker, _ previous: String? = nil, compact: Bool = false, direction: String? = nil,
                 _ text: String = "Пошли!") throws -> String {
            try keys.key(for: DialogueAudioRequest(text: text, speaker: speaker,
                                                    previousDialogue: previous, compactPauses: compact, voiceDirection: direction),
                         assets: [script], worker: (python, script))
        }
        let speakers: [SubtitleSpeaker] = [.kseniya, .heart, .qwenRussian, .qwenDesignRussian, .voxFemaleRU,
            .fishFemaleRU, SubtitleSpeaker(rawValue: UUID().uuidString, title: "Test", language: .russian, backend: .piper)]
        var identifiers = Set<String>()
        for speaker in speakers {
            let ordinary = try key(speaker)
            let compact = try key(speaker, compact: true)
            let neutral = try key(speaker, "Спасибо.")
            let urgent = try key(speaker, "Беги!")
            precondition(ordinary == neutral)
            precondition((ordinary != urgent) == (speaker.backend == .qwenDesign))
            precondition((ordinary != compact) == [.qwenDesign, .qwen].contains(speaker.backend))
            let styled = try key(speaker, direction: "Warm and quiet")
            let sameStyle = try key(speaker, direction: "  Warm and quiet ")
            precondition((ordinary != styled) == speaker.backend.supportsVoiceDirection && styled == sameStyle)
            identifiers.insert(ordinary)
        }
        precondition(identifiers.count == 7)
        let eng = try key(.qwenDesignEnglish)
        let englishContext = try key(.qwenDesignEnglish, "Беги!")
        let male = try key(.qwenDesignMaleRussian)
        let female = try key(.qwenDesignRussian)
        precondition(eng == englishContext && male != female)
        let model = root.appendingPathComponent("voice.json")
        let request = DialogueAudioRequest(text: "Line", speaker: .heart)
        try Data("old".utf8).write(to: model)
        let before = try keys.key(for: request, assets: [model], worker: nil)
        let catalogue = DialogueAudioRequest(text: "Line", speaker: .heart, catalogueText: "Original\nsubtitle")
        let catalogueKey = try keys.key(for: catalogue, assets: [model], worker: nil)
        precondition(before == catalogueKey && catalogue.catalogueText == "Original\nsubtitle")
        try Data("updated".utf8).write(to: model, options: .atomic)
        let after = try keys.key(for: request, assets: [model], worker: nil)
        precondition(before != after)
    }

    /// Recordings made with builds 125–133 name the installer they were made with. Adding packs to it
    /// must not orphan them. After changing how an existing pack is installed, drop the alias instead.
    private static func checkInstallerIdentity() throws {
        let request = DialogueAudioRequest(text: "Пошли!", speaker: .teraF1)
        let installer = URL(fileURLWithPath: "Voice/install_voice_pack.sh")
        let current = try DialogueAudioKeys().key(for: request, assets: [installer], worker: nil)
        let released = try DialogueAudioKeys.key(for: request, delivery: "", assetFields: [
            "install_voice_pack.sh", "ff6be5d9682e988d0531fb6963f758e08df8b3419291a127604af8d5d3c053a2"])
        precondition(current == released, "The new installer orphaned existing recordings")
    }

    private static func checkLegacyKeys(in root: URL) async throws {
        let directory = root.appendingPathComponent("legacy")
        let script = root.appendingPathComponent("experimental_worker.py")
        try Data("current worker".utf8).write(to: script)
        let process = VoiceProcess(.qwenDesign, installedModels: nil, developmentRuntime: root, script: script)
        let engine = DialogueAudioSynthesis(processes: [.qwenDesign: process])
        let request = DialogueAudioRequest(text: "Пошли!", speaker: .qwenDesignRussian, compactPauses: true)
        let empty = try await engine.existingCachedKeys(for: [request], in: directory)
        precondition(empty.isEmpty)
        let modern = try await engine.naturalCacheKey(for: request)
        let oldAssets = ["config.json", "absent", "model.safetensors", "absent", "model.safetensors", "absent",
                         "experimental_worker.py", "fa02bad2a848fcc435a80ae305cdeb0228fb901e756c3e8f6b242df117ed53bc",
                         "install_voice_pack.sh", "absent"]
        let focused = try DialogueAudioKeys.key(for: request, delivery: "focused", assetFields: oldAssets)
        let corrupt = try DialogueAudioKeys.key(for: request, delivery: "pleading", assetFields: oldAssets)
        for key in [modern, focused] {
            let writer = try DialogueAudioFile.Writer(directory.appendingPathComponent(key + ".pcm"))
            try writer.append(Data(repeating: 1, count: 64), rate: 24_000)
            try writer.finish()
        }
        try Data("bad file".utf8).write(to: directory.appendingPathComponent(corrupt + ".pcm"))
        let matches = try await engine.existingCachedKeys(for: [request], in: directory)
        precondition(matches.allSatisfy { $0.0 == request } && Set(matches.map(\.1)) == [modern, focused])
        let limited = try await engine.existingCachedKeys(for: [request], in: directory, among: [focused])
        precondition(limited.count == 1 && limited[0].1 == focused)
    }

    private static func wait(_ condition: () -> Bool) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        while !condition() {
            if ProcessInfo.processInfo.systemUptime - start > 20 {
                throw BilingualText("Timed out waiting for an audio event.", "Истекло время ожидания звука.")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private static func checkScheduling(in root: URL) async throws {
        let runtime = root.appendingPathComponent("runtime")
        let bin = runtime.appendingPathComponent("venv/bin")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appendingPathComponent("python")
        try "#!/bin/sh\nexec /usr/bin/python3 \"$@\"\n".write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: python.path)
        try Data([1]).write(to: runtime.appendingPathComponent("v5_6_ru.pt"))
        let script = runtime.appendingPathComponent("worker.py")
        try #"""
import base64, json, os, sys, time
from pathlib import Path
root = Path(sys.argv[1])
print('{"ready":true}', flush=True)
for line in sys.stdin:
    r = json.loads(line)
    with (root/"requests").open("a") as log:
        print(r["text"], file=log)
    if r["text"].startswith("burst"):
        for i in range(128):
            data = bytes([i + 1, 0]) * 8192
            print(json.dumps({"id": r["id"], "pcm": base64.b64encode(data).decode(), "finished": False}), flush=True)
        print(json.dumps({"id": r["id"], "finished": True}), flush=True)
        (root/r["text"]).touch()
        continue
    for i in range(3):
        data = bytes([i + 1, 0]) * 12000
        print(json.dumps({"id": r["id"], "pcm": base64.b64encode(data).decode(), "finished": False}), flush=True)
        if r["text"] == "fail":
            break
        time.sleep(0.15)
    print(json.dumps({"id": r["id"], **({"failed": True} if r["text"] == "fail" else {"finished": True})}), flush=True)
"""#.write(to: script, atomically: true, encoding: .utf8)
        let process = VoiceProcess(.silero, installedModels: nil, developmentRuntime: runtime, script: script)
        defer { process.unload() }
        let engine = DialogueAudioSynthesis(processes: [.silero: process])
        var published: [(DialogueAudioRequest, URL)] = []
        engine.onCachedAudio = { published.append(($0, $1)) }
        let cache = root.appendingPathComponent("profile-a/audio")
        func request(_ text: String) -> DialogueAudioRequest { DialogueAudioRequest(text: text, speaker: .kseniya) }
        func calls() -> [String] {
            ((try? String(contentsOf: runtime.appendingPathComponent("requests"), encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
        }
        func contents() -> [URL] { (try? files.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? [] }
        func hasPartialPayload() -> Bool {
            contents().filter { $0.pathExtension == "partial" }.contains {
                ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 1024
            }
        }
        var batchDone = false
        var liveDone = false
        var progress: [Int] = []
        try files.createDirectory(at: cache, withIntermediateDirectories: true)
        let leftover = cache.appendingPathComponent(".\(UUID().uuidString).partial")
        try Data([1]).write(to: leftover)
        engine.prepare([request("same"), request("same")], in: cache) { done, total in
            precondition(total == 2)
            progress.append(done)
        } completion: { err in precondition(err == nil, err?.english ?? ""); batchDone = true }
        try await wait { hasPartialPayload() && !files.fileExists(atPath: leftover.path) }
        var joined = Data()
        let joinedRequest = DialogueAudioRequest(text: "same", speaker: .kseniya, catalogueText: "same\n")
        engine.speak(joinedRequest, in: cache, capacity: { true }) { event in
            switch event {
            case .audio(let data, _): precondition(data.count <= DialogueAudioFile.chunkSize); joined.append(data)
            case .finished: liveDone = true; engine.endLive()
            case .failed: preconditionFailure("Joining an existing worker failed")
            }
        }
        try await wait { liveDone && batchDone }
        let blocks = (1...3).map { Data(Array(repeating: [UInt8($0), 0], count: 12_000).joined()) }
        precondition(joined == blocks.reduce(Data(), +))
        precondition(calls() == ["same"] && progress == [0, 1, 2])
        let completeFile = contents().first!
        try DialogueAudioFile.validate(completeFile)
        precondition(published.map(\.0) == [request("same"), joinedRequest, request("same")])
        let completePath = completeFile.resolvingSymlinksInPath().path
        precondition(published.allSatisfy { $0.1.resolvingSymlinksInPath().path == completePath })

        // A new coordinator reuses the saved file, and reads only while the player has capacity.
        let reopened = DialogueAudioSynthesis(processes: [.silero: process])
        // A large profile can have over 100,000 unrelated entries. Resolve the first hit
        // before sweeping abandoned writes, even when the player cannot take a packet yet.
        try Data([2]).write(to: leftover)
        var hitURL: URL?
        reopened.onCachedAudio = { _, url in
            precondition(files.fileExists(atPath: leftover.path), "Directory sweep blocked the first hit")
            hitURL = url
        }
        var permit = false
        var hit = Data()
        liveDone = false
        reopened.speak(request("same"), in: cache, capacity: { permit }) { event in
            switch event {
            case .audio(let data, _):
                precondition(reopened.playbackSource == .cache)
                hit.append(data)
                permit = false
            case .finished: liveDone = true; reopened.endLive()
            case .failed: preconditionFailure("Cache hit failed")
            }
        }
        try await wait { hitURL != nil && !files.fileExists(atPath: leftover.path) }
        precondition(hit.isEmpty)
        try await wait {
            permit = true
            reopened.pump()
            return liveDone
        }
        precondition(hit == joined && calls() == ["same"] && hitURL?.resolvingSymlinksInPath().path == completePath)

        // Interrupt an unrelated batch line with a live miss, then resume it once live ends.
        batchDone = false
        engine.prepare([request("background")], in: cache, progress: { _, _ in }) {
            precondition($0 == nil); batchDone = true
        }
        try await wait(hasPartialPayload)
        liveDone = false
        var streamedBeforeFinish = false
        engine.speak(request("urgent"), in: cache, capacity: { true }) { event in
            switch event {
            case .audio: streamedBeforeFinish = true
            case .finished: liveDone = true; engine.endLive()
            case .failed: preconditionFailure("Live synthesis failed")
            }
        }
        try await wait { streamedBeforeFinish }
        precondition(!liveDone && !batchDone)
        try await wait { liveDone && batchDone }
        precondition(calls() == ["same", "background", "urgent", "background"])

        var cancelled = false
        let completedBeforeCancellation = contents().filter { $0.pathExtension == "pcm" }.count
        engine.prepare([request("cancel")], in: cache, progress: { _, _ in }) { cancelled = $0 != nil }
        try await wait(hasPartialPayload)
        engine.cancelPreparation()
        try await wait { cancelled && !hasPartialPayload() }
        var failed = false
        engine.prepare([request("fail")], in: cache, progress: { _, _ in }) { failed = $0 != nil }
        try await wait { failed && !hasPartialPayload() }
        precondition(contents().count == completedBeforeCancellation)
        var separateDone = false
        let other = root.appendingPathComponent("profile-b/audio")
        engine.prepare([request("same")], in: other, progress: { _, _ in }) { precondition($0 == nil); separateDone = true }
        try await wait { separateDone }
        precondition(calls().suffix(3) == ["cancel", "fail", "same"])

        // A blocked live consumer never receives a packet. With a writable cache the worker
        // may finish to disk, and with an unusable directory the pipe stops its producer.
        let blocked = root.appendingPathComponent("not-a-directory")
        try Data("keep".utf8).write(to: blocked)
        for (text, directory, spooled) in [("burst-spool", cache, true), ("burst-fallback", blocked, false)] {
            var available = false
            var byteCount = 0
            var done = false
            engine.speak(request(text), in: directory, capacity: { available }) { event in
                switch event {
                case .audio(let data, _):
                    precondition(available && data.count <= DialogueAudioFile.chunkSize)
                    for (index, byte) in data.enumerated() {
                        let position = byteCount + index
                        precondition(byte == (position.isMultiple(of: 2) ? UInt8(position / 16_384 + 1) : 0))
                    }
                    byteCount += data.count
                    available = false
                case .finished: done = true; engine.endLive()
                case .failed: preconditionFailure("Playback should survive an unwritable cache")
                }
            }
            let produced = runtime.appendingPathComponent(text)
            try await wait { calls().last == text }
            if spooled { try await wait { files.fileExists(atPath: produced.path) } }
            else { try await Task.sleep(for: .milliseconds(150)); precondition(!files.fileExists(atPath: produced.path)) }
            precondition(byteCount == 0 && !done)
            try await wait {
                available = true
                engine.pump()
                return done
            }
            precondition(byteCount == 2_097_152)
        }
        var cancelledAudio = 0
        engine.speak(request("burst-interrupt"), in: blocked, capacity: { false }) { _ in cancelledAudio += 1 }
        try await wait { calls().last == "burst-interrupt" }
        engine.endLive()
        engine.prepare([request("after interruption")], in: cache, progress: { _, _ in }) {
            precondition($0 == nil); separateDone = true
        }
        separateDone = false
        try await wait { separateDone }
        precondition(cancelledAudio == 0)

        // Generating a manual track uses the worker even when the natural reading exists.
        let previous = try Data(contentsOf: completeFile)
        let publishedCount = published.count
        let callsBeforeRender = calls().count
        let manual = cache.appendingPathComponent(String(repeating: "d", count: 64) + ".pcm")
        try await engine.renderCachedAudio(request("same"), to: manual)
        try DialogueAudioFile.validate(manual)
        precondition(calls().count == callsBeforeRender + 1 && calls().last == "same")
        precondition(published.count == publishedCount)
        do {
            try await engine.renderCachedAudio(request("would overwrite"), to: completeFile)
            preconditionFailure("A generated track overwrote an existing file")
        } catch is BilingualText { }
        let preserved = try Data(contentsOf: completeFile)
        precondition(preserved == previous && published.count == publishedCount)

        let interrupted = cache.appendingPathComponent(String(repeating: "e", count: 64) + ".pcm")
        for preemptWithLive in [false, true] {
            let render = Task { try await engine.renderCachedAudio(request("interrupt manual"), to: interrupted) }
            try await wait(hasPartialPayload)
            if preemptWithLive {
                liveDone = false
                engine.speak(request("same"), in: cache, capacity: { true }) { event in
                    if case .finished = event { liveDone = true; engine.endLive() }
                    if case .failed = event { preconditionFailure("Preempting a manual render lost live playback") }
                }
                try await wait { liveDone }
            } else { render.cancel() }
            do { try await render.value; preconditionFailure("The manual render should have been interrupted") }
            catch is CancellationError { }
            precondition(!files.fileExists(atPath: interrupted.path) && !hasPartialPayload())
        }
        try DialogueAudioFile.validate(manual)

        let numCalls = calls().count
        let offline = DialogueAudioSynthesis(processes: [:])
        var offlineAudio = Data()
        var allowPacket = false
        var finished = false
        offline.playCachedAudio(at: manual, capacity: { allowPacket }) { event in
            switch event {
            case .audio(let data, _):
                precondition(allowPacket && data.count <= DialogueAudioFile.chunkSize)
                allowPacket = false
                offlineAudio.append(data)
            case .finished: finished = true; offline.endLive()
            case .failed: preconditionFailure("A saved track requires no installed model")
            }
        }
        do {
            try await offline.renderCachedAudio(request("busy"), to: interrupted)
            preconditionFailure("Manual generation competed with current playback")
        } catch is BilingualText { }
        try await Task.sleep(for: .milliseconds(50))
        precondition(offlineAudio.isEmpty && !finished)
        try await wait {
            allowPacket = true
            offline.pump()
            return finished
        }
        precondition(offlineAudio == joined)
        failed = false
        engine.playCachedAudio(at: interrupted, capacity: { true }) { event in
            guard case .failed = event else { preconditionFailure("An absent saved track was played") }
            failed = true
            engine.endLive()
        }
        try await wait { failed }
        precondition(calls().count == numCalls)
    }

    private static func checkRecordedTiming(in root: URL) async throws {
        let url = root.appending(path: String(repeating: "d", count: 64) + ".pcm")
        let writer = try DialogueAudioFile.Writer(url)
        try writer.append(Data(repeating: 0, count: 4 * 48_000 * 2), rate: 48_000)
        try writer.finish()
        let voice = SubtitleVoice(processes: [:])
        defer { voice.stop() }
        var remaining: Double?
        voice.playCachedAudio(at: url, speaker: .kseniya, settings: VoiceSettings(volume: 0),
                              speed: 1, tuning: VoiceTuning(), onFirstBuffer: { _, _ in
            remaining = voice.remainingNormalSeconds(estimate: 0.35)
        }) { error in precondition(error == nil) }
        try await wait { remaining != nil }
        precondition((3.8...4.0).contains(remaining!), "The player counted only buffered packets for a four-second take")
        precondition(voice.remainingNormalSeconds(estimate: 12) <= 4.0, "Text length overrode the recording")
    }

    /// The engine stops itself when the user switches headphones. The line must go on and report its end.
    private static func checkOutputChange(in root: URL) async throws {
        let url = root.appending(path: String(repeating: "e", count: 64) + ".pcm")
        let writer = try DialogueAudioFile.Writer(url)
        try writer.append(Data(repeating: 0, count: 48_000 * 2 * 6 / 5), rate: 48_000)
        try writer.finish()
        let voice = SubtitleVoice(processes: [:])
        defer { voice.stop() }
        let output = Mirror(reflecting: voice).children.first { $0.label == "engine" }?.value as! AVAudioEngine
        var started = false, ended = false
        voice.playCachedAudio(at: url, speaker: .kseniya, settings: VoiceSettings(volume: 0),
                              speed: 1, tuning: VoiceTuning(), onFirstBuffer: { _, _ in started = true }) { error in
            precondition(error == nil)
            ended = true
        }
        try await wait { started }
        try await Task.sleep(for: .milliseconds(300))
        output.stop()
        let remaining = voice.remainingNormalSeconds(estimate: 0)
        try await Task.sleep(for: .milliseconds(200))
        precondition(!ended && voice.remainingNormalSeconds(estimate: 0) == remaining && (0.5...1.1).contains(remaining))
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: output)
        try await wait { ended }
    }

    private static func checkRealVoice(in root: URL) async throws {
        let project = URL(fileURLWithPath: files.currentDirectoryPath)
        let process = VoiceProcess(.silero, installedModels: VoiceProcess.installedModelsDirectory,
                                   developmentRuntime: project.appendingPathComponent(".silero"),
                                   script: project.appendingPathComponent("Voice/silero_worker.py"))
        defer { process.unload() }
        let directory = root.appendingPathComponent("real/audio")
        let voice = SubtitleVoice(processes: [.silero: process])
        let request = "Проверка настоящего голоса."
        for pass in 1...2 {
            let start = ProcessInfo.processInfo.systemUptime
            var first: Double?
            let error: BilingualText? = await withCheckedContinuation { done in
                voice.speak(request, speaker: .kseniya, settings: VoiceSettings(volume: 0), speed: pass == 1 ? 1 : 1.5,
                            background: pass == 2, cacheDirectory: directory, onFirstBuffer: { _, scheduled in
                    precondition(voice.playbackSource == (pass == 1 ? .synthesis : .cache))
                    first = scheduled - start
                }) { done.resume(returning: $0) }
            }
            if let error { throw error }
            let audio = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            precondition(audio.count == 1 && first != nil)
            try DialogueAudioFile.validate(audio[0])
            print("Silero pass \(pass), first scheduled buffer \(Int(first! * 1000)) ms, \(audio[0].lastPathComponent).")
            process.unload()
        }
        voice.stop()
        let edited = directory.appendingPathComponent(String(repeating: "9", count: 64) + ".pcm")
        try await voice.renderCachedAudio(DialogueAudioRequest(text: request, speaker: .kseniya), to: edited)
        try DialogueAudioFile.validate(edited)
        let offline = SubtitleVoice(processes: [:])
        let error: BilingualText? = await withCheckedContinuation { done in
            offline.playCachedAudio(at: edited, speaker: .kseniya, settings: VoiceSettings(volume: 0),
                                    speed: 1.5, tuning: VoiceTuning(), background: true,
                                    onFirstBuffer: { _, _ in precondition(offline.playbackSource == .library) }) {
                done.resume(returning: $0)
            }
        }
        if let error { throw error }
        offline.stop()
        print("A freshly rendered Silero track played with no voice workers configured.")
    }
}
