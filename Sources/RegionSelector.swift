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
                 preview: { preview(id.uint32Value, $0) }, completion: { rect, _, _ in completion(id.uint32Value, rect) },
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

    func showWindow(_ window: SCWindow, initialRegion: WindowRegion? = nil, npcRegion: WindowRegion? = nil,
                    npcEnabled: Bool = false,
                    language: AppLanguage, onRedraw: @escaping () -> Void,
                    preview: @escaping (WindowRegion) -> Void,
                    completion: @escaping (WindowRegion, WindowRegion?, Bool) -> Void, cancel: @escaping () -> Void,
                    failure: @escaping (BilingualText) -> Void) {
        let displays = NSScreen.screens.compactMap { screen -> (NSScreen, CGRect)? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return (screen, CGDisplayBounds(id.uint32Value))
        }
        func overlap(_ display: CGRect) -> CGFloat {
            let part = display.intersection(window.frame)
            return part.isNull ? 0 : part.width * part.height
        }
        guard let (screen, display) = displays.max(by: { overlap($0.1) < overlap($1.1) }) else {
            cancel()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let frame = screen.frame
        let bounds = WindowRegion.previewBounds(for: window.frame, on: display)
        let initialNPC = npcRegion?.pixelRect(in: bounds).intersection(bounds)
        let view = SelectionView(frame: CGRect(origin: .zero, size: frame.size), language: language,
                                 windowBounds: bounds, npcRect: initialNPC, npcEnabled: npcEnabled)
        show(view, on: frame, onRedraw: onRedraw, preview: { [weak view] rect in
            guard let view, let region = WindowRegion(selection: rect, in: view.selectionBounds) else { return }
            preview(region)
        }, completion: { [weak view] rect, npcRect, enabled in
            guard let view, let region = WindowRegion(selection: rect, in: view.selectionBounds) else { cancel(); return }
            let nameRegion = npcRect.flatMap { WindowRegion(selection: $0, in: view.selectionBounds) }
            completion(region, nameRegion, enabled)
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
                      preview: @escaping (CGRect) -> Void, completion: @escaping (CGRect, CGRect?, Bool) -> Void,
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
        view.didSelect = { [weak self] rect, npcRect, enabled in
            self?.dismiss()
            completion(rect, npcRect, enabled)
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

final class SelectionView: NSView {
    var didBegin: (() -> Void)?
    var didDrawRegion: ((CGRect) -> Void)?
    var didSelect: ((CGRect, CGRect?, Bool) -> Void)?
    var didCancel: (() -> Void)?
    private var start: CGPoint?
    private var region = CGRect.zero
    private let language: AppLanguage
    private let previewEnvelope: CGRect?
    private var windowBounds: CGRect?
    private var cursorTracking: NSTrackingArea?
    private var npcRect: CGRect?
    private enum NPCDrag {
        case move(origin: CGPoint, start: CGPoint)
        case resize(anchor: CGPoint, offset: CGSize, left: Bool, top: Bool)
    }
    private var npcDrag: NPCDrag?
    private var image: NSImage?
    private let panel = NSVisualEffectView()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let preview = NSTextField(wrappingLabelWithString: "")
    private lazy var confirm = NSButton(title: language.text("Start reading", "Озвучивать"),
                                       target: self, action: #selector(confirmRegion))
    private lazy var npcToggle = NSButton(checkboxWithTitle: language.text("Use speaker name", "Учитывать имя собеседника"),
                                          target: self, action: #selector(toggleNPC))
    private var npcHelp: String {
        language.text("Frame the name of the character you’re talking to (beside L2 in GTA VI). A matching speaker plays at normal volume. Other automatic voices play in the background, except for the main GTA cast in GTA VI profiles. Muted characters stay silent.",
                      "Выдели имя собеседника (в GTA VI оно рядом с L2). Если имя совпадёт с именем в субтитрах, голос прозвучит на обычной громкости. Остальные голоса в режиме «Авто» уйдут на фон, кроме главных героев в профилях с настройкой GTA VI. Отключённые голоса останутся выключенными.")
    }
    private let helpText = NSTextField(wrappingLabelWithString: "")
    private lazy var panelTop = panel.topAnchor.constraint(equalTo: topAnchor, constant: 20)
    private lazy var panelBottom = panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -20)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame frameRect: NSRect, language: AppLanguage, windowBounds: CGRect? = nil,
         npcRect: CGRect? = nil, npcEnabled: Bool = false) {
        self.language = language
        self.previewEnvelope = windowBounds
        self.windowBounds = windowBounds
        self.npcRect = npcRect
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
        let buttons = NSStackView(views: [cancel])
        let content = NSStackView(views: [hint, preview])
        if npcRect != nil {
            let adjustment = NSTextField(wrappingLabelWithString: language.text(
                "Enable speaker matching to adjust the dashed box. Drag it over the name or drag a corner to resize.",
                "Включи распознавание собеседника, чтобы настроить пунктирную рамку. Перетащи её на имя или потяни за угол, чтобы изменить размер."))
            adjustment.font = .systemFont(ofSize: 13)
            adjustment.textColor = .secondaryLabelColor
            content.addArrangedSubview(adjustment)
            adjustment.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
            helpText.stringValue = npcHelp
            helpText.isHidden = true
            content.addArrangedSubview(helpText)
            helpText.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
            npcToggle.state = npcEnabled ? .on : .off
            buttons.addArrangedSubview(npcToggle)
            let info = NSButton(image: NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)!,
                                target: self, action: #selector(toggleHelp))
            info.isBordered = false
            info.toolTip = npcHelp
            info.setAccessibilityLabel(language.text("About speaker matching", "О распознавании собеседника"))
            buttons.addArrangedSubview(info)
        }
        buttons.addArrangedSubview(confirm)
        content.addArrangedSubview(buttons)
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
        if let old = windowBounds, let envelope = previewEnvelope, start == nil, npcDrag == nil {
            let fit = WindowRegion.previewImageBounds(size: CGSize(width: frame.width, height: frame.height), in: envelope)
            if abs(old.width - fit.width) > 2 || abs(old.height - fit.height) > 2 {
                let selection = WindowRegion(selection: region, in: old)
                let name = npcRect.flatMap { WindowRegion(selection: $0, in: old) }
                windowBounds = fit
                npcRect = name?.projectedRect(in: fit).intersection(fit)
                if let selection {
                    region = selection.projectedRect(in: fit).intersection(fit)
                    didBegin?()
                    if region.width >= minimumSize.width, region.height >= minimumSize.height { displaySelection() }
                    else { clearSelection() }
                }
            }
        }
        image = NSImage(cgImage: frame, size: selectionBounds.size)
        needsDisplay = true
    }

    var selectionBounds: CGRect { windowBounds ?? bounds }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let cursorTracking { removeTrackingArea(cursorTracking) }
        let tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .cursorUpdate, .mouseMoved],
                                      owner: self)
        addTrackingArea(tracking)
        cursorTracking = tracking
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(for: event) }
    override func mouseMoved(with event: NSEvent) { updateCursor(for: event) }

    private func updateCursor(for event: NSEvent) {
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    func cursor(at point: CGPoint) -> NSCursor {
        if case .move = npcDrag { return .closedHand }
        if case let .resize(_, _, left, top) = npcDrag { return resizeCursor(left: left, top: top) }
        if start != nil { return .crosshair }
        guard selectionBounds.contains(point), !panel.frame.contains(point), windowBounds == nil || image != nil else { return .arrow }
        if let npcRect, npcToggle.state == .on {
            if let corner = corners(of: npcRect).first(where: { handle(at: $0).contains(point) }) {
                return resizeCursor(left: corner.x == npcRect.minX, top: corner.y == npcRect.minY)
            }
            if npcRect.contains(point) { return .openHand }
        }
        return .crosshair
    }

    private func resizeCursor(left: Bool, top: Bool) -> NSCursor {
        let position: NSCursor.FrameResizePosition = top ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight)
        return .frameResize(position: position, directions: .all)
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
        if let npcRect {
            let color = NSColor.systemTeal.withAlphaComponent(npcToggle.state == .on ? 1 : 0.65)
            color.setStroke()
            color.setFill()
            let border = NSBezierPath(rect: npcRect)
            border.setLineDash([6, 4], count: 2, phase: 0)
            border.lineWidth = 2
            border.stroke()
            if npcToggle.state == .on {
                for corner in corners(of: npcRect) {
                    NSBezierPath(rect: CGRect(x: corner.x - 2, y: corner.y - 2, width: 4, height: 4)).fill()
                }
            }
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
        didSelect?(region, npcRect, npcRect != nil && npcToggle.state == .on)
    }

    @objc private func toggleNPC() {
        needsDisplay = true
    }

    @objc private func toggleHelp() {
        helpText.isHidden.toggle()
    }

    private func corners(of rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
    }

    private func handle(at corner: CGPoint) -> CGRect {
        CGRect(x: corner.x - 6, y: corner.y - 6, width: 12, height: 12)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard selectionBounds.contains(point), windowBounds == nil || image != nil else { return }
        if let rect = npcRect, npcToggle.state == .on {
            if let corner = corners(of: rect).first(where: { handle(at: $0).contains(point) }) {
                let left = corner.x == rect.minX, top = corner.y == rect.minY
                let anchor = CGPoint(x: left ? rect.maxX : rect.minX, y: top ? rect.maxY : rect.minY)
                let offset = CGSize(width: corner.x - point.x, height: corner.y - point.y)
                npcDrag = .resize(anchor: anchor, offset: offset, left: left, top: top)
                updateCursor(for: event)
                return
            }
            if rect.contains(point) {
                npcDrag = .move(origin: rect.origin, start: point)
                updateCursor(for: event)
                return
            }
        }
        clearSelection()
        didBegin?()
        start = point
    }

    override func mouseDragged(with event: NSEvent) {
        updateCursor(for: event)
        let end = convert(event.locationInWindow, from: nil)
        if let npcDrag, let rect = npcRect {
            let area = selectionBounds
            switch npcDrag {
            case let .move(origin, start):
                let x = min(max(origin.x + end.x - start.x, area.minX), area.maxX - rect.width)
                let y = min(max(origin.y + end.y - start.y, area.minY), area.maxY - rect.height)
                npcRect = CGRect(origin: CGPoint(x: x, y: y), size: rect.size)
            case let .resize(anchor, offset, left, top):
                let corner = CGPoint(x: end.x + offset.width, y: end.y + offset.height)
                let x = left ? max(area.minX, min(corner.x, anchor.x - 12)) : min(area.maxX, max(corner.x, anchor.x + 12))
                let y = top ? max(area.minY, min(corner.y, anchor.y - 6)) : min(area.maxY, max(corner.y, anchor.y + 6))
                npcRect = CGRect(x: min(anchor.x, x), y: min(anchor.y, y),
                                 width: abs(anchor.x - x), height: abs(anchor.y - y))
            }
            needsDisplay = true
            return
        }
        guard let start else { return }
        region = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                        width: abs(start.x - end.x), height: abs(start.y - end.y))
            .integral.intersection(selectionBounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if npcDrag != nil {
            mouseDragged(with: event)
            npcDrag = nil
            updateCursor(for: event)
            return
        }
        guard start != nil else { return }
        mouseDragged(with: event)
        start = nil
        updateCursor(for: event)
        guard region.width >= minimumSize.width, region.height >= minimumSize.height else {
            clearSelection()
            return
        }
        displaySelection()
    }

    private var minimumSize: CGSize {
        return windowBounds == nil ? CGSize(width: 80, height: 25) : CGSize(width: 32, height: 12)
    }

    func restoreSelection(_ rect: CGRect) {
        guard rect.width >= minimumSize.width, rect.height >= minimumSize.height else { return }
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
