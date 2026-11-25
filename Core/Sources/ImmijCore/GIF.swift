import Foundation

/// Animated GIF89a. Lossless for pixels (indices are written as-is); frame times round to
/// GIF's 10 ms resolution.
public enum GIF {
    public static func encode(_ frames: [(bitmap: IndexedBitmap, durationMS: Int)], palette: Palette, transparent: Bool) -> Data {
        precondition(!frames.isEmpty)
        let size = frames[0].bitmap.size
        var bits = 1
        while 1 << bits < palette.count { bits += 1 }

        var out = Array("GIF89a".utf8)
        out += UInt16(size.width).littleEndianBytes + UInt16(size.height).littleEndianBytes
        out += [0xF0 | UInt8(bits - 1), 0, 0]
        for i in 0..<(1 << bits) {
            let c = i < palette.count ? palette[i] : RGB(0, 0, 0)
            out += [c.r, c.g, c.b]
        }
        if frames.count > 1 {
            out += [0x21, 0xFF, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0]
        }
        for frame in frames {
            // Dispose to background so transparent pixels don't reveal the previous frame.
            let flags: UInt8 = transparent ? 2 << 2 | 1 : 1 << 2
            // Viewers treat delays under 2 cs as "slow"; 2 is the fastest honest value.
            let cs = UInt16(clamping: max(2, (frame.durationMS + 5) / 10))
            out += [0x21, 0xF9, 4, flags] + cs.littleEndianBytes + [0, 0]
            out += [0x2C, 0, 0, 0, 0]
            out += UInt16(size.width).littleEndianBytes + UInt16(size.height).littleEndianBytes + [0]
            let minCode = max(2, bits)
            out.append(UInt8(minCode))
            let data = lzw(frame.bitmap.pixels, minCodeSize: minCode)
            for start in stride(from: 0, to: data.count, by: 255) {
                let block = data[start..<min(start + 255, data.count)]
                out.append(UInt8(block.count))
                out += block
            }
            out.append(0)
        }
        out.append(0x3B)
        return Data(out)
    }

    private static func lzw(_ pixels: [UInt8], minCodeSize: Int) -> [UInt8] {
        let clear = 1 << minCodeSize, end = clear + 1
        var out: [UInt8] = [], acc = 0, accBits = 0
        var codeSize = minCodeSize + 1
        var next = end + 1
        var table: [Int: Int] = [:]

        func emit(_ code: Int) {
            acc |= code << accBits
            accBits += codeSize
            while accBits >= 8 {
                out.append(UInt8(acc & 0xFF))
                acc >>= 8
                accBits -= 8
            }
        }

        emit(clear)
        var prefix = Int(pixels[0])
        for p in pixels.dropFirst() {
            let key = prefix << 8 | Int(p)
            if let code = table[key] {
                prefix = code
                continue
            }
            emit(prefix)
            if next < 4096 {
                table[key] = next
                if next == 1 << codeSize { codeSize += 1 }
                next += 1
            } else {
                emit(clear)
                table.removeAll(keepingCapacity: true)
                next = end + 1
                codeSize = minCodeSize + 1
            }
            prefix = Int(p)
        }
        emit(prefix)
        // The decoder adds one more entry after that code and may widen before reading the end.
        if next == 1 << codeSize, codeSize < 12 { codeSize += 1 }
        emit(end)
        if accBits > 0 { out.append(UInt8(acc & 0xFF)) }
        return out
    }
}
