import CoreGraphics
import Foundation

struct SavedRegion: Codable, Equatable {
    private static let preferenceKey = "subtitleCaptureRegion"

    let displayID: String
    let displaySize: CGSize
    let frame: CGRect

    func fits(displaySize currentSize: CGSize) -> Bool {
        displaySize == currentSize
            && frame.width >= 80
            && frame.height >= 25
            && CGRect(origin: .zero, size: currentSize).contains(frame)
    }

    static func load(from defaults: UserDefaults = .standard) -> SavedRegion? {
        guard let data = defaults.data(forKey: preferenceKey) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.preferenceKey)
    }
}
