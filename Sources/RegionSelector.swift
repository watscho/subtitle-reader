import AppKit
import CoreGraphics

@MainActor
final class RegionSelector {
    private var windows: [NSWindow] = []
    private weak var activeView: SelectionView?

    func show(language: AppLanguage, onRedraw: @escaping () -> Void,
              preview: @escaping (CGDirectDisplayID, CGRect) -> Void,
              completion: @escaping (CGDirectDisplayID, CGRect) -> Void, cancel: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let window = SelectionWindow(contentRect: screen.frame, styleMask: .borderless,
                                         backing: .buffered, defer: false)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isReleasedWhenClosed = false
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size), language: language)
            view.didBegin = { [weak self, weak view, weak window] in
                guard let self else { return }
                if self.activeView !== view { self.activeView?.clearSelection() }
                self.activeView = view
                window?.makeKey()
                onRedraw()
            }
            view.didDrawRegion = { region in preview(id.uint32Value, region) }
            view.didSelect = { [weak self] rect in
                self?.dismiss()
                completion(id.uint32Value, rect)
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
        if windows.isEmpty { cancel() }
        windows.first?.makeKey()
    }

    func showPreview(_ text: String) {
        activeView?.showPreview(text)
    }

    private func dismiss() {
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

    init(frame frameRect: NSRect, language: AppLanguage) {
        self.language = language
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

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.22).setFill()
        bounds.fill()
        if !region.isEmpty {
            NSColor.clear.setFill()
            region.fill(using: .copy)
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
        clearSelection()
        didBegin?()
        start = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        region = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                        width: abs(start.x - end.x), height: abs(start.y - end.y))
            .intersection(bounds).integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        start = nil
        guard region.width >= 80, region.height >= 25 else {
            clearSelection()
            return
        }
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
