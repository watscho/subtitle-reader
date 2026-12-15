import CoreVideo
import Foundation
import OSLog
import Vision

@main
enum ReaderOCR {
    static func main() {
        let startup = Logger(subsystem: "local.subtitlesreader.reader", category: "OCRTiming")
        let launched = ProcessInfo.processInfo.systemUptime
        var firstFrame = true
        // EOF handles clean parent exit. Also exit if Vision is stuck when Reader quits.
        let parent = getppid()
        guard parent != 1 else { return }
        let monitor = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
        monitor.setEventHandler { _exit(0) }
        monitor.resume()
        defer { monitor.cancel() }
        let input = FileHandle.standardInput, output = FileHandle.standardOutput
        var requests = [UInt32: VNRecognizeTextRequest]()
        var pixels = Data()
        do {
            while true {
                try autoreleasepool {
                    let h = try OCRWire.read(input, count: 16)
                    let w = Int(OCRWire.word(h, 0)), height = Int(OCRWire.word(h, 1))
                    let stride = Int(OCRWire.word(h, 2)), flags = OCRWire.word(h, 3)
                    guard w > 0, height > 0, stride >= w * 4, stride <= OCRWire.maxBytes / height else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try OCRWire.read(input, count: height * stride, into: &pixels)
                    if firstFrame {
                        let ms = Int((ProcessInfo.processInfo.systemUptime - launched) * 1000)
                        startup.info("OCR helper received first crop after \(ms, privacy: .public) ms")
                    }
                    let language = flags >> 1
                    var reply = OCRReply()
                    do {
                        let request: VNRecognizeTextRequest
                        if let existing = requests[language] { request = existing }
                        else {
                            request = VNRecognizeTextRequest()
                            request.recognitionLevel = .accurate
                            request.usesLanguageCorrection = true
                            let supported = try request.supportedRecognitionLanguages()
                            let wanted = language == 0 ? ["en-US", "ru-RU"] : [language == 1 ? "en-US" : "ru-RU"]
                            request.recognitionLanguages = wanted.compactMap { tag in
                                supported.first(where: { $0 == tag }) ?? supported.first(where: { $0.prefix(2) == tag.prefix(2) })
                            }
                            guard request.recognitionLanguages.count == wanted.count else {
                                reply.unsupportedLanguages = true
                                throw CocoaError(.featureUnsupported)
                            }
                            // Use Vision’s explicit language list. Automatic detection can stall on
                            // stacked bilingual captions even when both languages are supported.
                            request.automaticallyDetectsLanguage = false
                            requests[language] = request
                        }
                        try pixels.withUnsafeBytes { raw in
                            var image: CVPixelBuffer?
                            guard CVPixelBufferCreateWithBytes(nil, w, height, kCVPixelFormatType_32BGRA,
                                UnsafeMutableRawPointer(mutating: raw.baseAddress!), stride, nil, nil, nil, &image) == kCVReturnSuccess,
                                let image else { throw CocoaError(.fileReadCorruptFile) }
                            let start = ProcessInfo.processInfo.systemUptime
                            if firstFrame {
                                let ms = Int((start - launched) * 1000)
                                startup.info("First Vision request started after \(ms, privacy: .public) ms")
                                firstFrame = false
                            }
                            try VNImageRequestHandler(cvPixelBuffer: image,
                                orientation: flags & 1 == 1 ? .upMirrored : .up).perform([request])
                            reply.visionMS = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                        }
                        reply.rows = (request.results ?? []).compactMap { row in
                            row.topCandidates(1).first.map { OCRRow(text: $0.string, bounds: row.boundingBox,
                                confidence: row.confidence, candidateConfidence: $0.confidence) }
                        }
                    } catch {
                        requests[language] = nil
                        reply.error = error.localizedDescription
                    }
                    let data = try JSONEncoder().encode(reply)
                    guard data.count <= OCRWire.maxReply else { throw CocoaError(.fileReadCorruptFile) }
                    try output.write(contentsOf: OCRWire.header([UInt32(data.count)]))
                    try output.write(contentsOf: data)
                }
            }
        } catch { return }
    }
}
