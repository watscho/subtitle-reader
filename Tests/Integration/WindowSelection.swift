import AppKit
@testable import ReaderCore

@main
struct WindowSelectionCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            for language in AppLanguage.allCases {
                await check(language, enableFocus: false)
                await check(language, enableFocus: true)
            }
            print("PASS window selector gestures, Enter, Escape and late OCR delivery in English and Russian")
            exit(EXIT_SUCCESS)
        }
        app.run()
        exit(EXIT_FAILURE)
    }

    @MainActor private static func check(_ language: AppLanguage, enableFocus: Bool) async {
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        let content = CGRect(x: 40, y: 20, width: 820, height: 550)
        let subtitles = CGRect(x: 225, y: 385, width: 440, height: 44)
        let name = CGRect(x: 610, y: 485, width: 120, height: 28)
        let view = SelectionView(frame: bounds, language: language, windowBounds: content, npcRect: name)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        window.makeFirstResponder(view)
        let image = CGContext(data: nil, width: 82, height: 55, bitsPerComponent: 8, bytesPerRow: 328,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        view.showWindowFrame(image.makeImage()!)
        precondition(view.cursor(at: CGPoint(x: 5, y: 300)) == .arrow)
        precondition(view.cursor(at: CGPoint(x: 400, y: 375)) == .crosshair)
        var previews: [CGRect] = []
        var redraws = 0
        var selected: (CGRect, CGRect?, Bool)?
        var cancelled = false
        let coordinator = RegionPreviewCoordinator()
        var streams: [DelayedPreview] = []
        var starts: [Task<Void, Never>] = []
        view.didBegin = { coordinator.stop(); redraws += 1 }
        view.didDrawRegion = { rect in
            previews.append(rect)
            starts.append(coordinator.start(makeStream: { deliver in
                let stream = DelayedPreview(deliver)
                streams.append(stream)
                return stream
            }, display: { view.showPreview($0.localized(in: language)) }))
        }
        view.didSelect = { selected = ($0, $1, $2); coordinator.stop() }
        view.didCancel = { cancelled = true; coordinator.stop() }

        @MainActor func drag(_ start: CGPoint, _ end: CGPoint) {
            for (type, point) in [(NSEvent.EventType.leftMouseDown, start), (.leftMouseDragged, end), (.leftMouseUp, end)] {
                let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
            }
        }
        @MainActor func waitForStream(_ ready: () -> Bool, line: UInt = #line) async {
            let deadline = ContinuousClock.now + .seconds(5)
            while !ready() {
                precondition(ContinuousClock.now < deadline, "Preview stream timed out", line: line)
                await Task.yield()
            }
        }
        @MainActor func descendants(_ parent: NSView) -> [NSView] {
            parent.subviews.flatMap { [$0] + descendants($0) }
        }
        @MainActor func press(_ code: UInt16, _ characters: String) {
            view.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        }

        view.layoutSubtreeIfNeeded()
        let title = language.text("Use speaker name", "Учитывать имя собеседника")
        let controls = descendants(view)
        guard let toggle = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }),
              let info = controls.compactMap({ $0 as? NSButton }).first(where: { $0.toolTip?.contains("GTA VI") == true && $0 !== toggle })
        else { fatalError("Window preview must offer the speaker checkbox and its explanation") }
        precondition(toggle.state == .off)
        let help = info.toolTip!
        precondition(help.contains(language.text("name", "имя")) && help.contains("L2"))
        info.performClick(nil)
        precondition(controls.compactMap { $0 as? NSTextField }.contains { !$0.isHiddenOrHasHiddenAncestor && $0.stringValue == help })
        info.performClick(nil)
        if enableFocus { toggle.performClick(nil) }
        view.layoutSubtreeIfNeeded()
        drag(subtitles.origin, CGPoint(x: 665, y: 429))
        // Hold the first stream inside start, exactly where ScreenCaptureKit can return late.
        await waitForStream { streams.first?.resumeStart != nil }
        let first = streams[0]
        first.deliver(.success("First subtitle"))
        let label = controls.compactMap { $0 as? NSTextField }.first { $0.stringValue == "First subtitle" }!
        if enableFocus {
            // Moving and resizing the name must leave the recognized subtitle preview intact.
            drag(CGPoint(x: 670, y: 499), CGPoint(x: 715, y: 523))
            drag(CGPoint(x: 775, y: 537), CGPoint(x: 890, y: 590))
            // Clicking within the corner handle without dragging must preserve the frame.
            drag(CGPoint(x: 658, y: 512), CGPoint(x: 658, y: 512))
            precondition(previews == [subtitles] && redraws == 1)
            press(36, "\r")
            let adjusted = CGRect(x: 655, y: 509, width: 205, height: 61)
            precondition(selected?.0 == subtitles && selected?.1 == adjusted && selected?.2 == true)
            toggle.performClick(nil)
            press(36, "\r")
            precondition(selected?.1 == adjusted && selected?.2 == false)
        } else {
            // An inactive outline must allow a subtitle selection starting inside it.
            drag(CGPoint(x: 670, y: 499), CGPoint(x: 715, y: 523))
            let replacement = CGRect(x: 670, y: 499, width: 45, height: 24)
            precondition(previews == [subtitles, replacement] && redraws == 2)
            await waitForStream { streams.count == 2 && streams[1].resumeStart != nil }
            let second = streams[1]
            second.resumeStart?.resume()
            await starts[1].value
            second.deliver(.success("Second subtitle"))
            first.deliver(.success("Stale OCR"))
            first.deliver(.failure(BilingualText("Stale failure", "Устаревшая ошибка")))
            precondition(label.stringValue == "Second subtitle")
            first.resumeStart?.resume()
            await starts[0].value
            precondition(first.stops == 1 && second.stops == 0)
            press(36, "\r")
            precondition(selected?.0 == replacement && selected?.1 == name && selected?.2 == false)
        }
        // Escape while a new preview is still starting.
        drag(subtitles.origin, CGPoint(x: 665, y: 429))
        let pending = starts.last!
        await waitForStream { streams.count == starts.count && streams.last?.resumeStart != nil }
        let last = streams.last!
        last.deliver(.success("Before Escape"))
        selected = nil
        press(53, "\u{1b}")
        precondition(cancelled && selected == nil)
        last.deliver(.success("After Escape"))
        last.deliver(.failure(BilingualText("Late failure", "Поздняя ошибка")))
        last.resumeStart?.resume()
        await pending.value
        precondition(last.stops == 1 && label.stringValue == "Before Escape")
        if enableFocus {
            first.resumeStart?.resume()
            await starts[0].value
            precondition(first.stops == 1)
        }

        let restored = SelectionView(frame: bounds, language: language, windowBounds: content,
                                     npcRect: name, npcEnabled: true)
        let savedToggle = descendants(restored).compactMap { $0 as? NSButton }.first { $0.title == title }
        precondition(savedToggle?.state == .on)
        restored.restoreSelection(subtitles)
        var confirmed = false
        restored.didSelect = { confirmed = $0 == subtitles && $1 == name && $2 }
        descendants(restored).compactMap { $0 as? NSButton }
            .first { $0.title == language.text("Start reading", "Озвучивать") }?.performClick(nil)
        precondition(confirmed)

        for boundsOrDisplay in [content, nil] as [CGRect?] {
            let ordinary = SelectionView(frame: bounds, language: language, windowBounds: boundsOrDisplay)
            precondition(!descendants(ordinary).compactMap { $0 as? NSButton }.contains { $0.title == title })
        }
    }
}

@MainActor
private final class DelayedPreview: RegionPreviewStream {
    let deliver: RegionPreviewCoordinator.Delivery
    var resumeStart: CheckedContinuation<Void, Never>?
    private(set) var stops = 0

    init(_ deliver: @escaping RegionPreviewCoordinator.Delivery) { self.deliver = deliver }
    func start() async throws { await withCheckedContinuation { resumeStart = $0 } }
    func stop() async { stops += 1 }
}
