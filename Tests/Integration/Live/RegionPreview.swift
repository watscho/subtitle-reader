import AppKit
import ScreenCaptureKit
@testable import ReaderCore

@main
@MainActor
struct RegionPreviewLiveCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                           reason: "Test live capture of the fixture window")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        Task {
            do {
                for language in AppLanguage.allCases {
                    try await run(language)
                    try await run(language, stall: true)
                }
                exit(0)
            } catch {
                print("Live check failed", error)
                exit(1)
            }
        }
        app.run()
    }
    static func run(_ language: AppLanguage, stall: Bool = false) async throws {
        let suite = "RegionPreviewLive-" + UUID().uuidString
        let root = URL.temporaryDirectory.appending(path: suite)
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, bundledCatalogue: nil)
        reader.setInterfaceLanguage(language)
        if stall {
            reader.setReadingMode(.game)
            reader.setCaptureOptions(rule: .init(), remotePlay: true)
        }
        let window = NSWindow(contentRect: CGRect(x: 100, y: 150, width: 650, height: 270), styleMask: .borderless, backing: .buffered, defer: false)
        window.title = suite
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.backgroundColor = .black
        let words = [language.text("First subtitle", "Первая строка"), language.text("Second subtitle", "Вторая строка")]
        var captionLabels: [NSTextField] = []
        for (index, text) in words.enumerated() {
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: 32, weight: .bold)
            label.textColor = .white
            label.alignment = .center
            label.frame = CGRect(x: 40, y: index == 0 ? 170 : 65, width: 570, height: 50)
            captionLabels.append(label)
            window.contentView!.addSubview(label)
        }
        // Keep the window producing frames even while the picker covers it.
        let marker = NSTextField(labelWithString: "0")
        marker.frame = CGRect(x: 10, y: 4, width: 35, height: 22)
        marker.textColor = .white
        window.contentView!.addSubview(marker)
        func animate() -> Task<Void, Never> {
            Task { @MainActor in
                var count = 0
                while !Task.isCancelled {
                    marker.stringValue = String(count % 100)
                    window.display()
                    count += 1
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
        }
        var animation = animate()
        defer { animation.cancel() }
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let source = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw fail("fixture window unavailable")
        }
        reader.selectWindow(source)
        let deadline = ContinuousClock.now + .seconds(5)
        var selection: SelectionView?
        while selection == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            selection = NSApp.windows.compactMap { $0.contentView as? SelectionView }.first
        }
        guard let selection, let picker = selection.window,
              let display = window.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            throw fail("picker unavailable")
        }
        let area = WindowRegion.previewBounds(for: source.frame, on: CGDisplayBounds(display.uint32Value))
        func labels(_ view: NSView) -> [String] {
            view.subviews.flatMap { (($0 as? NSTextField).map { [$0.stringValue] } ?? []) + labels($0) }
        }
        func drag(_ rect: CGRect) {
            let end = CGPoint(x: rect.maxX, y: rect.maxY)
            for (type, point) in [(NSEvent.EventType.leftMouseDown, rect.origin), (.leftMouseDragged, end), (.leftMouseUp, end)] {
                let event = NSEvent.mouseEvent(with: type, location: selection.convert(point, to: nil), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: picker.windowNumber,
                                               context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                picker.sendEvent(event)
            }
        }
        for (i, text) in words.enumerated() {
            let rect = CGRect(x: area.minX + 15, y: area.minY + (i == 0 ? 35 : 140), width: 610, height: 85)
            drag(rect)
            // The picker ignores a drag until its first window frame arrives.
            if i == 0 {
                let ready = ContinuousClock.now + .seconds(5)
                let hint = language.text("Preview · Draw again or press Enter", "Предпросмотр · Выдели заново или нажми Enter")
                while !labels(selection).contains(hint) && ContinuousClock.now < ready {
                    try await Task.sleep(for: .milliseconds(100))
                    drag(rect)
                }
                guard labels(selection).contains(hint) else { throw fail("missing window frame") }
            }
            // Vision can compile its recognition model on the first request.
            let end = ContinuousClock.now + .seconds(90)
            while !labels(selection).contains(text) && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(100)) }
            guard labels(selection).contains(text) else {
                throw fail("Expected \(text), saw \(labels(selection))")
            }
        }
        // Change only the lettering at the same location, without redrawing the crop.
        let empty = language.text("No subtitles yet. Wait for a line or redraw the region.",
                                  "Субтитры пока не найдены. Дождись реплики или выдели область заново.")
        for (value, expected) in [("99V", empty), (words[1], words[1])] {
            captionLabels[1].stringValue = value
            window.display()
            let end = ContinuousClock.now + .seconds(10)
            while !labels(selection).contains(expected) && ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard labels(selection).contains(expected) else { throw fail("Plate-to-dialogue check: \(labels(selection))") }
        }
        if stall {
            // Commit the real picker and stall only its live OCR child. The fixture is
            // a separate Reader instance with its own defaults, library and window.
            func workerPIDs() throws -> [Int32] {
                let lookup = Process(), ids = Pipe()
                lookup.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
                lookup.arguments = ["-P", String(getpid()), "-x", "ReaderOCR"]
                lookup.standardOutput = ids
                try lookup.run()
                lookup.waitUntilExit()
                return String(decoding: ids.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
            }
            animation.cancel()
            captionLabels[1].stringValue = "99V"
            window.display()
            let idle = ContinuousClock.now + .seconds(5)
            while !labels(selection).contains(empty) && ContinuousClock.now < idle {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard labels(selection).contains(empty) else { throw fail("Preview did not finish the last frame") }
            let previewPIDs = try workerPIDs()
            reader.setVolume(0)
            if let voice = reader.availableSpeakers(for: language).first(where: { $0.backend == .macos }) {
                reader.setSpeaker(voice)
            }
            selection.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: picker.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
            defer { reader.stop(prepareForNextStart: false) }
            let ready = ContinuousClock.now + .seconds(60)
            while !reader.isRunning && ContinuousClock.now < ready { try await Task.sleep(for: .milliseconds(100)) }
            guard reader.isRunning else { throw fail("Live capture failed to start") }
            animation = animate()
            guard previewPIDs.count == 1, try workerPIDs() == previewPIDs else {
                throw fail("Idle preview worker was replaced on Enter")
            }
            print("PASS live capture reused the preview worker", language.rawValue)
            let profileID = reader.activeGame.id
            let store = try reader.dialogueStore(for: profileID)
            let text = language.text("Listen to this.", "Послушай это.")
            try store.record(sessionID: UUID(), occurrenceID: UUID(), date: Date(), rawText: text,
                             finalText: text, language: language, characterID: nil)
            let phrase = try store.catalog().first { $0.text == text }!
            let source = URL(fileURLWithPath: "Voice/qwen-reference.wav")
            try await reader.importAudio(from: source, for: phrase, replacing: nil, profileID: profileID)
            let original = try store.tracks(for: phrase)[0]
            try reader.playCachedAudio(original, profileID: profileID, phrase: phrase)
            precondition(reader.playingTrackKey == original.key)
            try await reader.importAudio(from: source, for: phrase, replacing: original, profileID: profileID)
            let replacement = try store.tracks(for: phrase)[0]
            precondition(reader.playingTrackKey == nil && replacement.key != original.key)
            try await reader.deleteCachedAudio(replacement, for: phrase, profileID: profileID)
            guard reader.isRunning, try store.tracks(for: phrase).isEmpty else { throw fail("Live track editing failed") }
            print("PASS live import, preview, replacement and deletion", language.rawValue)
            let pids = try workerPIDs()
            guard pids.count == 1, kill(pids[0], SIGSTOP) == 0 else {
                throw fail("Live recognition has no isolated worker to restart when Vision blocks")
            }
            defer { _ = kill(pids[0], SIGCONT) }
            let next = language.text("We are back home.", "Мы уже дома.")
            captionLabels[1].stringValue = next
            window.display()
            let limit = ContinuousClock.now + .seconds(35)
            while (!reader.subtitle.contains(next) || !reader.canReplaySubtitle) && ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard reader.isRunning, reader.subtitle.contains(next), reader.canReplaySubtitle,
                  kill(pids[0], 0) == -1 && errno == ESRCH else {
                throw fail("Capture or playback did not recover from stalled OCR: \(reader.subtitle), \(reader.status)")
            }
            print("PASS stalled OCR worker replaced, next live subtitle played", language.rawValue)
            for menu in ["R1", language.text("BLUE R1", "КРАСН R1")] {
                captionLabels[1].stringValue = menu
                window.display()
                try await Task.sleep(for: .milliseconds(800))
                guard reader.isRunning, !reader.subtitle.contains("R1") else {
                    throw fail("Menu entered dialogue: \(reader.subtitle)")
                }
            }
            print("PASS controller menu excluded", language.rawValue)
            // Keep the same crop and font. A changed name or short answer must
            // break the stable reading even while the window is still animated.
            let replies = language == .english
                ? ["Jason: Wait for me!", "Lucia: Wait for me!", "Lucia: Go!"]
                : ["Джейсон: Подожди меня!", "Лусия: Подожди меня!", "Лусия: Иди!"]
            for reply in replies {
                captionLabels[1].stringValue = reply
                window.display()
                let end = ContinuousClock.now + .seconds(10)
                while !reader.subtitle.contains(reply) && ContinuousClock.now < end {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard reader.subtitle.contains(reply) else { throw fail("Expected \(reply), saw \(reader.subtitle)") }
                try await Task.sleep(for: .milliseconds(550))
            }
            print("PASS stable caption, speaker change and short reply", language.rawValue)
            reader.stop(prepareForNextStart: false)
            let restart = language.text("The door is open.", "Дверь открыта.")
            captionLabels[1].stringValue = restart
            window.display()
            reader.startSelectedCapture()
            let restarted = ContinuousClock.now + .seconds(65)
            while (reader.isBusy || reader.isRunning) && !reader.subtitle.contains(restart) && ContinuousClock.now < restarted {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard reader.isRunning, reader.subtitle.contains(restart), try workerPIDs().count == 1 else {
                throw fail("Saved Remote Play capture did not restart: \(reader.status), \(reader.subtitle)")
            }
            print("PASS cold restart of saved Remote Play capture", language.rawValue)
            return
        }
        selection.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: picker.windowNumber, context: nil, characters: "\u{1b}",
                                                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        guard !picker.isVisible && !reader.isBusy && !reader.isPickingSource && !reader.isRunning && !reader.hasCaptureSelection else {
            throw fail("Escape failed")
        }
        print("PASS live window OCR, redraw and Escape", language.rawValue)
    }
    static func fail(_ reason: String) -> NSError { NSError(domain: "Preview", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
}
