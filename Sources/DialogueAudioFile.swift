import CryptoKit
import Darwin
import Foundation

/// The header binds a PCM or AAC payload to its recording key. Readers deliver mono 16-bit PCM.
enum DialogueAudioFile {
    static let chunkSize = 16_384
    private static let pcmMagic = Data("SRPCM001".utf8)
    private static let aacMagic = Data("SRAAC001".utf8)
    private static let headerSize = 8 + 4 + 8 + 64 + 32

    struct Packet {
        let data: Data
        let rate: Double
    }

    private static func checkName(_ url: URL) throws -> String {
        let key = url.deletingPathExtension().lastPathComponent
        guard url.pathExtension == "pcm", key.utf8.count == 64,
              key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw CocoaError(.fileReadCorruptFile) }
        return key
    }

    static func validate(_ url: URL) throws {
        _ = try Reader(url)
    }

    /// A profile merge can assign a new key without changing the recording's codec or samples.
    static func copyRekeyed(_ source: URL, to destination: URL) throws {
        let key = try checkName(destination)
        try validate(source)
        let files = FileManager.default
        try files.copyItem(at: source, to: destination)
        do {
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() }
            try handle.seek(toOffset: 20)
            try handle.write(contentsOf: Data(key.utf8))
            try handle.synchronize()
        } catch {
            try? files.removeItem(at: destination)
            throw error
        }
    }

    /// Called once per profile on the maintenance queue. Every producer obtains its lock in the
    /// same open that creates the name. A crashed process releases the lock automatically.
    static func removeAbandonedWrites(in directory: URL) {
        // Stream names so the full GTA catalogue never becomes an array of 119,627 URLs.
        guard let folder = opendir(directory.path) else { return }
        defer { closedir(folder) }
        while let item = readdir(folder) {
            let length = Int(item.pointee.d_namlen)
            guard length == 1 + 36 + ".partial".utf8.count else { continue }
            let name = withUnsafeBytes(of: &item.pointee.d_name) {
                String(decoding: $0.prefix(length), as: UTF8.self)
            }
            guard name.hasPrefix("."), name.hasSuffix(".partial"),
                  UUID(uuidString: String(name.dropFirst().dropLast(".partial".count))) != nil else { continue }
            let entry = directory.appendingPathComponent(name, isDirectory: false)
            let fd = open(entry.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { continue }
            defer { close(fd) }
            var locked = stat()
            var named = stat()
            if fstat(fd, &locked) == 0, locked.st_mode & S_IFMT == S_IFREG,
               lstat(entry.path, &named) == 0, named.st_ino == locked.st_ino, named.st_dev == locked.st_dev {
                unlink(entry.path)
            }
        }
    }

    /// Access each Reader/Writer on the serial disk queue. Audio playback requests bounded packets.
    final class Reader {
        private let handle: FileHandle
        private let decoder: DialogueAACDecoder?
        let rate: Double
        let duration: TimeInterval
        private(set) var remaining: UInt64

        init(_ url: URL) throws {
            let key = try checkName(url)
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw CocoaError(.fileReadNoSuchFile) }
            handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
                  let header = try handle.read(upToCount: headerSize), header.count == headerSize,
                  header[20..<84] == Data(key.utf8)
            else { throw CocoaError(.fileReadCorruptFile) }
            let format = header.prefix(8)
            guard format == pcmMagic || format == aacMagic else { throw CocoaError(.fileReadCorruptFile) }
            let hz = header.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self)) }
            let size = header.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: 12, as: UInt64.self)) }
            guard (8_000...96_000).contains(hz), size > 0, format != pcmMagic || size.isMultiple(of: 2),
                  info.st_size >= headerSize, size == UInt64(info.st_size - Int64(headerSize))
            else { throw CocoaError(.fileReadCorruptFile) }
            var hash = SHA256()
            var bytes = size
            while bytes > 0 {
                guard let chunk = try handle.read(upToCount: Int(min(bytes, 262_144))), !chunk.isEmpty
                else { throw CocoaError(.fileReadCorruptFile) }
                hash.update(data: chunk)
                bytes -= UInt64(chunk.count)
            }
            guard header.suffix(32) == Data(hash.finalize()) else { throw CocoaError(.fileReadCorruptFile) }
            rate = Double(hz)
            if format == aacMagic {
                let decoder = try DialogueAACDecoder(handle: handle, offset: Int64(headerSize),
                                                     length: Int64(size), rate: rate)
                self.decoder = decoder
                remaining = UInt64(decoder.frames) * 2
            } else {
                decoder = nil
                try handle.seek(toOffset: UInt64(headerSize))
                remaining = size
            }
            duration = Double(remaining) / (2 * rate)
        }

        func next() throws -> Packet? {
            guard remaining > 0 else { return nil }
            let count = Int(min(UInt64(chunkSize), remaining))
            let data = try decoder?.read(upToBytes: count) ?? handle.read(upToCount: count)
            guard let data, !data.isEmpty, decoder != nil || data.count == count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            remaining -= UInt64(data.count)
            return Packet(data: data, rate: rate)
        }
    }

    final class Writer {
        private let url: URL
        private let temporary: URL
        private let key: String
        private let handle: FileHandle
        private var hash = SHA256()
        private var rate: UInt32?
        private var length: UInt64 = 0

        init(_ url: URL) throws {
            self.url = url
            key = try checkName(url)
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            temporary = directory.appendingPathComponent(".\(UUID().uuidString).partial")
            let fd = open(temporary.path, O_CREAT | O_EXCL | O_EXLOCK | O_NONBLOCK | O_RDWR | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do { try handle.write(contentsOf: Data(count: headerSize)) }
            catch { unlink(temporary.path); throw error }
        }

        deinit { unlink(temporary.path) }

        /// Cancellation can arrive after an exclusive rename and before the main actor hears about it.
        func discardPublication() {
            var written = stat()
            var published = stat()
            if fstat(handle.fileDescriptor, &written) == 0, lstat(url.path, &published) == 0,
               written.st_ino == published.st_ino, written.st_dev == published.st_dev {
                unlink(url.path)
            }
        }

        func append(_ data: Data, rate value: Double) throws {
            guard !data.isEmpty, data.count.isMultiple(of: 2), let hz = UInt32(exactly: value),
                  (8_000...96_000).contains(hz), rate == nil || rate == hz
            else { throw CocoaError(.fileReadCorruptFile) }
            try handle.write(contentsOf: data)
            hash.update(data: data)
            length += UInt64(data.count)
            rate = hz
        }

        /// A live request can join silent synthesis from byte zero, including packets already written.
        func read(at offset: UInt64) throws -> Packet? {
            guard let rate, offset < length else { return nil }
            let count = Int(min(UInt64(chunkSize), length - offset))
            var data = Data(count: count)
            let read = data.withUnsafeMutableBytes {
                pread(handle.fileDescriptor, $0.baseAddress, count, off_t(offset) + off_t(headerSize))
            }
            guard read == count else { throw CocoaError(.fileReadCorruptFile) }
            return Packet(data: data, rate: Double(rate))
        }

        func finish(exclusive: Bool = false) throws {
            guard var hz = rate?.littleEndian, length > 0 else { throw CocoaError(.fileReadCorruptFile) }
            var count = length.littleEndian
            var header = pcmMagic
            withUnsafeBytes(of: &hz) { header.append(contentsOf: $0) }
            withUnsafeBytes(of: &count) { header.append(contentsOf: $0) }
            header.append(contentsOf: key.utf8)
            header.append(contentsOf: hash.finalize())
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: header)
            try handle.synchronize()
            let publication = exclusive ? renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL))
                                        : rename(temporary.path, url.path)
            guard publication == 0
            else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
    }
}
