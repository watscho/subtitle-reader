import CoreGraphics
import CoreVideo
import ScreenCaptureKit

@main
struct WindowRegionTests {
    static func main() {
        let screen = CGRect(x: -1800, y: -200, width: 1800, height: 1169)
        let remotePlay = CGRect(x: -1800, y: -161, width: 1800, height: 1130)
        precondition(WindowRegion.previewBounds(for: remotePlay, on: screen) ==
                     CGRect(x: 0, y: 39, width: 1800, height: 1130))
        let preview = CGRect(x: 100, y: 50, width: 800, height: 400)
        let selection = CGRect(x: 300, y: 350, width: 400, height: 50)
        let region = WindowRegion(selection: selection, in: preview)!
        precondition(WindowRegion(selection: selection.offsetBy(dx: 300, dy: 0), in: preview) == nil)
        precondition(WindowRegion(selection: .zero, in: preview) == nil)

        let fullFrame = CGRect(x: 0, y: 0, width: 1600, height: 800)
        precondition(region.pixelRect(in: fullFrame) == CGRect(x: 400, y: 600, width: 800, height: 100))

        let resizedContent = CGRect(x: 200, y: 120, width: 1000, height: 560)
        let resizedCrop = region.pixelRect(in: resizedContent)
        precondition(resizedCrop == CGRect(x: 450, y: 540, width: 500, height: 70))
        let letterboxed = WindowRegion.previewImageBounds(size: CGSize(width: 1920, height: 1080), in: preview)
        precondition(abs(letterboxed.width / letterboxed.height - 16.0 / 9.0) < 0.000001)
        precondition(letterboxed.height == preview.height && abs(letterboxed.midX - preview.midX) < 0.000001)

        var frame: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 1600, 800, kCVPixelFormatType_32BGRA, nil, &frame) == kCVReturnSuccess)
        let pixels = frame!
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        for row in 0..<800 {
            base.advanced(by: row * stride).initialize(repeating: 0, count: 1600 * 4)
        }
        base[540 * stride + 450 * 4] = 11
        base[609 * stride + 949 * 4] = 22
        CVPixelBufferUnlockBaseAddress(pixels, [])

        let points = CGRect(x: 100, y: 60, width: 500, height: 280)
        let retina: [SCStreamFrameInfo: Any] = [.contentRect: points.dictionaryRepresentation,
                                                .scaleFactor: 2.0, .contentScale: 0.8]
        let content = WindowRegion.contentPixels(in: pixels, metadata: retina)
        precondition(content == resizedContent, "Scale the content origin and size from points to pixels exactly once.")
        let standard: [SCStreamFrameInfo: Any] = [.contentRect: points.dictionaryRepresentation, .scaleFactor: 1]
        precondition(WindowRegion.contentPixels(in: pixels, metadata: standard) == points)
        let crop = region.crop(pixels, content: content!)!
        precondition(CVPixelBufferGetWidth(crop) == 500 && CVPixelBufferGetHeight(crop) == 70)
        CVPixelBufferLockBaseAddress(crop, .readOnly)
        let cropped = CVPixelBufferGetBaseAddress(crop)!.assumingMemoryBound(to: UInt8.self)
        precondition(cropped[0] == 11)
        precondition(cropped[69 * CVPixelBufferGetBytesPerRow(crop) + 499 * 4] == 22)
        CVPixelBufferUnlockBaseAddress(crop, .readOnly)

        print("Window regions follow content offsets and sizes and crop the selected BGRA pixels.")
    }
}
