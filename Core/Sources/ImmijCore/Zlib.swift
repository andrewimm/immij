import Compression
import Foundation

/// zlib streams on top of the Compression framework, which only speaks raw DEFLATE.
enum Zlib {
    static func compress(_ input: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x78, 0x9C]
        // DEFLATE's worst case is stored blocks: 5 bytes per 64K, plus slack.
        let capacity = input.count + input.count / 1000 + 1024
        let body = [UInt8](unsafeUninitializedCapacity: capacity) { buf, n in
            n = input.withUnsafeBufferPointer {
                compression_encode_buffer(buf.baseAddress!, capacity, $0.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        precondition(!body.isEmpty, "deflate failed")
        out += body
        out += adler32(input).bigEndianBytes
        return out
    }

    /// Inflates to exactly `expected` bytes or returns nil, so hostile files can't balloon.
    static func decompress(_ input: [UInt8], expected: Int) -> [UInt8]? {
        guard input.count > 6, input[0] & 0x0F == 8, input[1] & 0x20 == 0 else { return nil }
        let body = input[2..<(input.count - 4)]
        // One spare byte distinguishes "exactly right" from "more than expected".
        let out = [UInt8](unsafeUninitializedCapacity: expected + 1) { buf, n in
            n = body.withUnsafeBufferPointer {
                compression_decode_buffer(buf.baseAddress!, expected + 1, $0.baseAddress!, body.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard out.count == expected, adler32(out).bigEndianBytes == Array(input.suffix(4)) else { return nil }
        return out
    }

    static func adler32(_ data: [UInt8]) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        data.withUnsafeBufferPointer { p in
            var i = 0
            while i < p.count {
                // 5552 is the longest run that can't overflow 32 bits before reducing.
                let end = min(i + 5552, p.count)
                while i < end {
                    a &+= UInt32(p[i])
                    b &+= a
                    i += 1
                }
                a %= 65521
                b %= 65521
            }
        }
        return b << 16 | a
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }
    static func checksum(_ bytes: some Sequence<UInt8>) -> UInt32 {
        ~bytes.reduce(0xFFFF_FFFF) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}

extension FixedWidthInteger {
    var bigEndianBytes: [UInt8] { withUnsafeBytes(of: bigEndian) { Array($0) } }
    var littleEndianBytes: [UInt8] { withUnsafeBytes(of: littleEndian) { Array($0) } }
}
