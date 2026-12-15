import CoreGraphics
import CoreVideo
import ScreenCaptureKit

struct WindowRegion: Codable, Equatable {
    private let fractions: CGRect

    static let gtaNPCName = WindowRegion(selection: CGRect(x: 1500, y: 1016, width: 230, height: 50),
                                         in: CGRect(x: 0, y: 0, width: 1800, height: 1130))!

    var isValid: Bool {
        fractions.width > 0 && fractions.height > 0 && fractions.minX >= 0 && fractions.minY >= 0
            && fractions.maxX <= 1.0000001 && fractions.maxY <= 1.0000001
    }

    /// Both input frames use Quartz's global, top-left coordinates in points.
    static func previewBounds(for window: CGRect, on display: CGRect) -> CGRect {
        if display.contains(window) {
            return window.offsetBy(dx: -display.minX, dy: -display.minY)
        }
        let scale = min(1, display.width / window.width, display.height / window.height)
        let size = CGSize(width: window.width * scale, height: window.height * scale)
        return CGRect(x: (display.width - size.width) / 2, y: (display.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    static func contentPixels(in pixels: CVPixelBuffer, metadata: [SCStreamFrameInfo: Any]) -> CGRect? {
        guard let dictionary = metadata[.contentRect] as? NSDictionary,
              let points = CGRect(dictionaryRepresentation: dictionary),
              let factor = metadata[.scaleFactor] as? NSNumber else { return nil }
        let scale = CGFloat(factor.doubleValue)
        guard scale.isFinite, scale > 0, !points.isEmpty,
              [points.minX, points.minY, points.maxX, points.maxY].allSatisfy(\.isFinite) else { return nil }
        // contentRect already includes the stream's contentScale, but is expressed in points.
        let rect = points.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let surface = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        let visible = rect.intersection(surface)
        return visible.isEmpty ? nil : visible
    }

    static func previewImageBounds(size: CGSize, in area: CGRect) -> CGRect {
        let scale = min(area.width / size.width, area.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    init?(selection: CGRect, in preview: CGRect) {
        guard !preview.isEmpty, !selection.isEmpty, preview.contains(selection) else { return nil }
        fractions = CGRect(x: (selection.minX - preview.minX) / preview.width,
                           y: (selection.minY - preview.minY) / preview.height,
                           width: selection.width / preview.width,
                           height: selection.height / preview.height)
    }

    func pixelRect(in content: CGRect) -> CGRect {
        projectedRect(in: content).integral
    }

    func projectedRect(in content: CGRect) -> CGRect {
        CGRect(x: content.minX + fractions.minX * content.width,
               y: content.minY + fractions.minY * content.height,
               width: fractions.width * content.width,
               height: fractions.height * content.height)
    }

    func crop(_ pixels: CVPixelBuffer, content: CGRect) -> CVPixelBuffer? {
        Self.copy(pixels, rect: pixelRect(in: content))
    }

    static func copy(_ pixels: CVPixelBuffer, rect requested: CGRect) -> CVPixelBuffer? {
        let bounds = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        let rect = requested.integral.intersection(bounds)
        guard !rect.isEmpty, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }

        let width = Int(rect.width)
        let height = Int(rect.height)
        var cropped: CVPixelBuffer?
        guard let source = CVPixelBufferGetBaseAddress(pixels),
              CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &cropped) == kCVReturnSuccess,
              let cropped, CVPixelBufferLockBaseAddress(cropped, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(cropped, []) }
        guard let destination = CVPixelBufferGetBaseAddress(cropped) else { return nil }

        let sourceStride = CVPixelBufferGetBytesPerRow(pixels)
        let destinationStride = CVPixelBufferGetBytesPerRow(cropped)
        let firstPixel = source.advanced(by: Int(rect.minY) * sourceStride + Int(rect.minX) * 4)
        for row in 0..<height {
            destination.advanced(by: row * destinationStride)
                .copyMemory(from: firstPixel.advanced(by: row * sourceStride), byteCount: width * 4)
        }
        CVBufferPropagateAttachments(pixels, cropped)
        return cropped
    }
}
