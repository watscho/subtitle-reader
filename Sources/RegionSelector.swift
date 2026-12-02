import AppKit
import CoreGraphics
import ScreenCaptureKit

@MainActor
final class RegionSelector {
    private var windows: [NSWindow] = []
    private weak var activeView: SelectionView?
    private var windowPreview: (stream: SCStream, output: WindowPreview)?

    func show(initialRegion: SavedRegion? = nil, language: AppLanguage, onRedraw: @escaping () -> Void,
              preview: @escaping (CGDirectDisplayID, CGRect) -> Void,
              completion: @escaping (CGDirectDisplayID, CGRect) -> Void, cancel: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size), language: language)
            show(view, on: screen.frame, onRedraw: onRedraw,
                 preview: { preview(id.uint32Value, $0) }, completion: { completion(id.uint32Value, $0) },
                 cancel: cancel)
            if let initialRegion, initialRegion.displayID == CaptureSource.displayID(id.uint32Value)
                || NSScreen.screens.count == 1, initialRegion.fits(displaySize: initialRegion.displaySize) {
                let scale = CGAffineTransform(scaleX: screen.frame.width / initialRegion.displaySize.width,
                                              y: screen.frame.height / initialRegion.displaySize.height)
                let rect = initialRegion.frame.applying(scale).integral.intersection(view.bounds)
                if rect.width >= 80, rect.height >= 25 { view.restoreSelection(rect) }
            }
        }
        if windows.isEmpty { cancel() }
        (activeView?.window ?? windows.first)?.makeKey()
    }

    func showWindow(_ window: SCWindow, initialRegion: WindowRegion? = nil, language: AppLanguage, onRedraw: @escaping () -> Void,
                    preview: @escaping (WindowRegion) -> Void,
                    completion: @escaping (WindowRegion) -> Void, cancel: @escaping () -> Void,
                    failure: @escaping (BilingualText) -> Void) {
        let displays = NSScreen.screens.compactMap { screen -> (NSScreen, CGRect)? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (screen, CGDisplayBounds(id.uint32Value))
        }
        func overlap(_ display: CGRect) -> CGFloat {
            let part = display.intersection(window.frame)
            return part.width * part.height
        }
        guard let (screen, display) = displays.max(by: { overlap($0.1) < overlap($1.1) }) else {
            cancel()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let frame = screen.frame
        let bounds = WindowRegion.previewBounds(for: window.frame, on: display)
        let view = SelectionView(frame: CGRect(origin: .zero, size: frame.size), language: language, windowBounds: bounds)
        show(view, on: frame, onRedraw: onRedraw, preview: { rect in
            guard let region = WindowRegion(selection: rect, in: bounds) else { return }
            preview(region)
        }, completion: { rect in
            guard let region = WindowRegion(selection: rect, in: bounds) else { cancel(); return }
            completion(region)
        }, cancel: cancel)
        windows.last?.makeKey()
        if let initialRegion {
            let rect = initialRegion.pixelRect(in: bounds).intersection(bounds)
            view.restoreSelection(rect)
        }

        let fail: @MainActor (BilingualText) -> Void = { [weak self, weak view] message in
            guard let self, let view, self.windows.contains(where: { $0.contentView === view }) else { return }
            self.dismiss()
            failure(message)
        }
        let output = WindowPreview(onImage: { [weak view] image in
            Task { @MainActor in view?.showWindowFrame(image) }
        }, onFailure: { message in
            Task { @MainActor in fail(message) }
        })
        let source = CaptureSource.window(window)
        let stream = SCStream(filter: source.filter, configuration: source.configuration, delegate: output)
        windowPreview = (stream, output)
        Task {
            do {
                try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
                try await stream.startCapture()
                if windowPreview?.stream !== stream { try? await stream.stopCapture() }
            } catch {
                fail(BilingualText("Couldn't preview the window. \(error.localizedDescription)",
                                   "Не удалось показать окно. \(error.localizedDescription)"))
            }
        }
    }

    func showPreview(_ text: String) {
        activeView?.showPreview(text)
    }

    private func show(_ view: SelectionView, on frame: CGRect, onRedraw: @escaping () -> Void,
                      preview: @escaping (CGRect) -> Void, completion: @escaping (CGRect) -> Void,
                      cancel: @escaping () -> Void) {
        let window = SelectionWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        view.didBegin = { [weak self, weak view, weak window] in
            guard let self else { return }
            if self.activeView !== view { self.activeView?.clearSelection() }
            self.activeView = view
            window?.makeKey()
            onRedraw()
        }
        view.didDrawRegion = preview
        view.didSelect = { [weak self] rect in
            self?.dismiss()
            completion(rect)
        }
        view.didCancel = { [weak self] in
            self?.dismiss()
            cancel()
        }
        window.contentView = view
        window.makeFirstResponder(view)
        windows.append(window)
        window.orderFrontRegardless()
    }

    private func dismiss() {
        if let session = windowPreview {
            windowPreview = nil
            Task { try? await session.stream.stopCapture() }
        }
        activeView = nil
        windows.forEach { $0.close() }
        windows.removeAll()
    }
}

private final class SelectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    var didBegin: (() -> Void)?
    var didDrawRegion: ((CGRect) -> Void)?
    var didSelect: ((CGRect) -> Void)?
    var didCancel: (() -> Void)?
    private var start: CGPoint?
    private var region = CGRect.zero
    private let language: AppLanguage
    private let windowBounds: CGRect?
    private var image: NSImage?
    private let panel = NSVisualEffectView()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let preview = NSTextField(wrappingLabelWithString: "")
    private lazy var confirm = NSButton(title: language.text("Start reading", "Озвучивать"),
                                       target: self, action: #selector(confirmRegion))
    private lazy var panelTop = panel.topAnchor.constraint(equalTo: topAnchor, constant: 20)
    private lazy var panelBottom = panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -20)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame frameRect: NSRect, language: AppLanguage, windowBounds: CGRect? = nil) {
        self.language = language
        self.windowBounds = windowBounds
        super.init(frame: frameRect)
        panel.material = .hudWindow
        panel.state = .active
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.wantsLayer = true
        panel.layer?.cornerRadius = 12
        panel.layer?.masksToBounds = true
        hint.font = .systemFont(ofSize: 14, weight: .semibold)
        preview.font = .systemFont(ofSize: 16)
        preview.maximumNumberOfLines = 5
        preview.lineBreakMode = .byTruncatingTail

        let cancel = NSButton(title: language.text("Cancel", "Отмена"), target: self, action: #selector(cancelSelection))
        cancel.keyEquivalent = "\u{1b}"
        confirm.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, confirm])
        let content = NSStackView(views: [hint, preview, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        addSubview(panel)
        panel.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        panel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            panel.widthAnchor.constraint(equalToConstant: min(580, frameRect.width - 32)),
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panelTop,
            content.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: panel.topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12),
            hint.widthAnchor.constraint(equalTo: content.widthAnchor),
            preview.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        clearSelection()
    }

    required init?(coder: NSCoder) { nil }

    func clearSelection() {
        region = .zero
        hint.stringValue = language.text("Draw a box around the subtitles.", "Обведи полосу субтитров мышью.")
        preview.isHidden = true
        confirm.isEnabled = false
        needsDisplay = true
    }

    func showPreview(_ text: String) {
        preview.stringValue = text
    }

    func showWindowFrame(_ frame: CGImage) {
        image = NSImage(cgImage: frame, size: selectionBounds.size)
        needsDisplay = true
    }

    private var selectionBounds: CGRect { windowBounds ?? bounds }

    override func resetCursorRects() {
        addCursorRect(selectionBounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(windowBounds == nil ? 0.22 : 1).setFill()
        bounds.fill(using: .copy)
        if windowBounds == nil && !region.isEmpty {
            NSColor.clear.setFill()
            region.fill(using: .copy)
        }
        if let image {
            let area = selectionBounds
            image.draw(in: area, from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: nil)
            NSColor.black.withAlphaComponent(0.22).setFill()
            let mask = NSBezierPath(rect: area)
            mask.windingRule = .evenOdd
            if !region.isEmpty { mask.appendRect(region) }
            mask.fill()
        }
        if !region.isEmpty {
            NSColor.systemYellow.setStroke()
            let border = NSBezierPath(rect: region)
            border.lineWidth = 2
            border.stroke()
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelSelection() }
        else if event.keyCode == 36 || event.keyCode == 76 { confirmRegion() }
        else { super.keyDown(with: event) }
    }

    @objc private func cancelSelection() { didCancel?() }

    @objc private func confirmRegion() {
        guard confirm.isEnabled else { return }
        didSelect?(region)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard selectionBounds.contains(point), windowBounds == nil || image != nil else { return }
        clearSelection()
        didBegin?()
        start = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        region = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                        width: abs(start.x - end.x), height: abs(start.y - end.y))
            .integral.intersection(selectionBounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        mouseDragged(with: event)
        start = nil
        let minimum = windowBounds == nil ? CGSize(width: 80, height: 25) : CGSize(width: 32, height: 12)
        guard region.width >= minimum.width, region.height >= minimum.height else {
            clearSelection()
            return
        }
        displaySelection()
    }

    func restoreSelection(_ rect: CGRect) {
        guard rect.width >= 32, rect.height >= 12 else { return }
        region = rect
        didBegin?()
        displaySelection()
    }

    private func displaySelection() {
        needsDisplay = true
        hint.stringValue = language.text("Preview · Draw again or press Enter", "Предпросмотр · Выдели заново или нажми Enter")
        preview.stringValue = language.text("Recognizing subtitles…", "Распознаю субтитры…")
        preview.isHidden = false
        confirm.isEnabled = true
        let placeBelow = region.minY < 190 && region.midY < bounds.midY
        if panelTop.isActive == placeBelow {
            let previous = placeBelow ? panelTop : panelBottom
            let next = placeBelow ? panelBottom : panelTop
            previous.isActive = false
            next.isActive = true
        }
        didDrawRegion?(region)
    }
}
