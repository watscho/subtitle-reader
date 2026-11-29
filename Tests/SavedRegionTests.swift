import CoreGraphics
import Foundation

@main
struct SavedRegionTests {
    private struct LegacyRegion: Encodable {
        let displayID: String
        let displaySize: CGSize
        let frame: CGRect
        let mirrored: Bool
    }

    static func main() throws {
        let suite = "local.subtitlesreader.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let size = CGSize(width: 1440, height: 900)
        let frame = CGRect(x: 250, y: 710, width: 920, height: 130)
        let region = SavedRegion(displayID: "display", displaySize: size, frame: frame)
        precondition(SavedRegion.load(from: defaults) == nil)
        let legacy = LegacyRegion(displayID: "display", displaySize: size, frame: frame, mirrored: true)
        defaults.set(try JSONEncoder().encode(legacy), forKey: "subtitleCaptureRegion")
        precondition(SavedRegion.load(from: defaults) == region)
        region.save(to: defaults)
        precondition(SavedRegion.load(from: UserDefaults(suiteName: suite)!) == region)
        precondition(region.fits(displaySize: size))
        precondition(!region.fits(displaySize: CGSize(width: 1680, height: 1050)))
        let clipped = SavedRegion(displayID: "display", displaySize: size,
                                  frame: CGRect(x: 250, y: 850, width: 920, height: 130))
        precondition(!clipped.fits(displaySize: size))
        print("Saved region persists and rejects incompatible display sizes and out-of-bounds selections.")
    }
}
