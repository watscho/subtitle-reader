import Foundation
import CoreVideo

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
        if CommandLine.arguments.contains("--vision-error-worker") {
            try serveVisionErrors()
            return
        }
        try checkWireBufferReuse()
        let size = CGSize(width: 640, height: 100)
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
            // The sibling fixture stops before reading stdin, so this covers
            // a full pipe as well as waiting indefinitely for a Vision reply.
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
            precondition(result == nil && elapsed < .seconds(CommandLine.arguments.contains("--cancel") ? 8 : 12))
            let replacement = await SubtitleCapture.prepareRecognition(size: size)
            precondition(replacement != nil, "Preparation queue did not recover")
            print("PASS blocked preparation released and next preparation succeeded in", elapsed)
            return
        }
        guard let warm = await SubtitleCapture.prepareRecognition(size: size), let old = workerPID() else {
            throw NSError(domain: "OCR has no independently restartable worker after preparation", code: 1)
        }
        let capture = try SubtitleCapture(preparedRecognition: warm, onFrame: { _, _ in }, onFailure: { _ in })
        var buffer: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 640, 100, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        guard let buffer else { fatalError("missing fixture") }
        precondition(kill(old, SIGSTOP) == 0)
        defer { if workerPID() == old { _ = kill(old, SIGCONT) } }
        let start = ContinuousClock.now
        do {
            _ = try capture.recognize(in: buffer, observedAt: 0)
            fatalError("A stopped worker returned a recognition result")
        } catch {}
        precondition(start.duration(to: .now) < .seconds(15), "Unbounded Vision call")
        _ = try capture.recognize(in: buffer, observedAt: 1)
        guard let new = workerPID(), old != new else { fatalError("OCR did not replace the stalled worker") }
        print("PASS warmed capture replaces unresponsive Vision worker")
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
