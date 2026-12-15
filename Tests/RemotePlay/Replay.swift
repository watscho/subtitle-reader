import AppKit
import CoreVideo
import ImageIO

/// Replay sequential subtitle crops at their sampling rate (5 Hz by default).
@main
struct RemotePlayReplay {
    private static func images(at path: String) throws -> [URL] {
        let root = URL(fileURLWithPath: path).appendingPathComponent("frames")
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "ppm"].contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path }
    }

    private static func pixels(from url: URL) throws -> CVPixelBuffer {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        var result: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, nil, &result) == kCVReturnSuccess,
              let result else { throw CocoaError(.coderInvalidValue) }
        CVPixelBufferLockBaseAddress(result, [])
        defer { CVPixelBufferUnlockBaseAddress(result, []) }
        let format = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(result), width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(result),
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format) else {
            throw CocoaError(.coderInvalidValue)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return result
    }

    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2 else { throw CocoaError(.fileReadInvalidFileName) }
        let rate = arguments.first { $0.hasPrefix("--fps=") }?.dropFirst("--fps=".count) ?? "5"
        guard let fps = Double(rate), fps.isFinite, fps > 0 else { throw CocoaError(.coderInvalidValue) }
        let frames = try images(at: arguments[1])
        let variant = arguments.dropFirst(3).first { !$0.hasPrefix("--") }
        let compared = try variant.map(images) ?? frames
        let paced = arguments.contains("--paced")
        precondition(compared.count == frames.count)
        #if !RELEASE_BASELINE
        if arguments.contains("--quality") {
            var history = RemotePlayFrames()
            for (index, frame) in frames.enumerated() {
                try autoreleasepool {
                    let original = try pixels(from: frame)
                    guard let sample = RemotePlaySample(pixels: original) else { throw CocoaError(.coderInvalidValue) }
                    let size = CGSize(width: CVPixelBufferGetWidth(original), height: CVPixelBufferGetHeight(original))
                    _ = history.begin(sample: sample, at: Double(index) / fps, size: size)
                    let row: [String: Any] = ["index": index, "degraded": history.degraded, "ink": sample.hasTextEdges,
                                              "edgeStrength": sample.edgeStrength, "blocking": sample.blocking]
                    print(String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self))
                }
            }
            return
        }
        #endif
        let remote = arguments.count > 2 && arguments[2] == "remote"
        #if RELEASE_BASELINE
        let capture = try SubtitleCapture(detectSpeakers: true, onFrame: { _, _ in }, onFailure: { _ in })
        #else
        let capture = try SubtitleCapture(detectSpeakers: true, remotePlay: remote, onFrame: { _, _ in }, onFailure: { _ in })
        #endif
        var gate = SubtitleGate()
        let clock = ProcessInfo.processInfo
        // A single repeated picture misses the shape-dependent ANE compilation on changing captions.
        // Preflight each real crop through the same request, then clear the direction and frame history.
        for (i, url) in frames.enumerated() {
            try autoreleasepool {
                let buffer = try pixels(from: url)
                #if RELEASE_BASELINE
                _ = try capture.recognize(in: buffer)
                #else
                _ = try capture.recognize(in: buffer, observedAt: Double(i - frames.count) / fps)
                #endif
            }
        }
        capture.resetHistory()
        func cpuSeconds() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let sec = usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
            let micro = usage.ru_utime.tv_usec + usage.ru_stime.tv_usec
            return Double(sec) + Double(micro) / 1_000_000
        }
        let cpuStart = cpuSeconds()
        let epoch = clock.systemUptime
        for index in frames.indices {
            let t = Double(index) / fps
            let due = epoch + t
            if paced {
                let remaining = due - clock.systemUptime
                if remaining <= -1 / fps { continue }
                if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
            }
            try autoreleasepool {
                let original = try pixels(from: frames[index])
                let input = try compared[index] == frames[index] ? original : pixels(from: compared[index])
                let start = clock.systemUptime
                #if RELEASE_BASELINE
                capture.appearancePixels = original
                let result = try capture.recognize(in: input)
                let frame = gate.readFrame(result?.line.text ?? "", confidence: result?.confidence ?? 0,
                                           highlightedObjective: result?.highlightedObjective, detectSpeakers: true)
                #else
                let result = try capture.recognize(in: input, appearancePixels: original, observedAt: t)
                #if RELEASE_140
                let frame = gate.readFrame(result?.line.text ?? "", confidence: result?.confidence ?? 0,
                                           highlightedObjective: result?.highlightedObjective, detectSpeakers: true,
                                           remotePlay: remote)
                #else
                let frame = gate.readFrame(result?.line.text ?? "", confidence: result?.confidence ?? 0,
                                           highlightedObjective: result?.highlightedObjective, detectSpeakers: true,
                                           remotePlay: remote, corroborated: result?.corroborated == true)
                #endif
                #endif
                let elapsed = (clock.systemUptime - start) * 1000
                let events = frame.subtitles.map { ["text": $0.text, "name": $0.speakerLabel ?? ""] }
                var entry: [String: Any] = ["t": t, "fps": fps, "ms": elapsed, "match": result?.line.text ?? "",
                                            "objective": result?.highlightedObjective ?? "", "events": events,
                                            "confidence": result?.confidence ?? 0]
                entry["cpuSeconds"] = cpuSeconds() - cpuStart
                entry["wallSeconds"] = clock.systemUptime - epoch
                entry["ready"] = paced ? clock.systemUptime - epoch : t + elapsed / 1000
                entry["visionMS"] = capture.visionMS
                entry["passes"] = capture.visionPasses
                #if !RELEASE_BASELINE
                entry["retry"] = capture.usedRemoteRetry
                #endif
                let data = try JSONSerialization.data(withJSONObject: entry)
                print(String(decoding: data, as: UTF8.self))
                fflush(stdout)
            }
        }
    }
}
