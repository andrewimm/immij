import Foundation

/// The single-file `.imj` format: IFF chunks, PackBits, Mac Roman and ticks, as a 1997 Mac would
/// have written it, plus optional chunks that carry everything a modern document has.
/// The format is specified in docs/IMJ.md; keep the two in step.
public enum IMJ {
    public static let fileType = "IMJd"
    public static let creator = "IMMJ"
    public static let fileExtension = "imj"

    public enum Failure: LocalizedError, Equatable {
        case notIMJ, newer(Int), damaged(String), tooLarge
        public var failureReason: String? { errorDescription }
        public var errorDescription: String? {
            switch self {
            case .notIMJ: "This isn't an Immij .imj file."
            case .newer(let v): "This .imj file needs a newer version of Immij (format \(v))."
            case .damaged(let s): "The .imj file is damaged: \(s)."
            case .tooLarge: "The .imj file is too large to open."
            }
        }
    }

    // MARK: Durations and names

    /// A Mac tick is 1/60 s. Frames are 1 to 600 ticks, like they are 10 to 10000 ms.
    static func ticks(_ ms: Int) -> Int { min(max((ms * 60 + 500) / 1000, 1), 600) }
    static func milliseconds(_ ticks: Int) -> Int { (ticks * 1000 + 30) / 60 }

    /// What a classic Mac shows for a name: Mac OS Roman, `?` for the rest, at most 255 bytes.
    static func macRoman(_ s: String) -> [UInt8] {
        let bytes = s.unicodeScalars.flatMap { scalar -> [UInt8] in
            String(scalar).data(using: .macOSRoman).map(Array.init) ?? [UInt8(ascii: "?")]
        }
        return Array(bytes.prefix(255))
    }

    static func string(macRoman bytes: [UInt8]) -> String {
        String(data: Data(bytes), encoding: .macOSRoman) ?? String(decoding: bytes, as: UTF8.self)
    }

    // MARK: PackBits

    /// Apple's run-length scheme: runs of three or more repeat, the rest are copied.
    static func packBits(_ row: ArraySlice<UInt8>) -> [UInt8] {
        var out: [UInt8] = [], literal: [UInt8] = []
        func flush() {
            var start = literal.startIndex
            while start < literal.endIndex {
                let end = min(start + 128, literal.endIndex)
                out.append(UInt8(end - start - 1))
                out += literal[start..<end]
                start = end
            }
            literal.removeAll(keepingCapacity: true)
        }
        var i = row.startIndex
        while i < row.endIndex {
            var run = 1
            while i + run < row.endIndex, run < 128, row[i + run] == row[i] { run += 1 }
            if run >= 3 {
                flush()
                out.append(UInt8(bitPattern: Int8(1 - run)))
                out.append(row[i])
            } else {
                literal += row[i..<(i + run)]
            }
            i += run
        }
        flush()
        return out
    }

    /// Unpacks exactly `count` bytes, or throws: a run may not spill past the row.
    static func unpackBits(_ r: inout Reader, count: Int) throws -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(count)
        while out.count < count {
            let n = Int(Int8(bitPattern: try r.u8()))
            if n >= 0 {
                guard out.count + n + 1 <= count else { throw Failure.damaged("a packed row is too long") }
                out += try r.bytes(n + 1)
            } else if n != -128 {
                guard out.count + 1 - n <= count else { throw Failure.damaged("a packed row is too long") }
                out += repeatElement(try r.u8(), count: 1 - n)
            }
        }
        return out
    }

    // MARK: Bytes

    struct Writer {
        var bytes: [UInt8] = []
        mutating func u8(_ v: Int) { bytes.append(UInt8(truncatingIfNeeded: v)) }
        mutating func u16(_ v: Int) { bytes += UInt16(truncatingIfNeeded: v).bigEndianBytes }
        mutating func u32(_ v: Int) { bytes += UInt32(truncatingIfNeeded: v).bigEndianBytes }
        mutating func f64(_ v: Double) { bytes += v.bitPattern.bigEndianBytes }
        mutating func pstr(_ b: [UInt8]) { u8(b.count); bytes += b }
        mutating func utf8(_ s: String) {
            let b = Array(s.utf8.prefix(0xFFFF))
            u16(b.count)
            bytes += b
        }
        mutating func code(_ c: String) { bytes += Array(c.utf8) }

        mutating func chunk(_ id: String, _ body: (inout Writer) -> Void) {
            var w = Writer()
            body(&w)
            code(id)
            u32(w.bytes.count)
            bytes += w.bytes
            if w.bytes.count % 2 == 1 { u8(0) }
        }
    }

    struct Reader {
        let data: [UInt8]
        var at: Int
        let end: Int

        init(_ data: [UInt8], from: Int = 0, to: Int? = nil) { self.data = data; at = from; end = to ?? data.count }

        var remaining: Int { end - at }

        mutating func bytes(_ n: Int) throws -> ArraySlice<UInt8> {
            guard n >= 0, n <= remaining else { throw Failure.damaged("a chunk ends early") }
            defer { at += n }
            return data[at..<(at + n)]
        }
        mutating func u8() throws -> UInt8 { try bytes(1).first! }
        mutating func u16() throws -> Int { try bytes(2).reduce(0) { $0 << 8 | Int($1) } }
        mutating func u32() throws -> Int { try bytes(4).reduce(0) { $0 << 8 | Int($1) } }
        mutating func f64() throws -> Double { Double(bitPattern: try bytes(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }) }
        mutating func pstr() throws -> [UInt8] { Array(try bytes(Int(try u8()))) }
        mutating func utf8() throws -> String { String(decoding: try bytes(try u16()), as: UTF8.self) }
        mutating func code() throws -> String { String(decoding: try bytes(4), as: UTF8.self) }
    }

    // MARK: Writing

    public static func encode(_ s: Sprite) -> Data {
        let layerIndex = Dictionary(uniqueKeysWithValues: s.layers.enumerated().map { ($1.id, $0) })
        var body = Writer()
        body.code("IMJ ")
        body.chunk("HEAD") { w in
            w.u16(1)
            w.u16(s.size.width); w.u16(s.size.height)
            w.u16(s.layers.count); w.u16(s.frames.count)
            w.u16(s.isIndexZeroTransparent ? 1 : 0)
            w.u16(s.tileset?.tileSize.width ?? 0); w.u16(s.tileset?.tileSize.height ?? 0)
        }
        body.chunk("CLUT") { w in
            w.pstr(macRoman(s.palette.name))
            w.u16(s.palette.count)
            for c in s.palette.colors { w.u16(Int(c.r) * 257); w.u16(Int(c.g) * 257); w.u16(Int(c.b) * 257) }
        }
        body.chunk("LAYR") { w in
            for l in s.layers {
                w.u16((l.isVisible ? 1 : 0) | (l.isLocked ? 2 : 0) | (l.isTiles ? 4 : 0))
                w.pstr(macRoman(l.name))
            }
        }
        body.chunk("FRAM") { w in for f in s.frames { w.u16(ticks(f.durationMS)) } }
        if let set = s.tileset {
            body.chunk("TSET") { w in
                w.u16(set.count)
                for t in set.tiles.dropFirst() {
                    for y in 0..<t.height { w.bytes += packBits(t.pixels[(y * t.width)..<((y + 1) * t.width)]) }
                }
            }
        }
        for l in s.layers {
            for (f, frame) in s.frames.enumerated() {
                let key = CelKey(layer: l.id, frame: frame.id)
                if let cel = s.cels[key] {
                    body.chunk("CEL ") { w in
                        w.u16(layerIndex[l.id]!); w.u16(f)
                        for y in 0..<cel.height { w.bytes += packBits(cel.pixels[(y * cel.width)..<((y + 1) * cel.width)]) }
                    }
                }
                if let map = s.maps[key] {
                    body.chunk("TMAP") { w in
                        w.u16(layerIndex[l.id]!); w.u16(f)
                        w.u16(map.size.width); w.u16(map.size.height)
                        for y in 0..<map.size.height {
                            let row = (0..<map.size.width).flatMap { x -> [UInt8] in
                                let c = map[x, y]
                                return UInt16(c.tile | (c.flipY ? 1 << 14 : 0) | (c.flipX ? 1 << 15 : 0)).bigEndianBytes
                            }
                            w.bytes += packBits(row[...])
                        }
                    }
                }
            }
        }
        // Only what Mac OS Roman or ticks would lose, so plain files stay plain.
        let names = [s.palette.name] + s.layers.map(\.name)
        if names.contains(where: { string(macRoman: macRoman($0)) != $0 }) {
            body.chunk("UNAM") { w in for n in names { w.utf8(n) } }
        }
        if s.frames.contains(where: { milliseconds(ticks($0.durationMS)) != $0.durationMS }) {
            body.chunk("MSEC") { w in for f in s.frames { w.u16(f.durationMS) } }
        }
        if let t = s.tracing {
            body.chunk("TRAC") { w in
                w.f64(t.x); w.f64(t.y); w.f64(t.scale); w.f64(t.opacity)
                w.u16((t.isVisible ? 1 : 0) | (t.isAbove ? 2 : 0))
                w.pstr(Array(t.image.fileExtension.utf8.prefix(255)))
                w.utf8(t.name)
                w.bytes += t.image.data
            }
        }
        var out = Writer()
        out.code("FORM")
        out.u32(body.bytes.count)
        out.bytes += body.bytes
        return Data(out.bytes)
    }

    // MARK: Reading

    public static func decode(_ data: Data) throws -> Sprite {
        let bytes = [UInt8](data)
        var top = Reader(bytes)
        guard bytes.count >= 12, try top.code() == "FORM" else { throw Failure.notIMJ }
        let size = try top.u32()
        guard try top.code() == "IMJ " else { throw Failure.notIMJ }
        guard size >= 4, size <= bytes.count - 8 else { throw Failure.damaged("the file is cut short") }

        // Gather chunks first; HEAD decides how to read the rest.
        var chunks: [(id: String, from: Int, to: Int)] = []
        var at = 12
        while at < 8 + size {
            var r = Reader(bytes, from: at, to: 8 + size)
            let id = try r.code(), length = try r.u32()
            guard length <= r.remaining else { throw Failure.damaged("a chunk runs past the end") }
            chunks.append((id, r.at, r.at + length))
            at = r.at + length + length % 2
        }
        func only(_ id: String) throws -> Reader? {
            let found = chunks.filter { $0.id == id }
            guard found.count <= 1 else { throw Failure.damaged("more than one \(id) chunk") }
            return found.first.map { Reader(bytes, from: $0.from, to: $0.to) }
        }
        func required(_ id: String) throws -> Reader {
            guard let r = try only(id) else { throw Failure.damaged("no \(id) chunk") }
            return r
        }

        guard chunks.first?.id == "HEAD" else { throw Failure.damaged("HEAD isn't first") }
        var head = try required("HEAD")
        let version = try head.u16()
        guard version == 1 else { throw version > 1 ? Failure.newer(version) : Failure.damaged("bad version") }
        let canvas = PixelSize(try head.u16(), try head.u16())
        let layerCount = try head.u16(), frameCount = try head.u16(), flags = try head.u16()
        let tileSize = PixelSize(try head.u16(), try head.u16())
        guard canvas.isValid else { throw Failure.damaged("bad canvas size") }
        guard layerCount >= 1, frameCount >= 1 else { throw Failure.damaged("no layers or frames") }
        let hasTiles = tileSize != PixelSize(0, 0)
        guard !hasTiles || Tileset.isValid(tileSize) else { throw Failure.damaged("bad tile size") }

        // Bound the work before unpacking anything: PackBits expands up to 64 times.
        let area = canvas.width * canvas.height
        let cels = chunks.filter { $0.id == "CEL " }.count, maps = chunks.filter { $0.id == "TMAP" }.count
        guard cels <= SpriteFile.maxPixels / area, maps <= SpriteFile.maxPixels / 4 / area else { throw Failure.tooLarge }

        var clut = try required("CLUT")
        let paletteName = try clut.pstr()
        let colorCount = try clut.u16()
        guard (1...Palette.maxCount).contains(colorCount) else { throw Failure.damaged("bad palette size") }
        var colors: [RGB] = []
        for _ in 0..<colorCount {
            // Round 16-bit channels to the nearest 8 bits: value × 255 ÷ 65535.
            func channel() throws -> UInt8 { UInt8((try clut.u16() * 255 + 32767) / 65535) }
            colors.append(RGB(try channel(), try channel(), try channel()))
        }

        var layr = try required("LAYR")
        var layers: [Layer] = [], layerNames: [[UInt8]] = []
        for _ in 0..<layerCount {
            let f = try layr.u16()
            let name = try layr.pstr()
            var l = Layer(name: string(macRoman: name), isVisible: f & 1 != 0, isLocked: f & 2 != 0)
            l.isTiles = f & 4 != 0
            guard !l.isTiles || hasTiles else { throw Failure.damaged("a tile layer without tiles") }
            layers.append(l)
            layerNames.append(name)
        }

        var fram = try required("FRAM")
        var tickCounts: [Int] = []
        for _ in 0..<frameCount {
            let t = try fram.u16()
            guard (1...600).contains(t) else { throw Failure.damaged("bad frame duration") }
            tickCounts.append(t)
        }
        var durations = tickCounts.map(milliseconds)
        if var msec = try only("MSEC"), msec.remaining == 2 * frameCount {
            for i in 0..<frameCount {
                let ms = try msec.u16()
                if Frame.durationRange.contains(ms), ticks(ms) == tickCounts[i] { durations[i] = ms }
            }
        }
        let frames = durations.map { Frame(durationMS: $0) }

        var palette = Palette(name: string(macRoman: paletteName), colors: colors)
        if var unam = try only("UNAM"), let names = try? (0...layerCount).map({ _ in try unam.utf8() }), unam.remaining == 0 {
            // A newer name counts only if an older app hasn't since changed what it stands for.
            if macRoman(names[0]) == paletteName { palette.name = names[0] }
            for i in 0..<layerCount where macRoman(names[i + 1]) == layerNames[i] { layers[i].name = names[i + 1] }
        }

        var tileset: Tileset?
        if hasTiles {
            var tset = try required("TSET")
            let count = try tset.u16()
            guard (1...Tileset.maxCount(tileSize)).contains(count) else { throw Failure.damaged("bad tile count") }
            var set = Tileset(tileSize: tileSize)
            for _ in 1..<count {
                var tile: [UInt8] = []
                for _ in 0..<tileSize.height { tile += try unpackBits(&tset, count: tileSize.width) }
                set.append(IndexedBitmap(size: tileSize, pixels: tile))
            }
            tileset = set
        }

        var sprite = Sprite(size: canvas, palette: palette, isIndexZeroTransparent: flags & 1 != 0,
                            layers: layers, frames: frames, cels: [:], tileset: tileset, maps: [:], tracing: nil)
        var seen = Set<CelKey>()
        func key(_ r: inout Reader, tiles: Bool) throws -> CelKey {
            let l = try r.u16(), f = try r.u16()
            guard l < layerCount, f < frameCount else { throw Failure.damaged("a cel for a missing layer or frame") }
            guard layers[l].isTiles == tiles else { throw Failure.damaged("a cel on the wrong kind of layer") }
            let key = CelKey(layer: layers[l].id, frame: frames[f].id)
            guard seen.insert(key).inserted else { throw Failure.damaged("two cels for one layer and frame") }
            return key
        }
        for c in chunks where c.id == "CEL " {
            var r = Reader(bytes, from: c.from, to: c.to)
            let k = try key(&r, tiles: false)
            var pixels: [UInt8] = []
            pixels.reserveCapacity(area)
            for _ in 0..<canvas.height { pixels += try unpackBits(&r, count: canvas.width) }
            guard pixels.allSatisfy({ Int($0) < colorCount }) else { throw Failure.damaged("a pixel uses a missing color") }
            sprite.setCel(IndexedBitmap(size: canvas, pixels: pixels), for: k)
        }
        if let set = tileset {
            guard set.tiles.allSatisfy({ $0.pixels.allSatisfy { Int($0) < colorCount } }) else {
                throw Failure.damaged("a tile uses a missing color")
            }
            let grid = set.grid(for: canvas)
            for c in chunks where c.id == "TMAP" {
                var r = Reader(bytes, from: c.from, to: c.to)
                let k = try key(&r, tiles: true)
                guard try r.u16() == grid.width, try r.u16() == grid.height else { throw Failure.damaged("a map of the wrong size") }
                var map = TileMap(size: grid)
                for y in 0..<grid.height {
                    let row = try unpackBits(&r, count: grid.width * 2)
                    for x in 0..<grid.width {
                        let v = Int(row[2 * x]) << 8 | Int(row[2 * x + 1])
                        let tile = v & 0x0FFF
                        guard v & 0x3000 == 0, tile < set.count, tile != 0 || v == 0 else { throw Failure.damaged("a bad map cell") }
                        map[x, y] = TileCell(tile: tile, flipX: v & 0x8000 != 0, flipY: v & 0x4000 != 0)
                    }
                }
                sprite.setMap(map, for: k)
            }
        } else if chunks.contains(where: { $0.id == "TMAP" }) {
            throw Failure.damaged("a map without tiles")
        }

        // The tracing is never part of the art, so a bad one is dropped rather than refused.
        if let trac = try only("TRAC") {
            func tracing(_ r: Reader) throws -> Tracing {
                var r = r
                let x = try r.f64(), y = try r.f64(), scale = try r.f64(), opacity = try r.f64()
                let f = try r.u16()
                _ = try r.pstr()
                let name = try r.utf8()
                let image = try TracingImage(data: Data(try r.bytes(r.remaining)))
                return Tracing(image: image, name: name, x: x, y: y, scale: scale, opacity: opacity,
                               isVisible: f & 1 != 0, isAbove: f & 2 != 0)
            }
            sprite.tracing = try? tracing(trac)
        }
        return sprite
    }
}
