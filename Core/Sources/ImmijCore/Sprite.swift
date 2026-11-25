import Foundation

public struct Layer: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var name: String
    public var isVisible: Bool
    public var isLocked: Bool
    /// Holds a map of tiles rather than pixels.
    public internal(set) var isTiles = false

    public init(id: UUID = UUID(), name: String, isVisible: Bool = true, isLocked: Bool = false) {
        self.id = id; self.name = name; self.isVisible = isVisible; self.isLocked = isLocked
    }

    private enum CodingKeys: String, CodingKey { case id, name, isVisible, isLocked, isTiles }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        isVisible = try c.decode(Bool.self, forKey: .isVisible)
        isLocked = try c.decode(Bool.self, forKey: .isLocked)
        isTiles = try c.decodeIfPresent(Bool.self, forKey: .isTiles) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(isVisible, forKey: .isVisible)
        try c.encode(isLocked, forKey: .isLocked)
        if isTiles { try c.encode(true, forKey: .isTiles) }
    }
}

public struct Frame: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var durationMS: Int

    public static let durationRange = 10...10_000

    public init(id: UUID = UUID(), durationMS: Int = 100) {
        self.id = id
        self.durationMS = min(max(durationMS, Self.durationRange.lowerBound), Self.durationRange.upperBound)
    }
}

public struct CelKey: Hashable, Sendable {
    public let layer: UUID
    public let frame: UUID
    public init(layer: UUID, frame: UUID) { self.layer = layer; self.frame = frame }
}

/// The whole document: a palette, a stack of layers, a run of frames, and a sparse grid of
/// cels where they cross. Blank cels are simply absent.
public struct Sprite: Hashable, Sendable {
    public private(set) var size: PixelSize
    public var palette: Palette
    /// When false, index 0 shows palette entry 0 as a solid backdrop in views and exports.
    public var isIndexZeroTransparent: Bool
    /// Bottom to top.
    public private(set) var layers: [Layer]
    public private(set) var frames: [Frame]
    public private(set) var cels: [CelKey: IndexedBitmap]
    /// Shared by every tile layer. Nil until the first one is added.
    public internal(set) var tileset: Tileset?
    /// Contents of tile layers. Blank maps are absent, like blank cels.
    public internal(set) var maps: [CelKey: TileMap] = [:]
    /// A picture to draw over. Not artwork: never flattened or exported.
    public var tracing: Tracing?

    public init(size: PixelSize, palette: Palette = .standard) {
        precondition(size.isValid)
        self.size = size
        self.palette = palette
        isIndexZeroTransparent = true
        layers = [Layer(name: "Layer 1")]
        frames = [Frame()]
        cels = [:]
    }

    /// Used by the decoder, which has already validated its input.
    init(size: PixelSize, palette: Palette, isIndexZeroTransparent: Bool,
         layers: [Layer], frames: [Frame], cels: [CelKey: IndexedBitmap], tileset: Tileset? = nil, maps: [CelKey: TileMap] = [:], tracing: Tracing?) {
        self.tracing = tracing; self.tileset = tileset; self.maps = maps
        self.size = size; self.palette = palette
        self.isIndexZeroTransparent = isIndexZeroTransparent
        self.layers = layers; self.frames = frames; self.cels = cels
    }

    // MARK: Cels

    public func cel(_ key: CelKey) -> IndexedBitmap { cels[key] ?? IndexedBitmap(size: size) }

    public mutating func setCel(_ bitmap: IndexedBitmap, for key: CelKey) {
        precondition(bitmap.size == size)
        guard !isTileLayer(key.layer) else { return }
        cels[key] = bitmap.isBlank ? nil : bitmap
    }

    mutating func removeCel(_ key: CelKey) { cels[key] = nil }

    /// Visible layers merged top-down. Stays indexed: no blending is involved.
    public func flattened(frame index: Int) -> IndexedBitmap {
        Self.flatten(visibleContent(frame: index), size: size)
    }

    public static func flatten(_ stack: [IndexedBitmap], size: PixelSize) -> IndexedBitmap {
        guard var out = stack.first else { return IndexedBitmap(size: size) }
        for b in stack.dropFirst() { out.merge(b) }
        return out
    }

    // MARK: Layers

    public func layerIndex(_ id: UUID) -> Int? { layers.firstIndex { $0.id == id } }

    /// Inserts above `id`, or on top.
    @discardableResult
    public mutating func addLayer(above id: UUID? = nil) -> UUID {
        let names = Set(layers.map(\.name))
        let n = (layers.count + 1..<Int.max).first { !names.contains("Layer \($0)") }!
        let layer = Layer(name: "Layer \(n)")
        let at = id.flatMap(layerIndex).map { $0 + 1 } ?? layers.count
        layers.insert(layer, at: at)
        return layer.id
    }

    @discardableResult
    public mutating func duplicateLayer(_ id: UUID) -> UUID? {
        guard let i = layerIndex(id) else { return nil }
        var copy = Layer(name: layers[i].name + " copy")
        copy.isVisible = layers[i].isVisible
        copy.isTiles = layers[i].isTiles
        layers.insert(copy, at: i + 1)
        for f in frames {
            let from = CelKey(layer: id, frame: f.id), to = CelKey(layer: copy.id, frame: f.id)
            cels[to] = cels[from]
            maps[to] = maps[from]
        }
        return copy.id
    }

    public mutating func removeLayer(_ id: UUID) {
        guard layers.count > 1, let i = layerIndex(id) else { return }
        layers.remove(at: i)
        for f in frames {
            cels[CelKey(layer: id, frame: f.id)] = nil
            maps[CelKey(layer: id, frame: f.id)] = nil
        }
    }

    public mutating func mergeDown(_ id: UUID) {
        // Tiles can merge into pixels, but not the other way round.
        guard let i = layerIndex(id), i > 0, !layers[i - 1].isTiles else { return }
        let below = layers[i - 1].id
        for f in frames {
            guard let top = content(CelKey(layer: id, frame: f.id)) else { continue }
            let key = CelKey(layer: below, frame: f.id)
            var merged = cel(key)
            top.draw(onto: &merged)
            setCel(merged, for: key)
        }
        removeLayer(id)
    }

    public mutating func updateLayer(_ id: UUID, _ change: (inout Layer) -> Void) {
        if let i = layerIndex(id) { change(&layers[i]) }
    }

    /// `to` is the layer's final index.
    public mutating func moveLayer(_ id: UUID, to: Int) {
        guard let i = layerIndex(id), layers.indices.contains(to) else { return }
        layers.insert(layers.remove(at: i), at: to)
    }

    // MARK: Frames

    @discardableResult
    public mutating func addFrame(after index: Int, duplicating: Bool) -> Int {
        let frame = Frame(durationMS: frames[index].durationMS)
        if duplicating {
            for l in layers {
                let from = CelKey(layer: l.id, frame: frames[index].id), to = CelKey(layer: l.id, frame: frame.id)
                cels[to] = cels[from]
                maps[to] = maps[from]
            }
        }
        frames.insert(frame, at: index + 1)
        return index + 1
    }

    public mutating func removeFrame(at index: Int) {
        guard frames.count > 1, frames.indices.contains(index) else { return }
        let f = frames.remove(at: index)
        for l in layers {
            cels[CelKey(layer: l.id, frame: f.id)] = nil
            maps[CelKey(layer: l.id, frame: f.id)] = nil
        }
    }

    public mutating func moveFrame(from: Int, to: Int) {
        guard frames.indices.contains(from), frames.indices.contains(to) else { return }
        frames.insert(frames.remove(at: from), at: to)
    }

    public mutating func setDuration(_ ms: Int, frame index: Int) {
        frames[index] = Frame(id: frames[index].id, durationMS: ms)
    }

    // MARK: Canvas

    /// Resizes without resampling. `anchor` is 0, 0.5 or 1 per axis.
    public mutating func resizeCanvas(to newSize: PixelSize, anchorX: Double = 0, anchorY: Double = 0) {
        precondition(newSize.isValid)
        var origin = PixelPoint(Int((Double(newSize.width - size.width) * anchorX).rounded(.down)),
                                Int((Double(newSize.height - size.height) * anchorY).rounded(.down)))
        if let t = tileset?.tileSize {
            // Everything shifts by whole tiles, so layers stay lined up with the grid.
            func whole(_ v: Int, _ n: Int) -> Int { Int((Double(v) / Double(n)).rounded(.down)) * n }
            origin = PixelPoint(whole(origin.x, t.width), whole(origin.y, t.height))
        }
        let old = cels
        size = newSize
        if let set = tileset {
            let grid = set.grid(for: newSize), oldMaps = maps
            maps = [:]
            for (key, map) in oldMaps {
                var m = TileMap(size: grid)
                m.blit(map, at: PixelPoint(origin.x / set.tileSize.width, origin.y / set.tileSize.height))
                setMap(m, for: key)
            }
        }
        cels = [:]
        for (key, bitmap) in old {
            var b = IndexedBitmap(size: newSize)
            b.blit(bitmap, at: origin)
            setCel(b, for: key)
        }
        // Stay lined up with the artwork.
        tracing?.x += Double(origin.x)
        tracing?.y += Double(origin.y)
    }

    // MARK: Palette edits that move pixels

    private mutating func remapAll(_ table: [UInt8]) {
        tileset?.remap(table)
        for (key, var bitmap) in cels {
            bitmap.remap(table)
            setCel(bitmap, for: key)
        }
    }

    /// Removes a colour, sending its pixels to the nearest remaining one.
    public mutating func removeColor(at index: Int) {
        guard index > 0, index < palette.count else { return }
        let removed = palette[index]
        palette.remove(at: index)
        let target = UInt8(palette.nearestIndex(to: removed))
        remapAll((0..<256).map { i in
            i == index ? target : UInt8(i > index ? i - 1 : i)
        })
    }

    /// Reorders a colour while keeping the artwork looking the same.
    public mutating func moveColor(from: Int, to: Int) {
        guard from > 0, to > 0, from < palette.count, to < palette.count, from != to else { return }
        var order = Array(0..<256)
        order.insert(order.remove(at: from), at: to)
        var table = [UInt8](repeating: 0, count: 256)
        for (new, old) in order.enumerated() { table[old] = UInt8(new) }
        palette.move(from: from, to: to)
        remapAll(table)
    }

    public enum PaletteReplacement: Sendable {
        /// Pixels keep their numbers and take on the new colours.
        case keepIndices
        /// Pixels move to whichever new colour looks closest.
        case matchColors
    }

    public mutating func replacePalette(with new: Palette, mode: PaletteReplacement) {
        let old = palette
        palette = new
        remapAll((0..<256).map { i in
            guard i > 0 else { return 0 }
            switch mode {
            case .matchColors where i < old.count:
                return UInt8(new.nearestIndex(to: old[i]))
            default:
                return UInt8(min(i, new.count - 1))
            }
        })
    }
}
