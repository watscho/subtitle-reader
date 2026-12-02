import CoreMedia
import ScreenCaptureKit

struct CaptureSource {
    private static let windowBackground = CGColor(gray: 0, alpha: 1)

    let filter: SCContentFilter
    let configuration: SCStreamConfiguration
    let windowRegion: WindowRegion?

    var subtitleSize: CGSize {
        Self.subtitleSize(surface: CGSize(width: configuration.width, height: configuration.height), region: windowRegion)
    }

    static func subtitleSize(surface: CGSize, region: WindowRegion?) -> CGSize {
        let bounds = CGRect(origin: .zero, size: surface)
        return region.map { $0.pixelRect(in: bounds).intersection(bounds).size } ?? surface
    }

    static func display(region: CGRect, expectedSize: CGSize? = nil,
                        matching matches: (SCDisplay) -> Bool) async throws -> (SavedRegion, Self) {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: matches) else {
            throw BilingualText("The display is unavailable. Choose the region again.",
                                "Экран недоступен. Выбери область заново.")
        }
        let excluded = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let displaySize = filter.contentRect.size
        let selection = SavedRegion(displayID: displayID(display.displayID),
                                    displaySize: expectedSize ?? displaySize, frame: region)
        guard selection.fits(displaySize: displaySize) else {
            throw BilingualText("The display size changed. Choose the region again.",
                                "Размер экрана изменился. Выбери область заново.")
        }
        let configuration = configuration(size: region.size, scale: filter.pointPixelScale)
        configuration.sourceRect = region
        return (selection, Self(filter: filter, configuration: configuration, windowRegion: nil))
    }

    static func window(_ window: SCWindow, region: WindowRegion? = nil) -> Self {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = configuration(size: filter.contentRect.size, scale: filter.pointPixelScale)
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = false
        configuration.backgroundColor = windowBackground
        return Self(filter: filter, configuration: configuration, windowRegion: region)
    }

    static func availableWindows() async throws -> [SCWindow] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let process = ProcessInfo.processInfo.processIdentifier
        return content.windows.filter { window in
            guard let owner = window.owningApplication else { return false }
            return owner.processID != process && window.windowLayer == 0
                && window.frame.width >= 80 && window.frame.height >= 25
        }
    }

    static func resolve(_ saved: SavedGameWindow) async throws -> SCWindow {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let matches = content.windows.filter {
            $0.windowLayer == 0 && saved.matches(bundle: $0.owningApplication?.bundleIdentifier, title: $0.title)
        }
        // Remote Play keeps hidden windows with the same title as the live game.
        let visible = matches.filter(\.isOnScreen)
        let compatible = (visible.isEmpty ? matches : visible).filter { saved.fits($0.frame.size) }
        guard compatible.count == 1, let window = compatible.first else {
            throw BilingualText("Choose the game window again to confirm the subtitle region.",
                                "Выбери игровое окно заново и проверь область субтитров.")
        }
        return window
    }

    static func currentWindow(matching window: SCWindow) async throws -> SCWindow {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let current = content.windows.first(where: {
            $0.windowID == window.windowID && $0.owningApplication?.processID == window.owningApplication?.processID
        }) else {
            throw BilingualText("This window is unavailable. Choose a window again.",
                                "Это окно недоступно. Выбери окно заново.")
        }
        return current
    }

    static func displayID(_ id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return String(id) }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private static func configuration(size: CGSize, scale: Float) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let pixels = pixelSize(size, scale: CGFloat(scale))
        configuration.width = Int(pixels.width)
        configuration.height = Int(pixels.height)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return configuration
    }

    static func pixelSize(_ points: CGSize, scale: CGFloat) -> CGSize {
        let scale = min(max(scale, 1), 2)
        return CGSize(width: max(2, Int(points.width * scale) / 2 * 2),
                      height: max(2, Int(points.height * scale) / 2 * 2))
    }
}
