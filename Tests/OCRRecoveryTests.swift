import Foundation
import CoreVideo
import CoreMedia

@main
struct OCRRecoveryTests {
    static func workerPID() -> Int32? {
        let p = Process(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-x", "-P", String(getpid()), "ReaderOCR"]
        p.standardOutput = output
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        return Int32(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func main() async throws {
        if CommandLine.arguments.contains("--burst-worker") {
            try serveBurst()
            return
        }
        if CommandLine.arguments.contains("--burst") {
            try await checkBurst()
            return
        }
        if CommandLine.arguments.contains("--slow-start-worker") || CommandLine.arguments.contains("--stall-after-read") {
            let input = FileHandle.standardInput
            let header = try OCRWire.read(input, count: 16)
            let bytes = Int(OCRWire.word(header, 1)) * Int(OCRWire.word(header, 2))
            _ = try OCRWire.read(input, count: bytes)
            if CommandLine.arguments.contains("--stall-after-read") {
                try await Task.sleep(for: .seconds(60))
                return
            }
            // Model compilation burns CPU locally before waiting on the
            // system service. Return a valid reply after the idle check.
            let until = clock() + clock_t(CLOCKS_PER_SEC) / 4
            while clock() < until {}
            if CommandLine.arguments.contains("--suspend") { raise(SIGSTOP) }
            try await Task.sleep(for: .seconds(5))
            let data = try JSONEncoder().encode(OCRReply())
            try FileHandle.standardOutput.write(contentsOf: OCRWire.header([UInt32(data.count)]) + data)
            return
        }
        if CommandLine.arguments.contains("--vision-error-worker") {
            try serveVisionErrors()
            return
        }
        try checkWireBufferReuse()
        let size = CGSize(width: 640, height: 100)
        if CommandLine.arguments.contains("--slow-start") {
            let prepared = await SubtitleCapture.prepareRecognition(size: size)
            precondition(prepared != nil, "The startup watchdog interrupted active model preparation")
            print("PASS slow but active Vision startup survives idle check")
            return
        }
        if CommandLine.arguments.contains("--vision-errors") {
            guard let prepared = await SubtitleCapture.prepareRecognition(size: size) else {
                fatalError("A single Vision error prevented preparation")
            }
            let capture = try SubtitleCapture(remotePlay: true, preparedRecognition: prepared,
                                              onFrame: { _, _ in }, onFailure: { _ in })
            var pixels: CVPixelBuffer?
            precondition(CVPixelBufferCreate(nil, 640, 100, kCVPixelFormatType_32BGRA, nil, &pixels) == kCVReturnSuccess)
            guard let pixels else { fatalError("missing fixture") }
            _ = try capture.recognize(in: pixels, observedAt: 0)
            precondition(capture.visionPasses == 2)
            do {
                _ = try capture.recognize(in: pixels, observedAt: 0.125)
                fatalError("Repeated Vision errors must reach capture recovery")
            } catch let error as NSError {
                precondition(error.domain == "Vision" && error.localizedDescription == "failure 6")
                precondition(capture.visionPasses == 2)
            }
            print("PASS one Vision retry for preparation and live capture, bounded on persistent failure")
            return
        }
        if CommandLine.arguments.contains("--blocked-preparation") {
            // Fixtures stall before reading, after draining the crop or
            // after doing enough CPU work to pass the progress check.
            let start = ContinuousClock.now
            let preparation = Task { await SubtitleCapture.prepareRecognition(size: size) }
            if CommandLine.arguments.contains("--cancel") {
                let limit = ContinuousClock.now + .seconds(5)
                let marker = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "first-call").path
                while !FileManager.default.fileExists(atPath: marker) && ContinuousClock.now < limit {
                    try await Task.sleep(for: .milliseconds(50))
                }
                precondition(FileManager.default.fileExists(atPath: marker))
                preparation.cancel()
            }
            let result = await preparation.value
            let elapsed = start.duration(to: .now)
            precondition(result == nil && elapsed < .seconds(7))
            let replacement = await SubtitleCapture.prepareRecognition(size: size)
            precondition(replacement != nil, "Preparation queue did not recover")
            print("PASS blocked preparation released and next preparation succeeded in", elapsed)
            return
        }
        guard let warm = await SubtitleCapture.prepareRecognition(size: size), let old = workerPID() else {
            throw NSError(domain: "OCR has no independently restartable worker after preparation", code: 1)
        }
        let preview = try SubtitleCapture(preparedRecognition: warm, onFrame: { _, _ in }, onFailure: { _ in },
                                          onPreview: { _ in })
        guard let transferred = preview.finishPreview() else { fatalError("Lost idle OCR worker") }
        precondition(preview.finishPreview() == nil, "A worker cannot be transferred twice")
        preview.stopRecognition()
        let capture = try SubtitleCapture(preparedRecognition: transferred, onFrame: { _, _ in }, onFailure: { _ in })
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 640, 100, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        guard let buffer else { fatalError("missing fixture") }
        do {
            _ = try preview.recognize(in: buffer, observedAt: 0)
            fatalError("A late preview frame reached the transferred process")
        } catch is CancellationError {}
        _ = try capture.recognize(in: buffer, observedAt: 0)
        precondition(workerPID() == old, "Live capture restarted a prepared preview worker")
        print("PASS isolated OCR handoff from preview to live capture")
        precondition(kill(old, SIGSTOP) == 0)
        defer { if workerPID() == old { _ = kill(old, SIGCONT) } }
        let start = ContinuousClock.now
        do {
            _ = try capture.recognize(in: buffer, observedAt: 0)
            fatalError("A stopped worker returned a recognition result")
        } catch {}
        precondition(start.duration(to: .now) < .seconds(3), "Unbounded Vision call")
        _ = try capture.recognize(in: buffer, observedAt: 1)
        guard let new = workerPID(), old != new else { fatalError("OCR did not replace the stalled worker") }
        print("PASS warmed capture replaces unresponsive Vision worker")
    }

    // Hold a read while two single-frame replies arrive. The first two
    // pixels identify the fixture in both the subtitle and the name crop.
    private static let replies = ["Мэнди: Ой! Забыла про него.", "Джейсон: Скажи мне правду."]
    private static func serveBurst() throws {
        let input = FileHandle.standardInput, output = FileHandle.standardOutput
        var first = true
        while let header = try? OCRWire.read(input, count: 16) {
            let bytes = Int(OCRWire.word(header, 1)) * Int(OCRWire.word(header, 2))
            let data = try OCRWire.read(input, count: bytes)
            if first {
                first = false
                try Data().write(to: URL(fileURLWithPath: "reading"))
                Thread.sleep(forTimeInterval: 0.42)
            }
            var reply = OCRReply()
            if let index = (0..<2).first(where: { data[$0 * 4] > 128 }) {
                let text = OCRWire.word(header, 0) == 160 ? String(replies[index].prefix { $0 != ":" }) : replies[index]
                reply.rows = [OCRRow(text: text, bounds: CGRect(x: 0.2, y: 0.3, width: 0.6, height: 0.4),
                                     confidence: 1, candidateConfidence: 1)]
            }
            let payload = try JSONEncoder().encode(reply)
            try output.write(contentsOf: OCRWire.header([UInt32(payload.count)]) + payload)
        }
    }

    private final class Received: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String] = []
        private var changes: [Bool] = []
        func append(_ frame: SubtitleFrame) {
            precondition(frame.subtitles.allSatisfy { $0.isNPCInteraction == true }, "Mismatched or missing name crop")
            lock.withLock { values += frame.subtitles.map(\.text) }
        }
        func recover(_ value: Bool) { lock.withLock { changes.append(value) } }
        var lines: [String] { lock.withLock { values } }
        var recovery: [Bool] { lock.withLock { changes } }
    }

    private static func checkBurst() async throws {
        let received = Received()
        let content = CGRect(x: 0, y: 0, width: 800, height: 100)
        let name = WindowRegion(selection: CGRect(x: 0, y: 0, width: 160, height: 100), in: content)!
        let dialogue = WindowRegion(selection: CGRect(x: 160, y: 0, width: 640, height: 100), in: content)!
        let capture = try SubtitleCapture(windowRegion: dialogue, npcRegion: name, detectSpeakers: true, remotePlay: true,
            onRecovery: { received.recover($0) },
            onFrame: { frame, _ in received.append(frame) }, onFailure: { _ in fatalError("Burst capture failed") })
        defer { capture.stopRecognition() }
        func send(_ index: Int?) {
            var buffer: CVPixelBuffer?
            precondition(CVPixelBufferCreate(nil, 800, 100, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
            let pixels = buffer!
            CVPixelBufferLockBaseAddress(pixels, [])
            let base = CVPixelBufferGetBaseAddress(pixels)!
            let stride = CVPixelBufferGetBytesPerRow(pixels)
            memset(base, 0, stride * 100)
            if let index {
                memset(base.advanced(by: index * 4), 255, 4)
                memset(base.advanced(by: (160 + index) * 4), 255, 4)
                for y in 30..<70 {
                    for x in Swift.stride(from: 128, to: 512, by: 8) {
                        memset(base.advanced(by: y * stride + 4 * (160 + x)), 255, 12)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            let now = ProcessInfo.processInfo.systemUptime
            capture.submit(pixels, content: content, timestamp: CMTime(seconds: now, preferredTimescale: 1_000_000), at: now)
        }
        if CommandLine.arguments.contains("--interrupt") {
            // Two successive workers suspend after consuming the same crop.
            // An idle screen will never send another complete frame.
            let start = ContinuousClock.now
            send(0)
            while received.recovery.last != false, ContinuousClock.now < start + .seconds(8) {
                try await Task.sleep(for: .milliseconds(20))
            }
            precondition(received.recovery == [true, false] && received.lines == ["Ой! Забыла про него."])
            print("PASS static image recovered once after two suspensions in", start.duration(to: .now))
            return
        }
        send(nil)
        let marker = Bundle.main.executableURL!.deletingLastPathComponent().appending(path: "reading").path
        let limit = ContinuousClock.now + .seconds(4)
        while !FileManager.default.fileExists(atPath: marker), ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(5))
        }
        precondition(FileManager.default.fileExists(atPath: marker))
        send(0)
        try await Task.sleep(for: .milliseconds(125))
        send(1)
        try await Task.sleep(for: .milliseconds(125))
        send(nil)
        while received.lines.count < 2, ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(received.recovery.isEmpty)
        precondition(received.lines == ["Ой! Забыла про него.", "Скажи мне правду."], "Lost or repeated replies: \(received.lines)")
        print("PASS two displaced one-frame replies delivered once in order")
    }

    // Preparation and the first live frame each fail once. The next frame fails twice.
    private static func serveVisionErrors() throws {
        let input = FileHandle.standardInput, output = FileHandle.standardOutput
        for index in 1...7 {
            let header = try OCRWire.read(input, count: 16)
            let bytes = Int(OCRWire.word(header, 1)) * Int(OCRWire.word(header, 2))
            _ = try OCRWire.read(input, count: bytes)
            var reply = OCRReply()
            if ![2, 4, 7].contains(index) { reply.error = "failure \(index)" }
            let data = try JSONEncoder().encode(reply)
            try output.write(contentsOf: OCRWire.header([UInt32(data.count)]))
            try output.write(contentsOf: data)
        }
    }

    private static func checkWireBufferReuse() throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        var pixels = Data()
        let first = Data((0..<128).map(UInt8.init))
        let second = Data(first.reversed())
        try writer.write(contentsOf: first + second + Data([9, 8, 7]))
        try writer.close()
        try OCRWire.read(pipe.fileHandleForReading, count: first.count, into: &pixels)
        precondition(pixels == first)
        let base = pixels.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) }
        try OCRWire.read(pipe.fileHandleForReading, count: second.count, into: &pixels)
        precondition(pixels == second && pixels.withUnsafeBytes { UInt(bitPattern: $0.baseAddress) } == base)
        try OCRWire.read(pipe.fileHandleForReading, count: 2, into: &pixels)
        precondition(pixels == Data([9, 8]), "A resized frame must not retain the previous payload")
        do {
            try OCRWire.read(pipe.fileHandleForReading, count: 2, into: &pixels)
            fatalError("An incomplete frame must not be passed to Vision")
        } catch let error as CocoaError {
            precondition(error.code == .fileReadUnknown)
        }
    }
}
