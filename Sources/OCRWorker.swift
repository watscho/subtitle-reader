import CoreVideo
import Foundation
import OSLog

// One serial caller per helper. Only the deadline and explicit shutdown run
// concurrently. Killing the child releases even a blocked pipe write or Vision call.
final class OCRWorker: @unchecked Sendable {
    private final class Child {
        let process = Process()
        let input = Pipe(), output = Pipe()
        var warm = false
    }
    private let lock = NSLock()
    private var child: Child?
    private var closed = false
    private var active: UUID?
    private var sendingFirstFrame = false
    private(set) var lastVisionMS = -1
    private static let log = Logger(subsystem: "local.subtitlesreader.reader", category: "OCRRecovery")

    deinit { close() }

    func close() {
        lock.withLock {
            closed = true
            discardChild()
        }
    }

    // Under lock. Process identities are never shared with another capture.
    private func discardChild() {
        if let child, child.process.isRunning { kill(child.process.processIdentifier, SIGKILL) }
        child = nil
        active = nil
    }

    func perform(_ pixels: CVPixelBuffer, mirrored: Bool = false, language: AppLanguage? = nil,
                 retryVision: () -> Bool = { true }) throws -> [OCRRow] {
        lastVisionMS = -1
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA, height > 0,
              width > 0, stride >= width * 4, stride <= OCRWire.maxBytes / height else { throw CocoaError(.fileReadCorruptFile) }
        let id = UUID()
        let current: Child = try lock.withLock {
            guard !closed else { throw CancellationError() }
            if child == nil {
                let c = Child()
                guard let url = Bundle.main.url(forAuxiliaryExecutable: "ReaderOCR") else {
                    throw BilingualText("The OCR helper is missing. Reinstall Subtitle Reader.",
                                        "Не найден модуль распознавания. Переустанови Subtitle Reader.")
                }
                c.process.executableURL = url
                c.process.standardInput = c.input
                c.process.standardOutput = c.output
                _ = fcntl(c.input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try c.process.run()
                child = c
            }
            active = id
            sendingFirstFrame = !child!.warm
            return child!
        }
        // A blocked pipe means the helper hasn't consumed the first crop. Once it
        // has, allow Vision to finish compiling models even on a cold system.
        let seconds = current.warm ? 5 : 60
        let queue = DispatchQueue.global(qos: .userInitiated)
        if !current.warm {
            queue.asyncAfter(deadline: .now() + .seconds(8)) { [weak self] in
                guard let self else { return }
                self.lock.withLock {
                    guard self.active == id, self.sendingFirstFrame else { return }
                    Self.log.error("OCR worker failed to read its first frame within 8 s.")
                    self.discardChild()
                }
            }
        }
        let deadline = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.withLock {
                guard self.active == id else { return }
                Self.log.error("Vision exceeded its \(seconds, privacy: .public) s deadline. Replacing OCR worker.")
                self.discardChild()
            }
        }
        queue.asyncAfter(deadline: .now() + .seconds(seconds), execute: deadline)
        defer { deadline.cancel() }
        func exchange() throws -> OCRReply {
            let flags: UInt32 = (language == nil ? 0 : (language == .english ? 2 : 4)) + (mirrored ? 1 : 0)
            let writer = current.input.fileHandleForWriting, reader = current.output.fileHandleForReading
            try writer.write(contentsOf: OCRWire.header([UInt32(width), UInt32(height), UInt32(stride), flags]))
            guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { throw CocoaError(.fileReadUnknown) }
            do {
                defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
                guard let base = CVPixelBufferGetBaseAddress(pixels) else { throw CocoaError(.fileReadUnknown) }
                try writer.write(contentsOf: Data(bytesNoCopy: base, count: height * stride, deallocator: .none))
            }
            if !current.warm { lock.withLock { sendingFirstFrame = false } }
            let count = Int(OCRWire.word(try OCRWire.read(reader, count: 4), 0))
            guard count > 0, count <= OCRWire.maxReply else { throw CocoaError(.fileReadCorruptFile) }
            return try JSONDecoder().decode(OCRReply.self, from: OCRWire.read(reader, count: count))
        }
        do {
            var reply = try exchange()
            // A failed Vision request can leave the helper and pipes healthy.
            // Keep the original deadline, including the time spent on the first attempt.
            if reply.error != nil, !reply.unsupportedLanguages, retryVision() {
                Self.log.info("Retrying a failed Vision request in the same OCR worker.")
                reply = try exchange()
            }
            lastVisionMS = reply.visionMS ?? -1
            if reply.unsupportedLanguages { throw BilingualText("This Mac cannot recognize both subtitle languages.",
                                                                 "На этом Mac недоступно распознавание обоих языков.") }
            if let error = reply.error { throw NSError(domain: "Vision", code: 1, userInfo: [NSLocalizedDescriptionKey: error]) }
            try lock.withLock {
                guard active == id else { throw CancellationError() }
                active = nil
                current.warm = true
            }
            return reply.rows
        } catch {
            lock.withLock { if active == id { discardChild() } }
            throw error
        }
    }
}
