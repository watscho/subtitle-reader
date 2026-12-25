import AppKit
import AVFoundation
import Combine
import OSLog
import QuartzCore
import ScreenCaptureKit
@testable import ReaderCore

/// Times captions from their first appearance in a window to the first audible sample of their voice.
/// The window, ScreenCaptureKit stream, Vision helper, confirmation, queue, Silero and audio graph are the
/// app's own. The program captures only its own window, which needs no screen recording permission,
/// and the output device is silenced after the measuring point.
/// Run with Tests/Integration/check-subtitle-latency.sh. SUBTITLE_TEST_LATENCY_CLIP and SUBTITLE_TEST_LATENCY_CUES
/// replace the generated clip with local footage and a table of its captions.
/// SUBTITLE_TEST_LATENCY_STANDARD=1 measures capture without the Remote Play option.
@main
struct SubtitleToSound {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical],
                                                             reason: "Measure subtitle latency")
        Task { @MainActor in
            do {
                try await LatencyRun().run()
                exit(0)
            } catch {
                print("Subtitle latency check failed:", error)
                exit(1)
            }
        }
        app.run()
        ProcessInfo.processInfo.endActivity(activity)
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

/// Peaks of the reader's own output in 1 ms steps, on the same clock as the display and capture callbacks.
final class SoundProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var peaks: [(at: Double, value: Float)] = []

    func append(_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) {
        guard time.isHostTimeValid, let samples = buffer.floatChannelData?[0] else { return }
        let start = AVAudioTime.seconds(forHostTime: time.hostTime), rate = buffer.format.sampleRate
        let step = max(1, Int(rate / 1000))
        let new = stride(from: 0, to: Int(buffer.frameLength), by: step).map { first in
            (at: start + Double(first) / rate,
             value: (first..<min(first + step, Int(buffer.frameLength))).reduce(Float(0)) { max($0, abs(samples[$1])) })
        }
        lock.withLock { peaks += new }
    }

    func firstSound(after time: Double, before end: Double, level: Float) -> Double? {
        lock.withLock { peaks.first { $0.at >= time && $0.at < end && $0.value > level }?.at }
    }
}

/// Every complete frame ScreenCaptureKit delivers, identified by the number drawn on it.
/// A stream serves one screen output, so the probe takes that place and passes each frame on to the reader.
final class FrameProbe: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock()
    private var arrivals: [(index: Int, at: Double)] = []
    private let capture: SubtitleCapture

    init(_ capture: SubtitleCapture) { self.capture = capture }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        let now = ProcessInfo.processInfo.systemUptime
        defer { capture.stream(stream, didOutputSampleBuffer: sample, of: type) }
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue, let pixels = sample.imageBuffer,
              let index = CaptionClip.index(in: pixels) else { return }
        lock.withLock { arrivals.append((index, now)) }
    }

    var frames: [(index: Int, at: Double)] { lock.withLock { arrivals } }
}

/// Shows the clip on its own thread, so that work in the reader never delays the picture.
final class ClipView: NSView, @unchecked Sendable {
    private let lock = NSLock()
    private var reader: ClipReader?
    private var start: Double?
    private var shown: [Int: Double] = [:]
    private var current: CVPixelBuffer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .black
        layer?.contentsGravity = .resize
    }
    required init?(coder: NSCoder) { fatalError() }

    @MainActor func play(_ reader: ClipReader) {
        self.reader = reader
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        let thread = Thread {
            link.add(to: .current, forMode: .common)
            while !Thread.current.isCancelled { RunLoop.current.run(mode: .default, before: .now + 0.25) }
            link.invalidate()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let target = link.targetTimestamp
        let first = lock.withLock { () -> Double in
            if start == nil { start = target }
            return start!
        }
        guard let layer, let next = reader?.frame(dueAt: Int(((target - first) * Double(CaptionClip.fps)).rounded())),
              let surface = CVPixelBufferGetIOSurface(next.pixels)?.takeUnretainedValue() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        CATransaction.commit()
        CATransaction.flush()
        lock.withLock {
            current = next.pixels
            shown[next.index] = target
        }
    }

    /// When the first frame at or after this one was due on the display.
    func time(of index: Int) -> Double? {
        lock.withLock { (index..<index + 12).lazy.compactMap { self.shown[$0] }.first }
    }
    var framesShown: Int { lock.withLock { shown.count } }
}

@MainActor
final class LatencyRun {
    private struct Line {
        let cue: Cue
        var visible = 0.0
        var captured, confirmed, requested, pcm, scheduled, audible: Double?
        var text: String?
        var voice: String?
        var starts = 0
    }
    private struct Confirmed { let at, observedAt: Double; let line: SubtitleLine }

    private let environment = ProcessInfo.processInfo.environment
    private var confirmed: [Confirmed] = []
    // Quiet consonants fall below this level, as in the earlier gap measurements.
    private static let audibleLevel: Float = 0.006
    private static let mixerVolume: Float = 0.001

    func run() async throws {
        guard let raw = environment["SUBTITLE_TEST_LATENCY"], let language = AppLanguage(rawValue: raw),
              let folder = environment["SUBTITLE_TEST_LATENCY_OUTPUT"].map({ URL(fileURLWithPath: $0) }) else {
            throw Failure("Run Tests/Integration/check-subtitle-latency.sh")
        }
        let name = environment["SUBTITLE_TEST_LATENCY_NAME"] ?? raw
        let project = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let footage = environment["SUBTITLE_TEST_LATENCY_CLIP"].map { URL(fileURLWithPath: $0) }
        let cues = try footage == nil ? cues(language, project: project) : self.footage(environment["SUBTITLE_TEST_LATENCY_CUES"])
        let seconds = cues.last!.until + 0.5
        let clip = footage ?? folder.appending(path: "captions-\(raw).mp4")
        if !FileManager.default.fileExists(atPath: clip.path) { try CaptionClip.write(cues, seconds: seconds, to: clip) }

        let suite = "SubtitleToSound-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let worker = VoiceProcess(.silero, installedModels: VoiceProcess.installedModelsDirectory,
                                  developmentRuntime: project.appending(path: ".silero"),
                                  script: project.appending(path: "Voice/silero_worker.py"))
        let voice = SubtitleVoice(processes: [.silero: worker])
        let sound = SoundProbe()
        let deviceLatency = try listen(to: voice, sound)
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice, bundledCatalogue: nil)
        defer { reader.stop(prepareForNextStart: false); worker.unload() }
        reader.setInterfaceLanguage(language)
        reader.setReadingMode(.game)
        reader.setCaptureOptions(rule: .init(), remotePlay: true)
        reader.prioritizeCast = true
        let male: SubtitleSpeaker = language == .russian ? .aidar : .jamie, female: SubtitleSpeaker = language == .russian ? .kseniya : .alex
        func speaker(_ cue: Cue) throws -> SubtitleSpeaker {
            guard let name = cue.voice else { return cue.role == "jason" || cue.role == "narrator" ? male : female }
            guard let speaker = voice.availableSpeakers.first(where: { $0.rawValue == name }) else { throw Failure("Unknown voice \(name)") }
            return speaker
        }
        let voices = try cues.map { try speaker($0).rawValue }
        reader.setSpeaker(male)
        for (label, cue) in Dictionary(cues.compactMap { cue in cue.label.map { ($0, cue) } }, uniquingKeysWith: { a, _ in a }) {
            let id = try reader.ensureDialogueCharacter(named: label, language: language, profileID: reader.activeGame.id)
            reader.assignCharacterVoice(try speaker(cue), id: id)
            reader.setCharacterPlayback(cue.role == "vendor" ? .background : .foreground, id: id)
        }

        // Other programs can bring macOS to a memory warning, which unloads idle voices. Hold the reader's
        // own response at normal, so that runs on a busy and on a free Mac measure the same work.
        let systemPressure = VoicePressureObserver.systemLevel()
        let pressure = Task { @MainActor in
            while !Task.isCancelled {
                if VoicePressureObserver.systemLevel() != .normal {
                    voice.handleMemoryPressure(.normal)
                    voice.prewarm(.silero)
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { pressure.cancel() }

        // Load the models and connect the audio graph before anything is timed.
        voice.handleMemoryPressure(.normal)
        voice.prewarm(.silero)
        try await wait(60, "Silero did not start") { voice.isWorkerReady(.silero) }
        var warmup = SubtitleLine(text: language.text("Sound check.", "Проверка звука."))!
        warmup.occurrenceID = UUID()
        reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [warmup]), at: ProcessInfo.processInfo.systemUptime)
        try await wait(20, "The warm-up line did not play: \(reader.status.english)") { reader.queue.lastCompleted?.text == warmup.text && !voice.isSpeaking }

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let size = CGSize(width: CGFloat(CaptionClip.width) / scale, height: CGFloat(CaptionClip.height) / scale)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let window = NSWindow(contentRect: CGRect(x: screen.maxX - size.width, y: screen.maxY - size.height, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // A covered window is redrawn about twice a second, so keep it in front without taking the focus.
        window.level = .floating
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = ClipView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))

        let content = try await SCShareableContent.currentProcess
        guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw Failure("The test window cannot be captured")
        }
        let frame = CGRect(x: 0, y: 0, width: CaptionClip.width, height: CaptionClip.height)
        let source = CaptureSource.window(own, region: WindowRegion(selection: CaptionClip.subtitles, in: frame))
        guard let prepared = await SubtitleCapture.prepareRecognition(size: source.subtitleSize) else { throw Failure("Vision did not start") }
        let capture = try SubtitleCapture(windowRegion: source.windowRegion, detectSpeakers: true,
                                          characterProfile: reader.characters.profile, characterAliases: reader.characters.speakerAliases(),
                                          remotePlay: ProcessInfo.processInfo.environment["SUBTITLE_TEST_LATENCY_STANDARD"] == nil,
                                          speakerRule: reader.activeGame.rule,
                                          recognitionPreset: reader.activeGame.recognitionPreset, preparedRecognition: prepared,
                                          onFrame: { [weak self] frame, time in
            DispatchQueue.main.async {
                let now = ProcessInfo.processInfo.systemUptime
                self?.confirmed += frame.subtitles.map { Confirmed(at: now, observedAt: time, line: $0) }
                reader.receive(frame, at: time)
            }
        }, onFailure: { print("Capture stopped:", $0.english) })
        let stream = try capture.makeStream(for: source)
        let frames = FrameProbe(capture)
        try stream.removeStreamOutput(capture, type: .screen)
        try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: capture.queue)
        try await stream.startCapture()
        let clock = Date(), load = Self.cpuSeconds(), helperLoad = Self.helperSeconds()
        let clipReader = try await ClipReader(clip)
        defer { clipReader.stop() }
        try await Task.sleep(for: .milliseconds(400))
        view.play(clipReader)
        try await Task.sleep(for: .seconds(seconds))
        try await wait(20, "Playback did not finish") { !voice.isSpeaking && !reader.queue.hasPending }
        let used = Self.cpuSeconds() - load, helperUsed = Self.helperSeconds() - helperLoad, elapsed = Date().timeIntervalSince(clock)
        try await stream.stopCapture()
        capture.stopRecognition()
        try await Task.sleep(for: .milliseconds(200))

        // The window is still before and after the clip, and a still picture produces no new frames.
        let delivered = frames.frames.filter { $0.index > 0 }
        let longest = zip(delivered.dropFirst(), delivered).map { $0.at - $1.at }.max() ?? .infinity
        guard view.framesShown > Int(seconds * 50), longest < 0.4 else {
            throw Failure("The window was hidden or the Mac was busy: \(view.framesShown) frames shown, longest capture gap \(longest) s")
        }
        var lines = cues.map { Line(cue: $0) }
        for i in lines.indices {
            let index = Int((lines[i].cue.at * Double(CaptionClip.fps)).rounded())
            guard let visible = view.time(of: index) else { throw Failure("Caption \(i + 1) was not shown") }
            lines[i].visible = visible
            lines[i].captured = delivered.first { $0.index >= index && $0.index < index + 60 }?.at
        }
        var events = try speechEvents(since: clock)
        var extra = [String]()
        for item in confirmed {
            guard let i = match(item, lines) else { extra.append(item.line.caption); continue }
            if lines[i].confirmed == nil { lines[i].confirmed = item.at; lines[i].text = item.line.text }
            else if lines[i].text != item.line.text { extra.append(item.line.caption) }
            // A reply added below a visible line shares its occurrence, so take the records in order.
            guard let id = item.line.occurrenceID?.uuidString, let event = events[id]?.first else { continue }
            events[id]?.removeFirst()
            lines[i].starts += 1
            guard lines[i].starts == 1 else { continue }
            lines[i].requested = item.observedAt + event.requested
            lines[i].pcm = item.observedAt + event.pcm
            lines[i].scheduled = item.observedAt + event.scheduled
            lines[i].voice = event.voice
            lines[i].audible = sound.firstSound(after: item.observedAt + event.scheduled, before: item.observedAt + event.scheduled + 1,
                                                level: Self.audibleLevel * Self.mixerVolume)
        }
        try report(lines, extra: extra, name: name, folder: folder, voices: voices,
                   summary: String(format: "Captured %d frames in %.0f s, %d Vision passes. CPU %.1f%% of one core with the test picture, Vision helper %.1f%%. Output device adds %.1f ms. Memory pressure %@.",
                                   delivered.count, elapsed, capture.totalVisionPasses, used / elapsed * 100, helperUsed / elapsed * 100,
                                   deviceLatency * 1000, systemPressure.map { "\($0)" } ?? "unknown"))
    }

    private func wait(_ seconds: Double, _ reason: @autoclosure () -> String, until condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            guard ContinuousClock.now < end else { throw Failure(reason()) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func cues(_ language: AppLanguage, project: URL) throws -> [Cue] {
        func rows(_ path: String) throws -> [[String]] {
            try String(contentsOf: project.appending(path: path), encoding: .utf8).split(separator: "\n").dropFirst()
                .map { $0.split(separator: "\t").map(String.init) }
        }
        let names = ["jason": language.text("Jason", "Джейсон"), "lucia": language.text("Lucia", "Лусия"),
                     "vendor": language.text("Vendor", "Продавец")]
        let column = language == .russian ? 0 : 1
        var cues = [Cue](), at = 1.0
        for (i, row) in try rows("Tests/Integration/Live/latency-lines.tsv").enumerated() {
            guard row.count == 4, let kind = Cue.Kind(rawValue: row[0]) else { throw Failure("Malformed line \(i + 2)") }
            // Start on a different video frame each time to cover every position within a sampling interval.
            let start = ((at + Double(i * 5 % 8) / 60) * 60).rounded() / 60
            let shown = kind == .brief ? 0.25 : (kind == .wrapped ? 2.6 : 1.4)
            cues.append(Cue(kind: kind, role: row[1], label: names[row[1]], text: row[2 + column], at: start, until: start + shown))
            at += kind == .wrapped ? 3.6 : 1.9
        }
        let exchange = try rows("Tools/voice-benchmark/scenes.tsv").filter { $0[0] == "junction" }
        let times = exchange.compactMap { Double($0[1]) }
        guard exchange.count == 8, times.count == 8 else { throw Failure("Unexpected fast exchange") }
        for (i, row) in exchange.enumerated() {
            let start = ((at + times[i]) * 60).rounded() / 60
            cues.append(Cue(kind: .fast, role: row[2], label: names[row[2]], text: row[3 + column], at: start,
                            until: i == 7 ? start + 1.4 : ((at + times[i + 1]) * 60).rounded() / 60))
        }
        return cues
    }

    /// Captions of recorded footage: start, end, kind, voice, name and text.
    private func footage(_ path: String?) throws -> [Cue] {
        guard let path else { throw Failure("Supply SUBTITLE_TEST_LATENCY_CUES for the footage") }
        return try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").dropFirst().map { line in
            let row = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard row.count == 6, let at = Double(row[0]), let until = Double(row[1]), let kind = Cue.Kind(rawValue: row[2]) else {
                throw Failure("Malformed caption: \(line)")
            }
            return Cue(kind: kind, role: row[3], label: row[4].isEmpty ? nil : row[4], text: row[5], at: at, until: until, voice: row[3])
        }
    }

    /// The engine is private to the app. Reach it through reflection instead of widening the app's interface.
    private func listen(to voice: SubtitleVoice, _ probe: SoundProbe) throws -> Double {
        guard let engine = Mirror(reflecting: voice).children.first(where: { $0.label == "engine" })?.value as? AVAudioEngine,
              let output = engine.outputNode.audioUnit else { throw Failure("The audio engine was not found") }
        engine.mainMixerNode.outputVolume = Self.mixerVolume
        guard AudioUnitSetParameter(output, kHALOutputParam_Volume, kAudioUnitScope_Global, 0, 0, 0) == noErr else {
            throw Failure("The output could not be silenced")
        }
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { probe.append($0, $1) }
        return engine.outputNode.presentationLatency
    }

    private struct SpeechEvent { let voice: String; let requested, pcm, scheduled: Double }

    /// The app's own SpeechTiming records, as seconds since the frame that confirmed the caption.
    private func speechEvents(since date: Date) throws -> [String: [SpeechEvent]] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let filter = NSPredicate(format: "subsystem == %@ AND category == %@", "local.subtitlesreader.reader", "SpeechTiming")
        var events = [String: [SpeechEvent]]()
        for entry in try store.getEntries(at: store.position(date: date), matching: filter) {
            guard let message = (entry as? OSLogEntryLog)?.composedMessage else { continue }
            let fields = Dictionary(message.split(separator: " ").compactMap { pair -> (String, String)? in
                let parts = pair.split(separator: "=", maxSplits: 1)
                return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
            }, uniquingKeysWith: { a, _ in a })
            guard let id = fields["occurrence"], let voice = fields["voice"] else { continue }
            let steps = ["capture_ms", "queue_ms", "first_pcm_ms", "schedule_ms"].compactMap { fields[$0].flatMap(Double.init) }
            guard steps.count == 4 else { continue }
            events[id, default: []].append(SpeechEvent(voice: voice, requested: (steps[0] + steps[1]) / 1000,
                                                       pcm: (steps[0] + steps[1] + steps[2]) / 1000, scheduled: steps.reduce(0, +) / 1000))
        }
        return events
    }

    private static func letters(_ text: String) -> [Character] {
        text.lowercased().replacingOccurrences(of: "ё", with: "е").filter { $0.isLetter || $0.isNumber }
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() { (diagonal, row[j + 1]) = (row[j + 1], min(row[j + 1] + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))) }
        }
        return row[b.count]
    }

    private func match(_ item: Confirmed, _ lines: [Line]) -> Int? {
        let heard = Self.letters(item.line.text)
        return lines.indices.filter { lines[$0].visible <= item.at && item.at < lines[$0].visible + 5 }
            .map { ($0, Double(Self.distance(heard, Self.letters(lines[$0].cue.text))) / Double(max(heard.count, Self.letters(lines[$0].cue.text).count, 1))) }
            .filter { $0.1 <= 0.4 }.min { $0.1 < $1.1 }?.0
    }

    private static func cpuSeconds() -> Double {
        func seconds(_ usage: rusage) -> Double {
            Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        var own = rusage()
        getrusage(RUSAGE_SELF, &own)
        return seconds(own)
    }

    /// Vision runs in a child process of its own.
    private static func helperSeconds() -> Double {
        var children = [pid_t](repeating: 0, count: 64), timebase = mach_timebase_info()
        let count = proc_listchildpids(getpid(), &children, Int32(children.count * MemoryLayout<pid_t>.size))
        mach_timebase_info(&timebase)
        return children.prefix(max(0, Int(count))).reduce(0) { total, child in
            var path = [CChar](repeating: 0, count: 4096), usage = rusage_info_v2()
            proc_pidpath(child, &path, UInt32(path.count))
            let read = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(child, RUSAGE_INFO_V2, $0) }
            }
            guard String(cString: path).hasSuffix("/ReaderOCR"), read == 0 else { return total }
            return total + Double(usage.ri_user_time + usage.ri_system_time) * Double(timebase.numer) / Double(timebase.denom) / 1e9
        }
    }

    private func report(_ lines: [Line], extra: [String], name: String, folder: URL, voices: [String], summary: String) throws {
        func ms(_ from: Double?, _ to: Double?) -> Double? { from.flatMap { a in to.map { ($0 - a) * 1000 } } }
        func cell(_ value: Double?) -> String { value.map { String(format: "%.1f", $0) } ?? "" }
        var csv = "line,kind,role,text,recognized,voice,starts,wait_for_frame_ms,recognition_ms,queue_ms,first_pcm_ms,schedule_ms,output_ms,total_ms\n"
        for (i, line) in lines.enumerated() {
            let steps = [ms(line.visible, line.captured), ms(line.captured, line.confirmed), ms(line.confirmed, line.requested),
                         ms(line.requested, line.pcm), ms(line.pcm, line.scheduled), ms(line.scheduled, line.audible), ms(line.visible, line.audible)]
            csv += (["\(i + 1)", line.cue.kind.rawValue, line.cue.role, "\"\(line.cue.text)\"", "\"\((line.text ?? "").replacingOccurrences(of: "\n", with: " "))\"",
                     line.voice ?? "", "\(line.starts)"] + steps.map(cell)).joined(separator: ",") + "\n"
        }
        try csv.write(to: folder.appending(path: name + ".csv"), atomically: true, encoding: .utf8)

        func percentiles(_ values: [Double]) -> String {
            let sorted = values.sorted()
            guard !sorted.isEmpty else { return "no data" }
            func rank(_ p: Double) -> Double { sorted[max(0, Int((p * Double(sorted.count)).rounded(.up)) - 1)] }
            return String(format: "median %6.1f   P95 %7.1f   max %7.1f", rank(0.5), rank(0.95), sorted.last!)
        }
        print("== \(name): \(lines.count) captions, first visible frame to audible voice, ms")
        let separate = lines.filter { $0.cue.kind != .fast }, fast = lines.filter { $0.cue.kind == .fast }
        for (title, group) in [("separate lines", separate), ("fast exchange", fast)] {
            print("  \(title), \(group.count):".padding(toLength: 30, withPad: " ", startingAt: 0) + percentiles(group.compactMap { ms($0.visible, $0.audible) }))
        }
        for (title, from, to) in [("wait for a frame", \Line.visible as PartialKeyPath<Line>, \Line.captured as PartialKeyPath<Line>), ("recognition", \Line.captured, \Line.confirmed),
                                  ("queue", \Line.confirmed, \Line.requested), ("first speech data", \Line.requested, \Line.pcm),
                                  ("scheduling", \Line.pcm, \Line.scheduled), ("audio graph", \Line.scheduled, \Line.audible)] {
            func time(_ line: Line, _ path: PartialKeyPath<Line>) -> Double? { line[keyPath: path] as? Double ?? (line[keyPath: path] as? Double?).flatMap { $0 } }
            print("    \(title):".padding(toLength: 30, withPad: " ", startingAt: 0) + percentiles(separate.compactMap { ms(time($0, from), time($0, to)) }))
        }
        func list(_ title: String, _ items: [String]) { print("  \(title): \(items.count)" + (items.isEmpty ? "" : "  " + items.joined(separator: " | "))) }
        list("not recognized", lines.filter { $0.confirmed == nil }.map(\.cue.caption))
        list("recognized but not spoken", lines.filter { $0.confirmed != nil && $0.starts == 0 }.map(\.cue.caption))
        list("spoken twice", lines.filter { $0.starts > 1 }.map(\.cue.caption))
        list("different text", lines.filter { line in line.text.map { Self.letters($0) != Self.letters(line.cue.text) } ?? false }.map { "\($0.cue.text) → \($0.text!)" })
        list("wrong voice", zip(lines, voices).filter { line, expected in line.voice.map { $0 != expected } ?? false }.map { "\($0.0.cue.caption) → \($0.0.voice!)" })
        list("extra lines", extra)
        print("  " + summary)
    }
}
