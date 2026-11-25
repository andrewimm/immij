import Compression
import Foundation

/// The difference between two sprites, reversible in both directions.
///
/// Undo keeps these instead of whole sprites. A stroke on a 2048×2048 cel would otherwise pin
/// a 4 MB copy per step; the XOR of the touched rectangle, compressed, is typically a few KB.
public struct SpriteDelta: Sendable {
    /// Everything but pixels. Small, and its arrays are shared copy-on-write.
    private struct Shell: Sendable {
        let size: PixelSize, palette: Palette, isIndexZeroTransparent: Bool
        let layers: [Layer], frames: [Frame]
        let tracing: Tracing?

        init(_ s: Sprite) {
            size = s.size; palette = s.palette; isIndexZeroTransparent = s.isIndexZeroTransparent
            layers = s.layers; frames = s.frames; tracing = s.tracing
        }

        func sprite(_ cels: [CelKey: IndexedBitmap], _ tileset: Tileset?, _ maps: [CelKey: TileMap]) -> Sprite {
            Sprite(size: size, palette: palette, isIndexZeroTransparent: isIndexZeroTransparent,
                   layers: layers, frames: frames, cels: cels, tileset: tileset, maps: maps, tracing: tracing)
        }
    }

    private struct Packed: Sendable {
        private let data: Data
        private let count: Int
        private let isCompressed: Bool

        init(_ bytes: [UInt8]) {
            count = bytes.count
            // LZ4 is quick enough to run at the end of every stroke.
            let packed = [UInt8](unsafeUninitializedCapacity: max(64, bytes.count)) { buf, n in
                n = compression_encode_buffer(buf.baseAddress!, buf.count, bytes, bytes.count, nil, COMPRESSION_LZ4)
            }
            isCompressed = !packed.isEmpty && packed.count < bytes.count
            // Data copies to an exact-size allocation, so the oversized buffer above is freed.
            data = Data(isCompressed ? packed : bytes)
        }

        var byteCount: Int { data.count }

        var bytes: [UInt8] {
            guard isCompressed else { return [UInt8](data) }
            let out = [UInt8](unsafeUninitializedCapacity: count) { buf, n in
                n = data.withUnsafeBytes {
                    compression_decode_buffer(buf.baseAddress!, count, $0.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_LZ4)
                }
            }
            precondition(out.count == count, "undo data corrupt")
            return out
        }
    }

    private struct Patch: Sendable {
        let key: CelKey
        let rect: PixelRect
        let xor: Packed
    }

    /// Tiles changed in place are stored one by one; anything else keeps both sets, which
    /// share their unchanged tiles.
    private enum Tiles: Sendable {
        case same
        case changed([(Int, IndexedBitmap, IndexedBitmap)])
        case replaced(Tileset?, Tileset?)
    }

    private struct MapPatch: Sendable {
        let key: CelKey
        let xor: Packed
    }
    private enum Maps: Sendable {
        case patches([MapPatch])
        case replaced([CelKey: TileMap], [CelKey: TileMap])
    }

    private enum Pixels: Sendable {
        case patches([Patch])
        /// The canvas changed size, so cels can't be patched in place.
        case whole(before: [CelKey: Packed], after: [CelKey: Packed])
    }

    private let before: Shell, after: Shell
    private let pixels: Pixels
    private let tiles: Tiles
    private let maps: Maps

    public init(from old: Sprite, to new: Sprite) {
        before = Shell(old)
        after = Shell(new)
        if old.tileset == new.tileset {
            tiles = .same
        } else if let a = old.tileset, let b = new.tileset, a.tileSize == b.tileSize, a.count == b.count {
            tiles = .changed(a.tiles.indices.compactMap { a.tiles[$0] == b.tiles[$0] ? nil : ($0, a.tiles[$0], b.tiles[$0]) })
        } else {
            tiles = .replaced(old.tileset, new.tileset)
        }
        if old.grid == new.grid, let grid = old.grid {
            let blank = TileMap(size: grid)
            maps = .patches(Set(old.maps.keys).union(new.maps.keys).compactMap { key in
                let a = old.maps[key] ?? blank, b = new.maps[key] ?? blank
                return a == b ? nil : MapPatch(key: key, xor: Packed(zip(a.raw, b.raw).flatMap { ($0 ^ $1).littleEndianBytes }))
            })
        } else {
            maps = .replaced(old.maps, new.maps)
        }
        if old.size != new.size {
            pixels = .whole(before: old.cels.mapValues { Packed($0.pixels) }, after: new.cels.mapValues { Packed($0.pixels) })
            return
        }
        var patches: [Patch] = []
        let blank = IndexedBitmap(size: old.size)
        func diff(_ key: CelKey, _ a: IndexedBitmap, _ b: IndexedBitmap) {
            guard a != b, let (rect, xor) = a.xor(with: b) else { return }
            patches.append(Patch(key: key, rect: rect, xor: Packed(xor)))
        }
        for (key, a) in old.cels { diff(key, a, new.cels[key] ?? blank) }
        for (key, b) in new.cels where old.cels[key] == nil { diff(key, blank, b) }
        pixels = .patches(patches)
    }

    /// Takes the newer sprite back to the older one.
    public func reverted(from sprite: Sprite) -> Sprite { shift(sprite, to: before, isForward: false) }
    /// Takes the older sprite forward to the newer one.
    public func applied(to sprite: Sprite) -> Sprite { shift(sprite, to: after, isForward: true) }

    private func shift(_ sprite: Sprite, to shell: Shell, isForward: Bool) -> Sprite {
        var tileset = sprite.tileset
        switch tiles {
        case .same: break
        case .changed(let list): for (i, a, b) in list { tileset?.set(i, isForward ? b : a) }
        case .replaced(let a, let b): tileset = isForward ? b : a
        }
        var maps = sprite.maps
        switch self.maps {
        case .replaced(let a, let b): maps = isForward ? b : a
        case .patches(let list):
            guard let grid = tileset?.grid(for: shell.size) else { break }
            for p in list {
                let m = maps[p.key] ?? TileMap(size: grid), bytes = p.xor.bytes
                let raw = m.raw.indices.map { i -> UInt32 in
                    m.raw[i] ^ (0..<4).reduce(0) { $0 | UInt32(bytes[i * 4 + $1]) << (8 * $1) }
                }
                let next = TileMap(size: grid, raw: raw)
                maps[p.key] = next.isBlank ? nil : next
            }
        }
        switch pixels {
        case .whole(let before, let after):
            return shell.sprite((isForward ? after : before).mapValues { IndexedBitmap(size: shell.size, pixels: $0.bytes) }, tileset, maps)
        case .patches(let patches):
            var cels = sprite.cels
            for p in patches {
                var b = cels.removeValue(forKey: p.key) ?? IndexedBitmap(size: shell.size)
                b.applyXOR(p.xor.bytes, in: p.rect)
                cels[p.key] = b.isBlank ? nil : b
            }
            return shell.sprite(cels, tileset, maps)
        }
    }

    /// Approximate memory held, for tests and diagnostics.
    public var byteCount: Int {
        var n = 0
        switch pixels {
        case .patches(let p): n += p.reduce(0) { $0 + $1.xor.byteCount }
        case .whole(let a, let b): n += (Array(a.values) + Array(b.values)).reduce(0) { $0 + $1.byteCount }
        }
        if case .changed(let list) = tiles { n += list.reduce(0) { $0 + $1.1.pixels.count + $1.2.pixels.count } }
        if case .patches(let list) = maps { n += list.reduce(0) { $0 + $1.xor.byteCount } }
        return n
    }
}
