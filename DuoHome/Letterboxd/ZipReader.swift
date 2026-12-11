import Compression
import Foundation

/// Reads small ZIP files (like Letterboxd's export) without unzipping them in Files first.
/// Handles stored and deflated entries, read through the central directory (so entries written
/// with data descriptors work too). No ZIP64, no encryption: big or unusual archives just come
/// back empty, and the Files app can unzip them instead.
enum ZipReader {
    /// The files whose paths pass `include`, by path inside the archive.
    static func files(in data: Data, include: (String) -> Bool = { _ in true }) -> [String: Data] {
        let bytes = [UInt8](data)
        guard let end = endOfCentralDirectory(bytes) else { return [:] }
        let count = Int(u16(bytes, end + 10))
        var offset = Int(u32(bytes, end + 16))
        var result: [String: Data] = [:]
        for _ in 0..<count {
            guard offset + 46 <= bytes.count, u32(bytes, offset) == 0x02014b50 else { break }
            let flags = u16(bytes, offset + 8)
            let method = u16(bytes, offset + 10)
            let compressedSize = Int(u32(bytes, offset + 20))
            let size = Int(u32(bytes, offset + 24))
            let nameLength = Int(u16(bytes, offset + 28))
            let extraLength = Int(u16(bytes, offset + 30))
            let commentLength = Int(u16(bytes, offset + 32))
            let localOffset = Int(u32(bytes, offset + 42))
            guard offset + 46 + nameLength <= bytes.count else { break }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            offset += 46 + nameLength + extraLength + commentLength

            // Folders, encrypted entries and anything that isn't wanted.
            guard !name.hasSuffix("/"), flags & 1 == 0, include(name), !name.hasPrefix("__MACOSX/") else { continue }
            guard localOffset + 30 <= bytes.count, u32(bytes, localOffset) == 0x04034b50 else { continue }
            let start = localOffset + 30 + Int(u16(bytes, localOffset + 26)) + Int(u16(bytes, localOffset + 28))
            guard start + compressedSize <= bytes.count, size < 64 * 1024 * 1024 else { continue }
            let packed = Array(bytes[start..<(start + compressedSize)])
            switch method {
            case 0:
                result[name] = Data(packed)
            case 8:
                if let unpacked = inflate(packed, size: size) { result[name] = unpacked }
            default:
                continue
            }
        }
        return result
    }

    /// The End of Central Directory record, searched for from the end (it can have a comment).
    private static func endOfCentralDirectory(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        let lowest = max(0, bytes.count - 22 - 65_535)
        var index = bytes.count - 22
        while index >= lowest {
            if u32(bytes, index) == 0x06054b50 { return index }
            index -= 1
        }
        return nil
    }

    /// Raw DEFLATE (what ZIP uses; Apple's COMPRESSION_ZLIB is raw DEFLATE without a header).
    private static func inflate(_ packed: [UInt8], size: Int) -> Data? {
        guard size > 0 else { return Data() }
        guard !packed.isEmpty else { return nil }
        var output = [UInt8](repeating: 0, count: size)
        let written = packed.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                compression_decode_buffer(destination.baseAddress!, size, source.baseAddress!, packed.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { return nil }
        return Data(output)
    }

    private static func u16(_ bytes: [UInt8], _ at: Int) -> UInt16 {
        guard at + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8
    }

    private static func u32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        guard at + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }
}
