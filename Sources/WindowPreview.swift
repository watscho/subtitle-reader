import ScreenCaptureKit
import VideoToolbox

final class WindowPreview: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "SubtitleReader.windowPreview")
    private let onImage: @Sendable (CGImage) -> Void
    private let onFailure: @Sendable (BilingualText) -> Void

    init(onImage: @escaping @Sendable (CGImage) -> Void,
         onFailure: @escaping @Sendable (BilingualText) -> Void) {
        self.onImage = onImage
        self.onFailure = onFailure
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let frames = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], let frame = frames.first,
              let status = frame[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let pixels = sample.imageBuffer else { return }

        var image: CGImage?
        guard let rect = WindowRegion.contentPixels(in: pixels, metadata: frame),
              VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image) == noErr,
              let snapshot = image?.cropping(to: rect) else {
            onFailure(BilingualText("Couldn't read the window image. Choose the window again.",
                                    "Не удалось получить изображение окна. Выбери окно заново."))
            return
        }
        onImage(snapshot)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onFailure(BilingualText("Window preview stopped. \(error.localizedDescription)",
                                "Предпросмотр окна остановлен. \(error.localizedDescription)"))
    }
}
