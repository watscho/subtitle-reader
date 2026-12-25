import Accelerate
import CoreMedia
import CoreText
import OSLog
import ScreenCaptureKit
import CoreVideo

// Stream image state is protected by imageLock. The choice of frames is confined to queue. The live OCR
// request, history, and gate are confined to recognitionQueue.
final class SubtitleCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    // The prepared helper is handed off once to the live capture's serial queue.
    struct PreparedRecognition: @unchecked Sendable {
        fileprivate let worker: OCRWorker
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
    private var extendedChecks: [TimeInterval] = []
    private var lastContrastSeconds: TimeInterval = 0
    private(set) var visionMS = 0.0
    private(set) var visionPasses = 0
    private(set) var totalVisionPasses = 0
    private(set) var usedRemoteRetry = false
    private let worker: OCRWorker
    private var orientation = SubtitleOrientation()
    private var detectSpeakers: Bool
    private let characterProfile: String
    private var gate: SubtitleGate
    private var consecutiveErrors = 0
    private let sampleInterval: TimeInterval
    private var nextSampleAt: TimeInterval = 0
    private var sampleScheduled = false
    private var stopped = false
    private var replacedFrames = 0
    private let onRecovery: (@Sendable (Bool) -> Void)?
    private struct Image {
        /// The selected region, or the whole frame when its content rectangle is unknown.
        let pixels: CVPixelBuffer
        let npc: CVPixelBuffer?
        let content: CGRect?
        let isCropped: Bool
        var at: TimeInterval
        var generation: UInt64 = 0
        var savedStrength: Double?
    }
    private var sampler: CaptionSampler
    private var newest: Image?
    private var stillPictureCheck = false
    private var latestImage: Image?
    private var displaced: [Image] = []
    private var catchingUp = false
    private var lastPreview: String?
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
         onRecovery: (@Sendable (Bool) -> Void)? = nil,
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
        self.onRecovery = onRecovery
        self.windowRegion = windowRegion
        self.npcRegion = npcRegion
        self.worker = preparedRecognition?.worker ?? OCRWorker()
        self.sampleInterval = remotePlay && onPreview == nil ? 0.125 : 0.2
        self.sampler = CaptionSampler(interval: sampleInterval, confirmation: remotePlay ? 0.06 : 0.1)
        super.init()
    }

    /// The reader and the window latency test open their streams here, so both use the same settings.
    func makeStream(for source: CaptureSource) throws -> SCStream {
        // Look at every frame of a 30 fps game. CaptionSampler reads far fewer of them.
        source.configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        let stream = SCStream(filter: source.filter, configuration: source.configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        return stream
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

    func stopRecognition() {
        stopSampling()
        worker.close()
    }

    private func stopSampling() {
        imageLock.withLock {
            stopped = true
            latestImage = nil
            displaced.removeAll()
        }
    }

    func finishPreview() -> PreparedRecognition? {
        guard onPreview != nil else { return nil }
        stopSampling()
        guard let next = worker.takeWarmWorker() else {
            worker.close()
            return nil
        }
        return PreparedRecognition(worker: next)
    }

    deinit { stopRecognition() }

    /// Exercise Vision with both subtitle alphabets before releasing the live stream.
    /// The sample never enters the subtitle gate or preview.
    static func prepareRecognition(size: CGSize) async -> PreparedRecognition? {
        let worker = OCRWorker()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                preparationQueue.async {
                    guard let image = preparationImage(size: size) else {
                        done.resume(returning: nil)
                        return
                    }
                    let start = ProcessInfo.processInfo.systemUptime
                    do {
                        _ = try worker.perform(image)
                        let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                        timing.info("Vision prepared in \(ms, privacy: .public) ms")
                        done.resume(returning: PreparedRecognition(worker: worker))
                    } catch {
                        timing.warning("Vision preparation failed: \(error.localizedDescription, privacy: .public)")
                        done.resume(returning: nil)
                    }
                }
            }
        } onCancel: { worker.close() }
    }

    private static func preparationImage(size: CGSize) -> CVPixelBuffer? {
        guard size.width.isFinite, size.height.isFinite,
              size.width >= 32, size.height >= 12, size.width * size.height <= 6_000_000 else { return nil }
        // A large display selection need not cross the pipe to initialize
        // the bilingual detector. Only this synthetic image is bounded.
        let width = min(960, Int(size.width)), height = min(128, Int(size.height))
        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
              let buffer, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let caption = "Готово. Ready."
        let font = CTFontCreateWithName("Helvetica" as CFString, min(48, CGFloat(height) * 0.65, CGFloat(width) / 9), nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: caption, attributes: attributes))
        let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textPosition = CGPoint(x: max(0, (CGFloat(width) - textWidth) / 2), y: (CGFloat(height) - CTFontGetSize(font)) / 2)
        CTLineDraw(line, context)
        return buffer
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
            receive(crop(pixels, content: content, at: ProcessInfo.processInfo.systemUptime), timestamp: timestamp)
        case .idle:
            break // The previously observed screen is still visible.
        default:
            sampler.reset()
            newest = nil
            let changed = imageLock.withLock {
                guard !stopped, !lastSuspended else { return false }
                lastSuspended = true
                incomingGeometry = nil
                generation &+= 1
                lastTimestamp = nil
                latestImage = nil
                displaced.removeAll()
                catchingUp = false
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

    /// Copy the selected region at once, so that no surface of the stream's pool is held while Vision is busy.
    private func crop(_ pixels: CVPixelBuffer, content: CGRect?, at: TimeInterval) -> Image {
        let bounds = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        let known = content ?? (windowRegion == nil && npcRegion == nil ? bounds : nil)
        guard let known, !known.isEmpty,
              let text = WindowRegion.copy(pixels, rect: windowRegion?.pixelRect(in: known) ?? bounds) else {
            return Image(pixels: pixels, npc: nil, content: content, isCropped: false, at: at)
        }
        return Image(pixels: text, npc: npcRegion.flatMap { $0.crop(pixels, content: known) }, content: content, isCropped: true, at: at)
    }

    /// Runs on the stream queue for each frame.
    private func receive(_ image: Image, timestamp: CMTime) {
        guard image.isCropped else {
            enqueue(image, timestamp: timestamp)
            return
        }
        if let newest, newest.content != image.content || CVPixelBufferGetWidth(newest.pixels) != CVPixelBufferGetWidth(image.pixels) {
            sampler.reset()
        }
        newest = image
        if sampler.shouldRead(image.pixels, at: image.at) { enqueue(image, timestamp: timestamp) }
        checkStillPicture()
    }

    private func checkStillPicture() {
        guard !stillPictureCheck, let deadline = sampler.stillPictureDeadline else { return }
        stillPictureCheck = true
        // Leave a moving picture time to bring a newer frame first.
        let delay = max(0, deadline - ProcessInfo.processInfo.systemUptime) + 0.04
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            stillPictureCheck = false
            let now = ProcessInfo.processInfo.systemUptime
            if let deadline = sampler.stillPictureDeadline, now >= deadline + 0.03, var image = newest {
                image.at = now
                sampler.readStillPicture(at: now)
                enqueue(image, timestamp: .invalid)
            }
            checkStillPicture()
        }
    }

    func submit(_ pixels: CVPixelBuffer, content: CGRect?, timestamp: CMTime, at: TimeInterval) {
        enqueue(crop(pixels, content: content, at: at), timestamp: timestamp)
    }

    // Called serially on the stream queue. A displaced crop may be the only frame of a line.
    private func enqueue(_ image: Image, timestamp: CMTime) {
        let at = image.at
        let geometry = image.content ?? CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(image.pixels),
                                               height: CVPixelBufferGetHeight(image.pixels))
        let candidate = imageLock.withLock { () -> Image? in
            guard remotePlay, onPreview == nil, !catchingUp, incomingGeometry == geometry,
                  let previous = latestImage, at - previous.at <= RemotePlayFrames.historyWindow else { return nil }
            return previous
        }
        // Keep pixel access outside the sampling lock.
        let saved = candidate.flatMap(saveDisplaced)
        imageLock.withLock {
            guard !stopped else { return }
            if timestamp.isNumeric, let lastTimestamp, lastTimestamp.isNumeric, timestamp <= lastTimestamp { return }
            if let incomingGeometry, incomingGeometry != geometry {
                generation &+= 1
                displaced.removeAll()
                catchingUp = false
            }
            incomingGeometry = geometry
            lastTimestamp = timestamp
            lastSuspended = false
            if let latestImage {
                if let saved, saved.at == latestImage.at, saved.generation == generation, !catchingUp {
                    // Keep the strongest earlier strokes and the newest
                    // candidate, in time order. Background edges alone can
                    // otherwise displace a single frame of real text.
                    if displaced.count == 2 {
                        let keepFirst = at - displaced[0].at <= RemotePlayFrames.historyWindow
                            && (displaced[0].savedStrength ?? 0) > (displaced[1].savedStrength ?? 0)
                        displaced.remove(at: keepFirst ? 1 : 0)
                        replacedFrames += 1
                    }
                    displaced.append(saved)
                } else {
                    replacedFrames += 1
                }
            }
            latestImage = image
            latestImage?.generation = generation
            scheduleSampleIfNeeded()
        }
    }

    private func saveDisplaced(_ image: Image) -> Image? {
        let sizes = [image.pixels, image.npc].compactMap { $0 }.map { CVPixelBufferGetWidth($0) * CVPixelBufferGetHeight($0) }
        // Limit private storage to half a megapixel per pair of crops.
        guard image.isCropped, sizes.reduce(0, +) <= 524_288, npcRegion == nil || image.npc != nil,
              let sample = RemotePlaySample(pixels: image.pixels), sample.hasTextEdges else { return nil }
        var copy = image
        copy.savedStrength = sample.edgeStrength * Double(sample.edgeCount)
        return copy
    }

    // Called under imageLock. Never enqueue a second timer.
    private func scheduleSampleIfNeeded() {
        guard !stopped, !sampleScheduled, latestImage != nil else { return }
        sampleScheduled = true
        let delay = max(0, nextSampleAt - ProcessInfo.processInfo.systemUptime)
        recognitionQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.sampleSubtitle()
        }
    }

    private func sampleSubtitle() {
        defer {
            imageLock.withLock {
                sampleScheduled = false
                scheduleSampleIfNeeded()
            }
        }
        let pending = imageLock.withLock { () -> Image? in
            guard let latest = latestImage else { return nil }
            let now = ProcessInfo.processInfo.systemUptime
            // Freeze the batch while draining it. Even in continuous overload
            // the next fresh sample waits for at most two saved crops.
            while !displaced.isEmpty {
                let saved = displaced.removeFirst()
                guard now - saved.at <= RemotePlayFrames.historyWindow else { replacedFrames += 1; continue }
                catchingUp = true
                return saved
            }
            catchingUp = false
            latestImage = nil
            // CaptionSampler already spaced the frames of a live stream.
            nextSampleAt = onPreview == nil ? 0 : now + sampleInterval
            return latest
        }
        guard let image = pending else { return }
        let observedAt = image.at
        let pixels = image.pixels
        guard image.isCropped else {
            resetHistory()
            publish(SubtitleFrame(hasDialogue: nil), at: observedAt)
            return
        }
        do {
            let geometry = image.content ?? CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels),
                                                    height: CVPixelBufferGetHeight(pixels))
            if lastGeometry != geometry { resetHistory(); lastGeometry = geometry }
            let previousDirection = orientation
            let recognized = try recognize(in: pixels, observedAt: observedAt)
            func isCurrent() -> Bool {
                imageLock.withLock {
                    guard !stopped, generation == image.generation else { return false }
                    guard remotePlay, let latestImage else { return true }
                    // Only a matching contrast read earns one extra sample.
                    if recognized?.corroborated == true {
                        return max(latestImage.at, ProcessInfo.processInfo.systemUptime) - image.at
                            <= RemotePlayFrames.historyWindow + sampleInterval
                    }
                    return latestImage.at - image.at <= RemotePlayFrames.historyWindow
                }
            }
            guard isCurrent() else {
                resetHistory()
                // Discard the stale read, but retain direction established
                // before it if the same stream geometry is still active.
                if imageLock.withLock({ generation == image.generation && !stopped }) {
                    orientation = previousDirection
                }
                return
            }
            if let onPreview {
                let text = recognized?.line.text ?? ""
                if lastPreview != text {
                    lastPreview = text
                    onPreview(text)
                }
            } else {
                let readNPCName: (() -> String?)? = detectSpeakers && npcRegion != nil
                    ? { [self] in image.npc.flatMap(recognizeNPCName) } : nil
                var nextGate = gate
                let frame = nextGate.readFrame(recognized?.line.text ?? "", confidence: recognized?.confidence ?? 0,
                                               highlightedObjective: recognized?.highlightedObjective, detectSpeakers: detectSpeakers,
                                               speakerRule: speakerRule, remotePlay: remotePlay,
                                               corroborated: recognized?.corroborated == true, observedAt: observedAt,
                                               readNPCName: readNPCName)
                // A resize or suspension can invalidate both crops while the second Vision request runs.
                guard isCurrent() else { resetHistory(); return }
                gate = nextGate
                publish(frame, at: observedAt)
            }
            if consecutiveErrors > 0 { onRecovery?(false) }
            consecutiveErrors = 0
        } catch let permanent as BilingualText {
            stopRecognition()
            onFailure(permanent)
        } catch {
            guard !imageLock.withLock({ stopped }) else { return }
            resetHistory()
            publish(SubtitleFrame(hasDialogue: nil), at: observedAt)
            consecutiveErrors += 1
            if consecutiveErrors == 1 { onRecovery?(true) }
            let delay = consecutiveErrors == 1 ? sampleInterval : min(8, 0.5 * Double(1 << min(consecutiveErrors - 2, 4)))
            Self.timing.warning("OCR failed. Retrying in \(delay, privacy: .public) s: \(error.localizedDescription, privacy: .public)")
            imageLock.withLock {
                nextSampleAt = ProcessInfo.processInfo.systemUptime + delay
                displaced.removeAll()
                catchingUp = true
                if !stopped && generation == image.generation && !lastSuspended && latestImage == nil { latestImage = image }
            }
        }
    }

    func recognizeNPCName(in crop: CVPixelBuffer) -> String? {
        guard let rows = try? perform(crop, mirrored: orientation.mirrored) else { return nil }
        // The target name is on the bottom row under any action prompts included in the selection.
        let names = rows.compactMap { observation -> (name: String, bounds: CGRect)? in
            let name = SubtitleGate.npcLabel(observation.text)
            return name.contains(where: \.isLetter) ? (name, observation.bounds) : nil
        }
        guard let bottom = names.min(by: { $0.bounds.midY < $1.bounds.midY }) else { return nil }
        return names.filter { $0.bounds.minY <= bottom.bounds.midY && $0.bounds.maxY >= bottom.bounds.midY }
            .sorted { $0.bounds.minX < $1.bounds.minX }.map(\.name).joined(separator: " ")
    }

    private func publish(_ frame: SubtitleFrame, at time: TimeInterval) {
        guard onPreview == nil,
              lastDialogueVisibility != frame.hasDialogue || !frame.subtitles.isEmpty || !frame.speakerCorrections.isEmpty else { return }
        lastDialogueVisibility = frame.hasDialogue
        onFrame(frame, time)
    }

    func resetHistory() {
        history = RemotePlayFrames()
        orientation = SubtitleOrientation()
        extendedChecks.removeAll()
        lastContrastSeconds = 0
        gate.discardPendingObservations()
    }

    private var timeForRetry: Bool {
        guard remotePlay else { return true }
        // Budget a second pass using the cost of the first, including IPC.
        return visionPasses < 2 && ProcessInfo.processInfo.systemUptime + visionMS / 1000 < retryDeadline
            && imageLock.withLock { latestImage == nil && !lastSuspended }
    }

    // A complete line can vanish while Vision is busy. Allow one contrast
    // check, without extending mirror, fragment or language retries.
    private func timeForConfirmation(_ text: String, signed: Bool, observedAt: TimeInterval) -> Bool {
        if timeForRetry { return true }
        guard visionPasses == 1 else { return false }
        let lines = text.split(separator: "\n")
        guard let last = lines.last, signed || last.split(whereSeparator: \.isWhitespace).count >= 3 else { return false }
        if lines.count > 1 {
            guard !signed, lines.count == 2, last.count >= 14,
                  history.recent.dropLast().last?.reading?.line.text == String(lines[0]) else { return false }
        }
        let now = ProcessInfo.processInfo.systemUptime
        let started = retryDeadline - sampleInterval
        return imageLock.withLock {
            guard !stopped, !lastSuspended else { return false }
            let elapsed = now - started
            let pendingAge = latestImage.map { max($0.at, now) - observedAt }
            guard Self.canFinishConfirmation(elapsed: elapsed, interval: sampleInterval,
                                             pendingAge: pendingAge, previousCost: lastContrastSeconds) else { return false }
            // Two adjacent lines may both need a check. Bound extra work in
            // sustained overload even when every crop contains a new line.
            if signed || lines.count > 1 || max(elapsed, pendingAge ?? 0) > 1.25 * sampleInterval {
                extendedChecks.removeAll { now - $0 >= RemotePlayFrames.historyWindow }
                guard extendedChecks.count < 2 else { return false }
                extendedChecks.append(now)
            }
            return true
        }
    }

    static func canFinishConfirmation(elapsed: TimeInterval, interval: TimeInterval,
                                      pendingAge: TimeInterval?, previousCost: TimeInterval = 0) -> Bool {
        // Estimate contrast work from that pass alone. Consecutive slow
        // primary reads need not imply that a contrast check takes as long.
        let window = RemotePlayFrames.historyWindow + interval
        let reserve = max(interval / 2, min(previousCost * 1.25, RemotePlayFrames.historyWindow / 2))
        return max(elapsed, pendingAge ?? 0) <= window - reserve
    }

    func recognize(in pixels: CVPixelBuffer, appearancePixels: CVPixelBuffer? = nil,
                   observedAt: TimeInterval) throws -> SubtitleRecognition? {
        let original = appearancePixels ?? pixels
        let mirrored = orientation.mirrored
        let start = ProcessInfo.processInfo.systemUptime
        visionPasses = 0
        visionMS = 0
        usedRemoteRetry = false
        retryDeadline = start + sampleInterval
        let sample = remotePlay ? RemotePlaySample(pixels: original) : nil
        let canReuse = detectSpeakers && onPreview == nil && pixels === original
        if let sample {
            let size = CGSize(width: CVPixelBufferGetWidth(original), height: CVPixelBufferGetHeight(original))
            guard history.begin(sample: sample, at: observedAt, size: size) else { return nil }
            if canReuse, let stable = history.reuseStableReading(in: pixels) { return stable }
        }
        let raw = try perform(pixels, mirrored: mirrored)
        let primary = try recognition(in: pixels, original: original, mirrored: mirrored, observations: raw)
        // A parsed speaker label is stronger direction evidence than the
        // confidence of a reversed interjection on the same frame.
        let signed = detectSpeakers && primary.map {
            CharacterDialogue.parse($0.line.text, speakerRule: speakerRule, recognitionPreset: characterProfile) != nil
        } == true
        let checkMirror = orientation.shouldCheckOpposite(primary: primary) && !signed
        guard remotePlay else {
            let opposite = checkMirror ? try recognition(in: pixels, original: original, mirrored: !mirrored) : nil
            return orientation.select(primary: primary, opposite: opposite)
        }
        let knownOrientation = orientation.hasReliableDirection
        let previous = history.recent.dropLast().last?.reading
        let unsignedFragment = detectSpeakers && !signed && primary.map {
            $0.highlightedObjective == nil && $0.line.text.count < 16
        } == true
        let changed = primary?.line.text != previous?.line.text
        let weak = unsignedFragment || (changed && (primary.map { !$0.isReliable } ?? true))
        let evidence = primary != nil || previous != nil
        var result: SubtitleRecognition?
        // Confirm a new, complete caption without waiting for it to appear
        // on a second sample. Never spend a third pass.
        let contrastStart = ProcessInfo.processInfo.systemUptime
        if detectSpeakers, onPreview == nil, changed, let primary,
           signed || knownOrientation, primary.confidence >= 0.95, primary.highlightedObjective == nil,
           let bounds = primary.bounds, abs(bounds.midX - 0.5) <= 0.06, bounds.minX > 0.01, bounds.maxX < 0.99,
           let end = primary.line.text.last, ".!?…".contains(end),
           signed || (primary.line.text.count >= 18 && primary.line.text.first?.isUppercase == true),
           timeForConfirmation(primary.line.text, signed: signed, observedAt: observedAt),
           let enhanced = remotePlayVariant(original) {
            usedRemoteRetry = true
            let second = try recognition(in: enhanced, original: original, mirrored: mirrored)
            lastContrastSeconds = ProcessInfo.processInfo.systemUptime - contrastStart
            result = orientation.select(primary: primary, opposite: nil)
            if let second, second.confidence >= 0.9, second.highlightedObjective == nil,
               second.line.text.caseInsensitiveCompare(primary.line.text) == .orderedSame {
                result?.corroborated = true
            }
        } else if knownOrientation || primary != nil, evidence, weak, history.degraded,
           sample?.hasTextEdges == true, timeForRetry,
           let enhanced = remotePlayVariant(original) {
            usedRemoteRetry = true
            let alternative = try recognition(in: enhanced, original: original, mirrored: mirrored)
            let selected = history.select(raw: primary, filtered: alternative, detectSpeakers: detectSpeakers, rule: speakerRule)
            result = orientation.select(primary: selected, opposite: nil)
        } else {
            // A legible button already gives us the reading direction. A blank
            // result on this menu doesn't need another pass in reverse.
            let menu = primary == nil && detectSpeakers && raw.contains { SubtitleTextSelector.isButtonLabel($0.text) }
            let checkDirection = checkMirror && !menu && (!knownOrientation || primary != nil || sample?.hasTextEdges != false)
            let opposite = checkDirection && timeForRetry ? try recognition(in: pixels, original: original, mirrored: !mirrored) : nil
            result = orientation.select(primary: primary, opposite: opposite)
        }
        history.finish(result, signedPixels: canReuse && signed && visionPasses == 1 ? pixels : nil)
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

    private func perform(_ pixels: CVPixelBuffer, mirrored: Bool, language: AppLanguage? = nil) throws -> [OCRRow] {
        visionPasses += 1
        totalVisionPasses += 1
        let start = ProcessInfo.processInfo.systemUptime
        defer {
            let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
            visionMS += ms
            if ms >= sampleInterval * 1000 {
                let replaced = imageLock.withLock { replacedFrames }
                Self.timing.info("Slow OCR request total_ms=\(Int(ms), privacy: .public) vision_ms=\(self.worker.lastVisionMS, privacy: .public) replaced_total=\(replaced, privacy: .public)")
            }
        }
        return try worker.perform(pixels, mirrored: mirrored, language: language) {
            guard visionPasses == 1,
                  imageLock.withLock({ !stopped && !lastSuspended && latestImage == nil }) else { return false }
            visionPasses += 1
            return true
        }
    }

    private func recognition(in pixels: CVPixelBuffer, original: CVPixelBuffer, mirrored: Bool,
                             observations: [OCRRow]? = nil) throws -> SubtitleRecognition? {
        let results = try observations ?? perform(pixels, mirrored: mirrored)
        guard let match = subtitle(from: results, in: original, mirrored: mirrored) else { return nil }
        let line = match.line

        // A short lookalike can be assigned to the wrong alphabet by bilingual recognition.
        guard line.text.count <= 12, !line.text.contains(where: \.isWhitespace),
              let original = results.first(where: {
                  $0.text == line.text && $0.confidence <= 0.5
              }) else { return match }

        let alternative: AppLanguage = line.language == .russian ? .english : .russian
        guard timeForRetry else { return match }
        let rows = try perform(pixels, mirrored: mirrored, language: alternative)
        let bounds = original.bounds
        for result in rows where result.confidence >= 0.9 {
            let candidateBounds = result.bounds
            let overlap = bounds.intersection(candidateBounds)
            let area = max(bounds.width * bounds.height, candidateBounds.width * candidateBounds.height)
            let text = result.text
            guard !overlap.isNull, overlap.width * overlap.height >= area * 0.8,
                  !text.contains(where: \.isWhitespace),
                  !SubtitleTextSelector.isPlate(text, game: detectSpeakers),
                  let corrected = SubtitleLine(text: text), corrected.language == alternative else { continue }
            return SubtitleRecognition(line: corrected, confidence: result.confidence, bounds: candidateBounds)
        }
        return match
    }

    private func subtitle(from results: [OCRRow], in pixels: CVPixelBuffer,
                          mirrored: Bool) -> SubtitleRecognition? {
        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let hasBGRA = CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA
        let locked = hasBGRA && CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess
        defer { if locked { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) } }

        let base = locked ? CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) : nil
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let lines = results.compactMap { result -> SubtitleTextSelector.Observation? in
            let text = result.text
            let rect = result.bounds
            let appearance = base.map { bytes in
                // Vision returns upright bounds, but the pixel buffer still contains the original frame.
                let pixelRect = mirrored
                    ? CGRect(x: 1 - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
                    : rect
                return SubtitleTextSelector.textAppearance(in: pixelRect, bytes: bytes,
                                                           width: width, height: height, stride: stride)
            }
            return SubtitleTextSelector.Observation(text: text, bounds: rect, inkFraction: appearance?.inkFraction,
                                                    confidence: remotePlay ? min(result.confidence, result.candidateConfidence) : result.confidence,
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
