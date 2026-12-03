import AppKit
import ScreenCaptureKit
@testable import ReaderCore

@main
@MainActor
struct RegionPreviewLiveCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            do {
                for language in AppLanguage.allCases { try await run(language) }
                exit(0)
            } catch {
                print("Live check failed", error)
                exit(1)
            }
        }
        app.run()
    }
    static func run(_ language: AppLanguage) async throws {
        let suite = "RegionPreviewLive-" + UUID().uuidString
        let root = URL.temporaryDirectory.appending(path: suite)
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, bundledCatalogue: nil)
        reader.setInterfaceLanguage(language)
        let window = NSWindow(contentRect: CGRect(x: 100, y: 150, width: 650, height: 270), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.backgroundColor = .black
        let words = [language.text("First subtitle", "Первая строка"), language.text("Second subtitle", "Вторая строка")]
        for (index, text) in words.enumerated() {
            let label = NSTextField(labelWithString: text)
            label.font = .systemFont(ofSize: 32, weight: .bold)
            label.textColor = .white
            label.alignment = .center
            label.frame = CGRect(x: 40, y: index == 0 ? 170 : 65, width: 570, height: 50)
            window.contentView!.addSubview(label)
        }
        // Keep the window producing frames even while the picker covers it.
        let marker = NSTextField(labelWithString: "0")
        marker.frame = CGRect(x: 10, y: 4, width: 35, height: 22)
        marker.textColor = .white
        window.contentView!.addSubview(marker)
        let animation = Task { @MainActor in
            var count = 0
            while !Task.isCancelled {
                marker.stringValue = String(count % 100)
                window.display()
                count += 1
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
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
