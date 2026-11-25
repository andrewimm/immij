import Foundation

/// A rectangle of palette indices, one byte per pixel. Index 0 means "nothing here".
///
/// Value semantics matter: undo, autosave and GPU upload all hold snapshots and rely on
/// the copy-on-write array to make that cheap.
public struct IndexedBitmap: Hashable, Sendable {
    public let size: PixelSize
    public private(set) var pixels: [UInt8]

    public var width: Int { size.width }
    public var height: Int { size.height }
    public var bounds: PixelRect { size.bounds }

    public init(size: PixelSize) {
        precondition(size.isValid, "bitmap size out of range")
        self.size = size
        pixels = [UInt8](repeating: 0, count: size.width * size.height)
    }

    public init(size: PixelSize, pixels: [UInt8]) {
        precondition(size.isValid && pixels.count == size.width * size.height)
        self.size = size
        self.pixels = pixels
    }

    public subscript(x: Int, y: Int) -> UInt8 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    public subscript(p: PixelPoint) -> UInt8 {
        get { self[p.x, p.y] }
        set { self[p.x, p.y] = newValue }
    }

    public var isBlank: Bool {
        pixels.withUnsafeBufferPointer { p in
            p[0] == 0 && memcmp(p.baseAddress!, p.baseAddress! + 1, p.count - 1) == 0
        }
    }

    public func cropped(to rect: PixelRect) -> IndexedBitmap {
        let r = rect.intersection(bounds)
        precondition(!r.isEmpty, "crop outside bitmap")
        var out: [UInt8] = []
        out.reserveCapacity(r.width * r.height)
        for y in r.y..<r.maxY {
            out.append(contentsOf: pixels[(y * width + r.x)..<(y * width + r.maxX)])
        }
        return IndexedBitmap(size: r.size, pixels: out)
    }

    public mutating func clear(_ rect: PixelRect) { fill(rect, with: 0) }

    public mutating func fill(_ rect: PixelRect, with index: UInt8) {
        let r = rect.intersection(bounds)
        guard !r.isEmpty else { return }
        for y in r.y..<r.maxY { for x in r.x..<r.maxX { self[x, y] = index } }
    }

    /// Same-size, see-through merge: the inner loop of flattening.
    mutating func merge(_ top: IndexedBitmap) {
        precondition(size == top.size)
        pixels.withUnsafeMutableBufferPointer { d in
            top.pixels.withUnsafeBufferPointer { s in
                for i in 0..<d.count { d[i] = s[i] == 0 ? d[i] : s[i] }
            }
        }
    }

    /// Draws `source` at `origin`, clipped to bounds. Index 0 in the source is see-through
    /// unless `opaque`.
    public mutating func blit(_ source: IndexedBitmap, at origin: PixelPoint, opaque: Bool = false) {
        let r = source.bounds.offsetBy(origin.x, origin.y).intersection(bounds)
        guard !r.isEmpty else { return }
        for y in r.y..<r.maxY {
            for x in r.x..<r.maxX {
                let v = source[x - origin.x, y - origin.y]
                if opaque || v != 0 { self[x, y] = v }
            }
        }
    }

    public mutating func remap(_ table: [UInt8]) {
        precondition(table.count == 256)
        for i in pixels.indices { pixels[i] = table[Int(pixels[i])] }
    }

    public func flipped(horizontally: Bool) -> IndexedBitmap {
        var out = self
        for y in 0..<height {
            for x in 0..<width {
                out[x, y] = horizontally ? self[width - 1 - x, y] : self[x, height - 1 - y]
            }
        }
        return out
    }

    /// The bounding rectangle of differing pixels and their XOR, or nil when identical.
    func xor(with other: IndexedBitmap) -> (PixelRect, [UInt8])? {
        precondition(size == other.size)
        return pixels.withUnsafeBufferPointer { a in
            other.pixels.withUnsafeBufferPointer { b in
                var top = -1, bottom = -1, left = width, right = -1
                for y in 0..<height {
                    let row = y * width
                    guard memcmp(a.baseAddress! + row, b.baseAddress! + row, width) != 0 else { continue }
                    if top < 0 { top = y }
                    bottom = y
                    var l = 0, r = width - 1
                    while a[row + l] == b[row + l] { l += 1 }
                    while a[row + r] == b[row + r] { r -= 1 }
                    left = min(left, l)
                    right = max(right, r)
                }
                guard top >= 0 else { return nil }
                let rect = PixelRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
                let out = [UInt8](unsafeUninitializedCapacity: rect.width * rect.height) { buf, n in
                    for y in rect.y..<rect.maxY {
                        for x in rect.x..<rect.maxX {
                            buf[n] = a[y * width + x] ^ b[y * width + x]
                            n += 1
                        }
                    }
                }
                return (rect, out)
            }
        }
    }

    mutating func applyXOR(_ bytes: [UInt8], in rect: PixelRect) {
        precondition(rect.intersection(bounds) == rect && bytes.count == rect.width * rect.height)
        let width = width
        pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            for y in rect.y..<rect.maxY {
                for x in rect.x..<rect.maxX {
                    p[y * width + x] ^= bytes[i]
                    i += 1
                }
            }
        }
    }

    /// Integer nearest-neighbour upscale.
    public func scaled(by factor: Int) -> IndexedBitmap {
        precondition(factor >= 1)
        guard factor > 1 else { return self }
        var out: [UInt8] = []
        out.reserveCapacity(pixels.count * factor * factor)
        for y in 0..<height {
            var row: [UInt8] = []
            row.reserveCapacity(width * factor)
            for x in 0..<width {
                row.append(contentsOf: repeatElement(self[x, y], count: factor))
            }
            for _ in 0..<factor { out.append(contentsOf: row) }
        }
        return IndexedBitmap(size: PixelSize(width * factor, height * factor), pixels: out)
    }
}
