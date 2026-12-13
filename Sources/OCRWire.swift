import Darwin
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
    var visionMS: Int?
    var error: String?
    var unsupportedLanguages: Bool = false
}

enum OCRWire {
    static let maxBytes = 128 * 1024 * 1024
    static let maxReply = 4 * 1024 * 1024

    static func read(_ handle: FileHandle, count: Int) throws -> Data {
        var data = Data()
        try read(handle, count: count, into: &data)
        return data
    }

    static func read(_ handle: FileHandle, count: Int, into data: inout Data) throws {
        guard count >= 0, count <= maxBytes else { throw CocoaError(.fileReadCorruptFile) }
        if data.count != count { data = Data(count: count) }
        let descriptor = handle.fileDescriptor
        try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) throws in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < count {
                let received = Darwin.read(descriptor, base + offset, count - offset)
                if received < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                guard received > 0 else { throw CocoaError(.fileReadUnknown) }
                offset += received
            }
        }
    }

    static func header(_ words: [UInt32]) -> Data { words.withUnsafeBytes { Data($0) } }
    static func word(_ data: Data, _ index: Int) -> UInt32 {
        data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self) }
    }
}
