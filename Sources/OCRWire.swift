import Foundation
import CoreGraphics

// Private protocol between the app and its bundled Vision helper. Pixel bytes
// stay local. Each request carries only one already cropped BGRA image.
struct OCRRow: Codable {
    let text: String
    let bounds: CGRect
    let confidence: Float
    let candidateConfidence: Float
}

struct OCRReply: Codable {
    var rows: [OCRRow] = []
    var error: String?
    var unsupportedLanguages: Bool = false
}

enum OCRWire {
    static let maxBytes = 128 * 1024 * 1024
    static let maxReply = 4 * 1024 * 1024

    static func read(_ handle: FileHandle, count: Int) throws -> Data {
        guard count >= 0, count <= maxBytes else { throw CocoaError(.fileReadCorruptFile) }
        var data = Data()
        while data.count < count {
            guard let chunk = try handle.read(upToCount: count - data.count), !chunk.isEmpty else {
                throw CocoaError(.fileReadUnknown)
            }
            data.append(chunk)
        }
        return data
    }

    static func header(_ words: [UInt32]) -> Data { words.withUnsafeBytes { Data($0) } }
    static func word(_ data: Data, _ index: Int) -> UInt32 {
        data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self) }
    }
}
