import AppKit
@testable import ReaderCore

@main
struct WindowSelectionCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        for language in AppLanguage.allCases {
            check(language, enableFocus: false)
            check(language, enableFocus: true)
        }
        print("PASS Window selector gestures, localized controls, Enter and Escape in English and Russian")
    }

    @MainActor private static func check(_ language: AppLanguage, enableFocus: Bool) {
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
        let image = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        view.showWindowFrame(image.makeImage()!)
        var previews: [CGRect] = []
        var redraws = 0
        var selected: (CGRect, CGRect?, Bool)?
        var cancelled = false
        view.didBegin = { redraws += 1 }
        view.didDrawRegion = { previews.append($0) }
        view.didSelect = { selected = ($0, $1, $2) }
        view.didCancel = { cancelled = true }

        @MainActor func drag(_ start: CGPoint, _ end: CGPoint) {
            for (type, point) in [(NSEvent.EventType.leftMouseDown, start), (.leftMouseDragged, end), (.leftMouseUp, end)] {
                let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                window.sendEvent(event)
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
        let controls = descendants(view)
        guard let toggle = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title.contains("L2") }),
              let info = controls.compactMap({ $0 as? NSButton }).first(where: { $0.toolTip?.contains("GTA VI") == true && $0 !== toggle })
        else { fatalError("Window preview must offer the L2 checkbox and its explanation") }
        precondition(toggle.state == .off)
        let help = info.toolTip!
        precondition(help.contains(language.text("name", "имя")) && help.contains("L2"))
        info.performClick(nil)
        precondition(controls.compactMap { $0 as? NSTextField }.contains { !$0.isHiddenOrHasHiddenAncestor && $0.stringValue == help })
        info.performClick(nil)
        if enableFocus { toggle.performClick(nil) }
        view.layoutSubtreeIfNeeded()
        drag(subtitles.origin, CGPoint(x: 665, y: 429))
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
            press(36, "\r")
            precondition(selected?.0 == replacement && selected?.1 == name && selected?.2 == false)
        }
        selected = nil
        press(53, "\u{1b}")
        precondition(cancelled && selected == nil)

        for boundsOrDisplay in [content, nil] as [CGRect?] {
            let ordinary = SelectionView(frame: bounds, language: language, windowBounds: boundsOrDisplay)
            precondition(!descendants(ordinary).compactMap { $0 as? NSButton }.contains { $0.title.contains("L2") })
        }
    }
}
