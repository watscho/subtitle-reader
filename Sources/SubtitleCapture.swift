import Accelerate
import CoreMedia
import CoreText
import OSLog
import ScreenCaptureKit
import Vision

// Stream image state is protected by imageLock. The live OCR request, history, and gate
// are confined to recognitionQueue.
final class SubtitleCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    // The prepared request is handed off once to the live capture's serial queue.
    struct PreparedRecognition: @unchecked Sendable {
        fileprivate let request: VNRecognizeTextRequest
        let size: CGSize
    }

    private static let timing = Logger(subsystem: "local.subtitlesreader.reader", category: "OCRTiming")
    private static let preparationQueue = DispatchQueue(label: "SubtitleReader.visionPreparation", qos: .userInitiated)
    let queue = DispatchQueue(label: "SubtitleReader.recognition", qos: .userInitiated)
    private let recognitionQueue = DispatchQueue(label: "SubtitleReader.vision", qos: .userInitiated)
    private let imageLock = NSLock()
    private let remotePlay: Bool
    private let speakerRule: SpeakerRule
    private var history = RemotePlayFrames()
    private var lastGeometry: CGRect?
    private var incomingGeometry: CGRect?
    private var lastTimestamp: CMTime?
    private var generation: UInt64 = 0
    private var lastSuspended = false
    private var retryDeadline = Double.infinity
    private(set) var visionMS = 0.0
    private(set) var visionPasses = 0
    private(set) var usedRemoteRetry = false
    private let request: VNRecognizeTextRequest
    private let retryRequest = VNRecognizeTextRequest()
    private var orientation = SubtitleOrientation()
    private var detectSpeakers: Bool
    private let characterProfile: String
    private var gate: SubtitleGate
    private var consecutiveErrors = 0
    private var latestImage: (pixels: CVPixelBuffer, content: CGRect?, at: TimeInterval, generation: UInt64)?
    private var lastPreview: String?
    private var timer: DispatchSourceTimer?
    private var lastDialogueVisibility: Bool?
    private let onFrame: @Sendable (SubtitleFrame, TimeInterval) -> Void
    private let onFailure: @Sendable (BilingualText) -> Void
    private let onPreview: (@Sendable (String) -> Void)?
    private let windowRegion: WindowRegion?
    private let npcRegion: WindowRegion?

    init(windowRegion: WindowRegion? = nil, npcRegion: WindowRegion? = nil,
         detectSpeakers: Bool = false, characterProfile: String = "GTA VI",
         characterAliases: CharacterAliases = [:], remotePlay: Bool = false, speakerRule: SpeakerRule = .init(),
         recognitionPreset: String? = nil, preparedRecognition: PreparedRecognition? = nil,
         onFrame: @escaping @Sendable (SubtitleFrame, TimeInterval) -> Void,
         onFailure: @escaping @Sendable (BilingualText) -> Void,
         onPreview: (@Sendable (String) -> Void)? = nil) throws {
        self.characterProfile = recognitionPreset ?? characterProfile
        self.remotePlay = remotePlay
        self.speakerRule = speakerRule
        self.gate = SubtitleGate(characterProfile: recognitionPreset ?? characterProfile, characterAliases: characterAliases)
        self.detectSpeakers = detectSpeakers
        self.onFrame = onFrame
        self.onFailure = onFailure
        self.onPreview = onPreview
        self.windowRegion = windowRegion
        self.npcRegion = npcRegion
        self.request = try preparedRecognition?.request ?? Self.makeRecognitionRequest()
        super.init()
        retryRequest.recognitionLevel = .accurate
        retryRequest.usesLanguageCorrection = true
        let timer = DispatchSource.makeTimerSource(queue: recognitionQueue)
        let interval = remotePlay && onPreview == nil ? 125 : 200
        timer.schedule(deadline: .now(), repeating: .milliseconds(interval), leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in self?.sampleSubtitle() }
        self.timer = timer
        timer.resume()
    }

    private static func makeRecognitionRequest() throws -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let languages = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["en-US", "ru-RU"].compactMap { preferred in
            let code = preferred.prefix(2)
            return languages.first(where: { $0 == preferred })
                ?? languages.first(where: { $0 == code || $0.hasPrefix(code + "-") })
        }
        guard request.recognitionLanguages.count == 2 else {
            throw BilingualText("This version of macOS cannot recognize both subtitle languages.",
                                "Эта версия macOS не распознаёт оба языка субтитров.")
        }
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        return request
    }

    func setSpeakerDetection(_ enabled: Bool) {
        recognitionQueue.async {
            guard self.detectSpeakers != enabled else { return }
            self.detectSpeakers = enabled
            self.resetHistory()
            self.gate = SubtitleGate(characterProfile: self.characterProfile, characterAliases: self.gate.characterAliases)
        }
    }

    func updateCharacterAliases(_ aliases: CharacterAliases) {
        recognitionQueue.async { self.gate.updateCharacterAliases(aliases) }
    }

    deinit {
        timer?.cancel()
    }

    /// Exercise Vision with both subtitle alphabets before releasing the live stream.
    /// The sample never enters the subtitle gate or preview.
    static func prepareRecognition(size: CGSize) async -> PreparedRecognition? {
        await withCheckedContinuation { (done: CheckedContinuation<PreparedRecognition?, Never>) in
            preparationQueue.async {
                guard let image = preparationImage(size: size) else {
                    done.resume(returning: nil)
                    return
                }
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    let request = try makeRecognitionRequest()
                    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                    let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                    timing.info("Vision prepared in \(ms, privacy: .public) ms")
                    done.resume(returning: PreparedRecognition(request: request, size: size))
                } catch {
                    timing.warning("Vision preparation failed: \(error.localizedDescription, privacy: .public)")
                    done.resume(returning: nil)
                }
            }
        }
    }

    private static func preparationImage(size: CGSize) -> CGImage? {
        guard size.width.isFinite, size.height.isFinite,
              size.width >= 32, size.height >= 12, size.width * size.height <= 6_000_000 else { return nil }
        let width = Int(size.width), height = Int(size.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let caption = "Готово. Всё хорошо? Ready to play."
        let font = CTFontCreateWithName("Helvetica" as CFString, min(48, size.height * 0.65, size.width / 19), nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: caption, attributes: attributes))
        let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textPosition = CGPoint(x: max(0, (size.width - textWidth) / 2), y: (size.height - CTFontGetSize(font)) / 2)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let frame = attachments.first,
              let rawStatus = frame[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus) else { return }
        switch status {
        case .complete:
            guard let pixels = sampleBuffer.imageBuffer else { return }
            let content = windowRegion != nil || npcRegion != nil ? WindowRegion.contentPixels(in: pixels, metadata: frame) : nil
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let geometry = content ?? CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels),
                                             height: CVPixelBufferGetHeight(pixels))
            imageLock.withLock {
                if timestamp.isNumeric, let lastTimestamp, lastTimestamp.isNumeric, timestamp <= lastTimestamp { return }
                if let incomingGeometry, incomingGeometry != geometry { generation &+= 1 }
                incomingGeometry = geometry
                lastTimestamp = timestamp
                lastSuspended = false
                latestImage = (pixels, content, ProcessInfo.processInfo.systemUptime, generation)
            }
        case .idle:
            break // The previously observed screen is still visible.
        default:
            let changed = imageLock.withLock {
                guard !lastSuspended else { return false }
                lastSuspended = true
                incomingGeometry = nil
                generation &+= 1
                lastTimestamp = nil
                latestImage = nil
                return true
            }
            if changed {
                recognitionQueue.async {
                    self.resetHistory()
                    self.publish(SubtitleFrame(hasDialogue: nil), at: ProcessInfo.processInfo.systemUptime)
                }
            }
        }
    }

    private func sampleSubtitle() {
        let pending = imageLock.withLock {
            defer { latestImage = nil }
            return latestImage
        }
        guard let image = pending else { return }
        let observedAt = image.at
        let pixels: CVPixelBuffer
        if let windowRegion {
            // The stream keeps a fixed output size even when the window is resized.
            guard let content = image.content, !content.isEmpty,
                  let cropped = windowRegion.crop(image.pixels, content: content) else {
                resetHistory()
                publish(SubtitleFrame(hasDialogue: nil), at: observedAt)
                return
            }
            pixels = cropped
        } else {
            pixels = image.pixels
        }
        do {
            let geometry = image.content ?? CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels),
                                                    height: CVPixelBufferGetHeight(pixels))
            if lastGeometry != geometry { resetHistory(); lastGeometry = geometry }
            let recognized = try recognize(in: pixels, observedAt: observedAt)
            func isCurrent() -> Bool {
                imageLock.withLock {
                    generation == image.generation
                        && (!remotePlay || latestImage.map { $0.at - image.at <= RemotePlayFrames.historyWindow } ?? true)
                }
            }
            guard isCurrent() else {
                resetHistory()
                return
            }
            consecutiveErrors = 0
            if let onPreview {
                let text = recognized?.line.text ?? ""
                if lastPreview != text {
                    lastPreview = text
                    onPreview(text)
                }
            } else {
                let readNPCName: (() -> String?)? = detectSpeakers ? npcRegion.map { region in
                    { [self] in
                        guard let content = image.content, let crop = region.crop(image.pixels, content: content) else { return nil }
                        return recognizeNPCName(in: crop)
                    }
                } : nil
                var nextGate = gate
                let frame = nextGate.readFrame(recognized?.line.text ?? "", confidence: recognized?.confidence ?? 0,
                                               highlightedObjective: recognized?.highlightedObjective, detectSpeakers: detectSpeakers,
                                               speakerRule: speakerRule, remotePlay: remotePlay, readNPCName: readNPCName)
                // A resize or suspension can invalidate both crops while the second Vision request runs.
                guard isCurrent() else { resetHistory(); return }
                gate = nextGate
                publish(frame, at: observedAt)
            }
        } catch {
            publish(SubtitleFrame(hasDialogue: nil), at: observedAt)
            consecutiveErrors += 1
            if consecutiveErrors == 3 {
                onFailure(BilingualText("Text recognition stopped. \(error.localizedDescription)",
                                        "Распознавание остановлено. \(error.localizedDescription)"))
            }
        }
    }

    func recognizeNPCName(in crop: CVPixelBuffer) -> String? {
        let handler = VNImageRequestHandler(cvPixelBuffer: crop, orientation: orientation.mirrored ? .upMirrored : .up)
        guard (try? perform(request, with: handler)) != nil else { return nil }
        // The target name is on the bottom row under any action prompts included in the selection.
        // Ignore the button if Vision returns it as a separate observation.
        let names = (request.results ?? []).compactMap { observation -> (name: String, bounds: CGRect)? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let name = SubtitleGate.npcLabel(text)
            return name.contains(where: \.isLetter) ? (name, observation.boundingBox) : nil
        }
        guard let bottom = names.min(by: { $0.bounds.midY < $1.bounds.midY }) else { return nil }
        return names.filter { $0.bounds.minY <= bottom.bounds.midY && $0.bounds.maxY >= bottom.bounds.midY }
            .sorted { $0.bounds.minX < $1.bounds.minX }.map(\.name).joined(separator: " ")
    }

    private func publish(_ frame: SubtitleFrame, at time: TimeInterval) {
        guard onPreview == nil, lastDialogueVisibility != frame.hasDialogue || !frame.subtitles.isEmpty else { return }
        lastDialogueVisibility = frame.hasDialogue
        onFrame(frame, time)
    }

    func resetHistory() {
        history = RemotePlayFrames()
        orientation = SubtitleOrientation()
        gate.discardPendingObservations()
    }

    private var timeForRetry: Bool {
        guard remotePlay else { return true }
        return visionPasses < 2 && ProcessInfo.processInfo.systemUptime < retryDeadline
            && imageLock.withLock { latestImage == nil && !lastSuspended }
    }

    func recognize(in pixels: CVPixelBuffer, appearancePixels: CVPixelBuffer? = nil,
                   observedAt: TimeInterval) throws -> SubtitleRecognition? {
        let original = appearancePixels ?? pixels
        let mirrored = orientation.mirrored
        let start = ProcessInfo.processInfo.systemUptime
        visionPasses = 0
        visionMS = 0
        usedRemoteRetry = false
        // Reserve time for a second request within the 200 ms capture period.
        retryDeadline = start + 0.115
        let sample = remotePlay ? RemotePlaySample(pixels: original) : nil
        if let sample {
            let size = CGSize(width: CVPixelBufferGetWidth(original), height: CVPixelBufferGetHeight(original))
            guard history.begin(sample: sample, at: observedAt, size: size) else { return nil }
        }
        let primary = try recognition(in: pixels, original: original, mirrored: mirrored)
        let checkMirror = orientation.shouldCheckOpposite(primary: primary)
        guard remotePlay else {
            let opposite = checkMirror ? try? recognition(in: pixels, original: original, mirrored: !mirrored) : nil
            return orientation.select(primary: primary, opposite: opposite)
        }
        let knownOrientation = orientation.hasReliableDirection
        let previous = history.recent.dropLast().last?.reading
        let unsignedFragment = detectSpeakers && primary.map {
            $0.highlightedObjective == nil && $0.line.text.count < 16
                && CharacterDialogue.parse($0.line.text, speakerRule: speakerRule) == nil
        } == true
        let changed = primary?.line.text != previous?.line.text
        let weak = unsignedFragment || (changed && (primary.map { !$0.isReliable } ?? true))
        let evidence = primary != nil || previous != nil
        var result: SubtitleRecognition?
        if knownOrientation || primary != nil, evidence, weak, history.degraded,
           sample?.hasTextEdges == true, timeForRetry,
           let enhanced = remotePlayVariant(original) {
            usedRemoteRetry = true
            let alternative = try? recognition(in: enhanced, original: original, mirrored: mirrored)
            let selected = history.select(raw: primary, filtered: alternative, detectSpeakers: detectSpeakers, rule: speakerRule)
            result = orientation.select(primary: selected, opposite: nil)
        } else {
            let opposite = checkMirror && timeForRetry ? try? recognition(in: pixels, original: original, mirrored: !mirrored) : nil
            result = orientation.select(primary: primary, opposite: opposite)
        }
        history.finish(result)
        return result
    }

    private static let toneTable: [UInt8] = (0...255).map { value in
        let knots: [(Double, Double)] = [(0, 0), (0.22, 0.12), (0.55, 0.64), (0.85, 0.94), (1, 1)]
        let x = Double(value) / 255
        let i = knots.indices.dropFirst().first { knots[$0].0 >= x } ?? knots.count - 1
        let (x0, y0) = knots[i - 1], (x1, y1) = knots[i]
        return UInt8(clamping: Int((255 * (y0 + (y1 - y0) * (x - x0) / (x1 - x0))).rounded()))
    }
    private static let identityTable = (0...255).map(UInt8.init)

    private func remotePlayVariant(_ pixels: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        guard w * h <= 6_000_000, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        var output: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &output) == kCVReturnSuccess,
              let output, CVPixelBufferLockBaseAddress(output, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(output, []) }
        var source = vImage_Buffer(data: CVPixelBufferGetBaseAddress(pixels), height: UInt(h), width: UInt(w),
                                   rowBytes: CVPixelBufferGetBytesPerRow(pixels))
        var dest = vImage_Buffer(data: CVPixelBufferGetBaseAddress(output), height: UInt(h), width: UInt(w),
                                 rowBytes: CVPixelBufferGetBytesPerRow(output))
        let error = Self.toneTable.withUnsafeBufferPointer { lut in
            vImageTableLookUp_ARGB8888(&source, &dest, lut.baseAddress!, lut.baseAddress!, lut.baseAddress!,
                                       Self.identityTable, vImage_Flags(kvImageNoFlags))
        }
        guard error == kvImageNoError else { return nil }
        CVBufferPropagateAttachments(pixels, output)
        return output
    }

    private func perform(_ request: VNRecognizeTextRequest, with handler: VNImageRequestHandler) throws {
        visionPasses += 1
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
            visionMS += ms
            if ms >= 500 { Self.timing.info("Vision request took \(Int(ms), privacy: .public) ms") }
        }
        try handler.perform([request])
    }

    private func recognition(in pixels: CVPixelBuffer, original: CVPixelBuffer, mirrored: Bool) throws -> SubtitleRecognition? {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: mirrored ? .upMirrored : .up)
        try perform(request, with: handler)
        let results = request.results ?? []
        guard let match = subtitle(from: results, in: original, mirrored: mirrored) else { return nil }
        let line = match.line

        // A short lookalike can be assigned to the wrong alphabet by automatic detection.
        guard line.text.count <= 12, !line.text.contains(where: \.isWhitespace),
              let original = results.first(where: {
                  $0.topCandidates(1).first?.string == line.text && $0.confidence <= 0.5
              }) else { return match }

        let alternative: AppLanguage = line.language == .russian ? .english : .russian
        retryRequest.recognitionLanguages = [request.recognitionLanguages[alternative == .russian ? 1 : 0]]
        guard timeForRetry, (try? perform(retryRequest, with: handler)) != nil else { return match }
        let bounds = original.boundingBox
        for result in retryRequest.results ?? [] where result.confidence >= 0.9 {
            let candidateBounds = result.boundingBox
            let overlap = bounds.intersection(candidateBounds)
            let area = max(bounds.width * bounds.height, candidateBounds.width * candidateBounds.height)
            guard !overlap.isNull, overlap.width * overlap.height >= area * 0.8,
                  let text = result.topCandidates(1).first?.string,
                  !text.contains(where: \.isWhitespace),
                  let corrected = SubtitleLine(text: text), corrected.language == alternative else { continue }
            return SubtitleRecognition(line: corrected, confidence: result.confidence, bounds: candidateBounds)
        }
        return match
    }

    private func subtitle(from results: [VNRecognizedTextObservation], in pixels: CVPixelBuffer,
                          mirrored: Bool) -> SubtitleRecognition? {
        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let hasBGRA = CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA
        let locked = hasBGRA && CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess
        defer { if locked { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) } }

        let base = locked ? CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) : nil
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let lines = results.compactMap { result -> SubtitleTextSelector.Observation? in
            guard let candidate = result.topCandidates(1).first else { return nil }
            let text = candidate.string
            let rect = result.boundingBox
            let appearance = base.map { bytes in
                // Vision returns upright bounds, but the pixel buffer still contains the original frame.
                let pixelRect = mirrored
                    ? CGRect(x: 1 - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
                    : rect
                return SubtitleTextSelector.textAppearance(in: pixelRect, bytes: bytes,
                                                           width: width, height: height, stride: stride)
            }
            return SubtitleTextSelector.Observation(text: text, bounds: rect, inkFraction: appearance?.inkFraction,
                                                    confidence: remotePlay ? min(result.confidence, candidate.confidence) : result.confidence,
                                                    hasObjectiveHighlight: appearance?.hasObjectiveHighlight ?? false)
        }
        return SubtitleTextSelector.recognize(from: lines, frameSize: CGSize(width: width, height: height),
                                              rowSeparator: "\n", detectSpeakers: detectSpeakers, speakerRule: speakerRule)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onFailure(BilingualText("Screen capture stopped. \(error.localizedDescription)",
                                "Захват остановлен. \(error.localizedDescription)"))
    }
}
