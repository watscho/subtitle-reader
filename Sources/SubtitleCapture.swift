import CoreMedia
import ScreenCaptureKit
import Vision

final class SubtitleCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "SubtitleReader.recognition", qos: .userInitiated)
    private let request = VNRecognizeTextRequest()
    private let language: AppLanguage
    private var gate = SubtitleGate()
    private var consecutiveErrors = 0
    private var latestImage: CVPixelBuffer?
    private var lastText = ""
    private var lastPreview: String?
    private var timer: DispatchSourceTimer?
    private let onSubtitle: @Sendable (String) -> Void
    private let onFailure: @Sendable (BilingualText) -> Void
    private let onPreview: (@Sendable (String) -> Void)?

    init(language: AppLanguage,
         onSubtitle: @escaping @Sendable (String) -> Void,
         onFailure: @escaping @Sendable (BilingualText) -> Void,
         onPreview: (@Sendable (String) -> Void)? = nil) throws {
        self.onSubtitle = onSubtitle
        self.onFailure = onFailure
        self.onPreview = onPreview
        self.language = language
        super.init()
        request.recognitionLevel = .accurate
        let languages = try request.supportedRecognitionLanguages()
        let code = language.rawValue
        let preferred = language == .english ? "en-US" : "ru-RU"
        guard let recognitionLanguage = languages.first(where: { $0 == preferred })
                ?? languages.first(where: { $0 == code || $0.hasPrefix(code + "-") }) else {
            throw BilingualText("This version of macOS does not support the selected subtitle language.",
                                "Эта версия macOS не поддерживает выбранный язык субтитров.")
        }
        request.recognitionLanguages = [recognitionLanguage]
        request.usesLanguageCorrection = true
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(200), leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in self?.sampleSubtitle() }
        self.timer = timer
        timer.resume()
    }

    deinit {
        timer?.cancel()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, let pixels = sampleBuffer.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus),
              status == .complete else { return }
        latestImage = pixels
    }

    private func sampleSubtitle() {
        guard let pixels = latestImage else {
            if onPreview == nil, let line = gate.accept(lastText) { onSubtitle(line) }
            return
        }
        latestImage = nil
        do {
            try VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
            consecutiveErrors = 0
            lastText = subtitle(from: request.results ?? [], in: pixels)
            if let onPreview {
                if lastPreview != lastText {
                    lastPreview = lastText
                    onPreview(lastText)
                }
            } else if let line = gate.accept(lastText) {
                onSubtitle(line)
            }
        } catch {
            lastText = ""
            consecutiveErrors += 1
            if consecutiveErrors == 3 {
                onFailure(BilingualText("Text recognition stopped. \(error.localizedDescription)",
                                        "Распознавание остановлено. \(error.localizedDescription)"))
            }
        }
    }

    private func subtitle(from results: [VNRecognizedTextObservation], in pixels: CVPixelBuffer) -> String {
        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let hasBGRA = CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA
        let locked = hasBGRA && CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess
        defer { if locked { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) } }

        let base = locked ? CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) : nil
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let lines = results.compactMap { result -> SubtitleTextSelector.Observation? in
            guard let text = result.topCandidates(1).first?.string else { return nil }
            let rect = result.boundingBox
            let fraction = base.map {
                Self.whiteFraction(in: rect, bytes: $0, width: width, height: height, stride: stride)
            }
            return SubtitleTextSelector.Observation(text: text, bounds: rect, whiteFraction: fraction)
        }
        return SubtitleTextSelector.select(from: lines, frameSize: CGSize(width: width, height: height),
                                           language: language,
                                           rowSeparator: onPreview == nil ? " " : "\n")
    }

    private static func whiteFraction(in rect: CGRect, bytes: UnsafePointer<UInt8>, width: Int,
                                      height: Int, stride: Int) -> Double {
        let x0 = max(0, Int((rect.minX * Double(width)).rounded(.down)))
        let x1 = min(width, Int((rect.maxX * Double(width)).rounded(.up)))
        let y0 = max(0, Int(((1 - rect.maxY) * Double(height)).rounded(.down)))
        let y1 = min(height, Int(((1 - rect.minY) * Double(height)).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return 0 }
        let step = (x1 - x0) * (y1 - y0) > 12_000 ? 2 : 1

        var white = 0
        var sampled = 0
        for y in Swift.stride(from: y0, to: y1, by: step) {
            for x in Swift.stride(from: x0, to: x1, by: step) {
                let pixel = bytes.advanced(by: y * stride + x * 4)
                let low = min(Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
                let high = max(Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
                if low >= 190, high - low <= 42 { white += 1 }
                sampled += 1
            }
        }
        return Double(white) / Double(sampled)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onFailure(BilingualText("Screen capture stopped. \(error.localizedDescription)",
                                "Захват остановлен. \(error.localizedDescription)"))
    }
}
