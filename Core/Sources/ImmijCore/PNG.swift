import Foundation

/// Indexed (colour type 3) PNG and APNG. ImageIO can't be used here because it expands
/// palettes on read and re-quantises on write, losing the index values.
public enum PNG {
    public enum Failure: LocalizedError {
        case notPNG, notIndexed, unsupported(String), corrupt(String)
        public var failureReason: String? { errorDescription }
        public var errorDescription: String? {
            switch self {
            case .notPNG: "The file isn't a PNG."
            case .notIndexed: "The PNG isn't palette-indexed."
            case .unsupported(let s): "Unsupported PNG feature: \(s)."
            case .corrupt(let s): "The PNG is damaged (\(s))."
            }
        }
    }

    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    private static func chunk(_ type: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(type.utf8) + data
        return UInt32(data.count).bigEndianBytes + body + CRC32.checksum(body).bigEndianBytes
    }

    private static func bitDepth(_ colors: Int) -> Int {
        colors <= 2 ? 1 : colors <= 4 ? 2 : colors <= 16 ? 4 : 8
    }

    /// Filter 0 on every row: the recommended choice for indexed data.
    private static func scanlines(_ bitmap: IndexedBitmap, depth: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity((bitmap.width * depth / 8 + 2) * bitmap.height)
        for y in 0..<bitmap.height {
            out.append(0)
            if depth == 8 {
                out.append(contentsOf: bitmap.pixels[(y * bitmap.width)..<((y + 1) * bitmap.width)])
                continue
            }
            var acc = 0, bits = 0
            for x in 0..<bitmap.width {
                acc = acc << depth | Int(bitmap[x, y])
                bits += depth
                if bits == 8 { out.append(UInt8(acc)); acc = 0; bits = 0 }
            }
            if bits > 0 { out.append(UInt8(acc << (8 - bits))) }
        }
        return out
    }

    private static func header(_ size: PixelSize, _ palette: Palette, transparent: Bool, depth: Int) -> [UInt8] {
        var out = chunk("IHDR", UInt32(size.width).bigEndianBytes + UInt32(size.height).bigEndianBytes
                        + [UInt8(depth), 3, 0, 0, 0])
        out += chunk("sRGB", [0])
        out += chunk("PLTE", palette.colors.flatMap { [$0.r, $0.g, $0.b] })
        if transparent { out += chunk("tRNS", [0]) }
        return out
    }

    /// `pack` uses the smallest bit depth the palette allows.
    public static func encode(_ bitmap: IndexedBitmap, palette: Palette, transparent: Bool, pack: Bool = true) -> Data {
        let depth = pack ? bitDepth(palette.count) : 8
        var out = signature + header(bitmap.size, palette, transparent: transparent, depth: depth)
        out += chunk("IDAT", Zlib.compress(scanlines(bitmap, depth: depth)))
        out += chunk("IEND", [])
        return Data(out)
    }

    public static func encodeAnimated(_ frames: [(bitmap: IndexedBitmap, durationMS: Int)], palette: Palette, transparent: Bool) -> Data {
        precondition(!frames.isEmpty)
        let depth = bitDepth(palette.count), size = frames[0].bitmap.size
        var sequence: UInt32 = 0
        var out = signature + header(size, palette, transparent: transparent, depth: depth)
        out += chunk("acTL", UInt32(frames.count).bigEndianBytes + UInt32(0).bigEndianBytes)
        for (i, frame) in frames.enumerated() {
            var fctl = sequence.bigEndianBytes
            fctl += UInt32(size.width).bigEndianBytes + UInt32(size.height).bigEndianBytes
            fctl += UInt32(0).bigEndianBytes + UInt32(0).bigEndianBytes
            fctl += UInt16(clamping: frame.durationMS).bigEndianBytes + UInt16(1000).bigEndianBytes
            fctl += [0, 0] // No disposal, replace: every frame is full size.
            out += chunk("fcTL", fctl)
            sequence += 1
            let data = Zlib.compress(scanlines(frame.bitmap, depth: depth))
            if i == 0 {
                out += chunk("IDAT", data)
            } else {
                out += chunk("fdAT", sequence.bigEndianBytes + data)
                sequence += 1
            }
        }
        out += chunk("IEND", [])
        return Data(out)
    }

    public struct Decoded: Sendable {
        public var bitmap: IndexedBitmap
        public var colors: [RGB]
        /// Alpha per palette entry; entries past the end are opaque.
        public var alpha: [UInt8]
    }

    public static func decodeIndexed(_ data: Data) throws -> Decoded {
        let bytes = [UInt8](data)
        guard bytes.starts(with: signature) else { throw Failure.notPNG }

        func u32(_ at: Int) -> Int { bytes[at..<(at + 4)].reduce(0) { $0 << 8 | Int($1) } }

        var pos = 8
        var size: PixelSize?
        var depth = 0
        var colors: [RGB] = [], alpha: [UInt8] = [], idat: [UInt8] = []
        var ended = false
        while !ended, pos + 12 <= bytes.count {
            let length = u32(pos)
            guard length <= bytes.count - pos - 12 else { throw Failure.corrupt("truncated chunk") }
            let typeAndData = bytes[(pos + 4)..<(pos + 8 + length)]
            guard u32(pos + 8 + length) == Int(CRC32.checksum(typeAndData)) else { throw Failure.corrupt("checksum mismatch") }
            let body = Array(typeAndData.dropFirst(4))
            switch String(decoding: typeAndData.prefix(4), as: UTF8.self) {
            case "IHDR":
                guard body.count == 13 else { throw Failure.corrupt("bad header") }
                let s = PixelSize(u32(pos + 8), u32(pos + 12))
                guard s.isValid else { throw Failure.unsupported("dimensions \(s.width)×\(s.height)") }
                guard body[9] == 3 else { throw Failure.notIndexed }
                depth = Int(body[8])
                guard [1, 2, 4, 8].contains(depth) else { throw Failure.corrupt("bad bit depth") }
                guard body[12] == 0 else { throw Failure.unsupported("interlacing") }
                size = s
            case "PLTE":
                guard body.count % 3 == 0, (3...768).contains(body.count) else { throw Failure.corrupt("bad palette") }
                colors = stride(from: 0, to: body.count, by: 3).map { RGB(body[$0], body[$0 + 1], body[$0 + 2]) }
            case "tRNS": alpha = body
            case "IDAT": idat += body
            case "IEND": ended = true
            default: break
            }
            pos += 12 + length
        }
        guard let size, !colors.isEmpty else { throw Failure.corrupt("missing header or palette") }

        let rowBytes = (size.width * depth + 7) / 8
        guard let raw = Zlib.decompress(idat, expected: (rowBytes + 1) * size.height) else {
            throw Failure.corrupt("bad image data")
        }
        var pixels: [UInt8] = []
        pixels.reserveCapacity(size.width * size.height)
        var previous = [UInt8](repeating: 0, count: rowBytes)
        for y in 0..<size.height {
            let start = y * (rowBytes + 1)
            var row = Array(raw[(start + 1)..<(start + 1 + rowBytes)])
            // Indexed pixels are at most one byte, so the filter stride is always 1.
            for i in 0..<rowBytes {
                let a = i > 0 ? Int(row[i - 1]) : 0
                let b = Int(previous[i])
                let c = i > 0 ? Int(previous[i - 1]) : 0
                let predictor: Int
                switch raw[start] {
                case 0: predictor = 0
                case 1: predictor = a
                case 2: predictor = b
                case 3: predictor = (a + b) / 2
                case 4:
                    let pa = abs(b - c), pb = abs(a - c), pc = abs(a + b - 2 * c)
                    predictor = pa <= pb && pa <= pc ? a : pb <= pc ? b : c
                default: throw Failure.corrupt("bad row filter")
                }
                row[i] = row[i] &+ UInt8(predictor)
            }
            let mask = (1 << depth) - 1
            for x in 0..<size.width {
                let bit = x * depth
                let v = Int(row[bit / 8]) >> (8 - depth - bit % 8) & mask
                guard v < colors.count else { throw Failure.corrupt("index outside palette") }
                pixels.append(UInt8(v))
            }
            previous = row
        }
        return Decoded(bitmap: IndexedBitmap(size: size, pixels: pixels), colors: colors, alpha: alpha)
    }
}
