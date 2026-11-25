import Foundation

/// One square of a map: which tile, and how it's mirrored.
public struct TileCell: Hashable, Sendable {
    /// Bits 0-15 tile, 16 horizontal flip, 17 vertical flip. 18-20 are kept for a Game Boy
    /// Color palette number.
    public let raw: UInt32

    public static let empty = TileCell(tile: 0)

    init(raw: UInt32) { self.raw = raw }

    public init(tile: Int, flipX: Bool = false, flipY: Bool = false) {
        precondition((0...0xFFFF).contains(tile))
        // Mirroring nothing is nothing, so every empty cell compares equal.
        raw = tile == 0 ? 0 : UInt32(tile) | (flipX ? 1 << 16 : 0) | (flipY ? 1 << 17 : 0)
    }

    public var tile: Int { Int(raw & 0xFFFF) }
    public var flipX: Bool { raw & 1 << 16 != 0 }
    public var flipY: Bool { raw & 1 << 17 != 0 }
    public var isEmpty: Bool { raw == 0 }

    public func with(tile: Int) -> TileCell { TileCell(tile: tile, flipX: flipX, flipY: flipY) }
    public func flipped(horizontally: Bool) -> TileCell {
        TileCell(tile: tile, flipX: flipX != horizontally, flipY: flipY == horizontally)
    }
}

/// A grid of cells. To a tileset what a bitmap is to a palette.
public struct TileMap: Hashable, Sendable {
    /// In cells.
    public let size: PixelSize
    private(set) var raw: [UInt32]

    public init(size: PixelSize) {
        precondition(size.isValid)
        self.size = size
        raw = [UInt32](repeating: 0, count: size.width * size.height)
    }

    init(size: PixelSize, raw: [UInt32]) {
        precondition(size.isValid && raw.count == size.width * size.height)
        self.size = size
        self.raw = raw
    }

    public var bounds: PixelRect { size.bounds }
    public var isBlank: Bool { raw.allSatisfy { $0 == 0 } }

    public subscript(x: Int, y: Int) -> TileCell {
        get { TileCell(raw: raw[y * size.width + x]) }
        set { raw[y * size.width + x] = newValue.raw }
    }

    /// Sets every cell the mask marks. Lets any bitmap tool paint tiles.
    public mutating func paint(_ mask: IndexedBitmap, with cell: TileCell) {
        precondition(mask.size == size)
        for i in raw.indices where mask.pixels[i] != 0 { raw[i] = cell.raw }
    }

    public mutating func fill(_ rect: PixelRect, with cell: TileCell) {
        let r = rect.intersection(bounds)
        guard !r.isEmpty else { return }
        for y in r.y..<r.maxY { for x in r.x..<r.maxX { self[x, y] = cell } }
    }

    public mutating func floodFill(from start: PixelPoint, with cell: TileCell, contiguous: Bool, clip: PixelRect? = nil) {
        let area = clip.map { $0.intersection(bounds) } ?? bounds
        guard area.contains(start) else { return }
        let target = self[start.x, start.y]
        guard target != cell else { return }
        guard contiguous else {
            for y in area.y..<area.maxY { for x in area.x..<area.maxX where self[x, y] == target { self[x, y] = cell } }
            return
        }
        var stack = [start]
        while let p = stack.popLast() {
            guard area.contains(p), self[p.x, p.y] == target else { continue }
            self[p.x, p.y] = cell
            stack += [PixelPoint(p.x + 1, p.y), PixelPoint(p.x - 1, p.y), PixelPoint(p.x, p.y + 1), PixelPoint(p.x, p.y - 1)]
        }
    }

    public func cropped(to rect: PixelRect) -> TileMap {
        let r = rect.intersection(bounds)
        precondition(!r.isEmpty, "crop outside map")
        var out = TileMap(size: r.size)
        for y in 0..<r.height { for x in 0..<r.width { out[x, y] = self[r.x + x, r.y + y] } }
        return out
    }

    /// Clipped to bounds. Empty cells in the source are see-through unless `opaque`.
    public mutating func blit(_ source: TileMap, at origin: PixelPoint, opaque: Bool = false) {
        let r = source.bounds.offsetBy(origin.x, origin.y).intersection(bounds)
        guard !r.isEmpty else { return }
        for y in r.y..<r.maxY {
            for x in r.x..<r.maxX {
                let c = source[x - origin.x, y - origin.y]
                if opaque || !c.isEmpty { self[x, y] = c }
            }
        }
    }

    public func flipped(horizontally: Bool) -> TileMap {
        var out = self
        for y in 0..<size.height {
            for x in 0..<size.width {
                let c = horizontally ? self[size.width - 1 - x, y] : self[x, size.height - 1 - y]
                out[x, y] = c.flipped(horizontally: horizontally)
            }
        }
        return out
    }

    /// Applies a change of tile numbers; anything past the table becomes empty.
    public mutating func renumber(_ table: [Int]) {
        for i in raw.indices {
            let c = TileCell(raw: raw[i])
            raw[i] = c.with(tile: c.tile < table.count ? table[c.tile] : 0).raw
        }
    }

    /// 1 where a cell uses `tile`, else 0.
    public func marks(of tile: Int) -> [UInt8] { raw.map { Int($0 & 0xFFFF) == tile ? 1 : 0 } }

    public var maxTile: Int { raw.reduce(0) { max($0, Int($1 & 0xFFFF)) } }

    // MARK: Text

    /// One line per row, comma separated: a tile number, then `h` and `v` if flipped.
    public var csv: String {
        var out = ""
        for y in 0..<size.height {
            for x in 0..<size.width {
                let c = self[x, y]
                if x > 0 { out += "," }
                out += String(c.tile)
                if c.flipX { out += "h" }
                if c.flipY { out += "v" }
            }
            out += "\n"
        }
        return out
    }

    /// Strict: anything unexpected is refused rather than guessed at.
    public init?(csv: String, size: PixelSize) {
        self.init(size: size)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count == size.height else { return nil }
        for (y, line) in lines.enumerated() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count == size.width else { return nil }
            for (x, field) in fields.enumerated() {
                var f = field
                let v = f.hasSuffix("v")
                if v { f = f.dropLast() }
                let h = f.hasSuffix("h")
                if h { f = f.dropLast() }
                guard !f.isEmpty, f.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(f), n <= 0xFFFF else { return nil }
                self[x, y] = TileCell(tile: n, flipX: h, flipY: v)
            }
        }
    }
}

/// The document's tiles. Tile 0 is always empty, as palette entry 0 is always transparent.
public struct Tileset: Hashable, Sendable {
    public static let sideRange = 4...128

    /// Pixels per tile; fixed for the life of the document.
    public let tileSize: PixelSize
    public private(set) var tiles: [IndexedBitmap]

    public static func isValid(_ s: PixelSize) -> Bool { sideRange.contains(s.width) && sideRange.contains(s.height) }

    /// As many as fit in one image, which is how they're stored.
    public static func maxCount(_ s: PixelSize) -> Int {
        min(4096, (PixelSize.maxDimension / s.width) * (PixelSize.maxDimension / s.height))
    }

    public init(tileSize: PixelSize) {
        precondition(Self.isValid(tileSize))
        self.tileSize = tileSize
        tiles = [IndexedBitmap(size: tileSize)]
    }

    public var count: Int { tiles.count }
    public var isFull: Bool { count >= Self.maxCount(tileSize) }

    /// Returns the new number, or nil when full.
    @discardableResult
    public mutating func append(_ tile: IndexedBitmap) -> Int? {
        precondition(tile.size == tileSize)
        guard !isFull else { return nil }
        tiles.append(tile)
        return count - 1
    }

    public mutating func set(_ i: Int, _ tile: IndexedBitmap) {
        precondition(tile.size == tileSize)
        if i > 0 { tiles[i] = tile }
    }

    mutating func remove(at i: Int) { tiles.remove(at: i) }
    mutating func move(from: Int, to: Int) { tiles.insert(tiles.remove(at: from), at: to) }
    mutating func remap(_ table: [UInt8]) { for i in 1..<max(1, count) { tiles[i].remap(table) } }

    /// Cells needed to cover a canvas, including partly covered ones at the edges.
    public func grid(for canvas: PixelSize) -> PixelSize {
        PixelSize((canvas.width + tileSize.width - 1) / tileSize.width, (canvas.height + tileSize.height - 1) / tileSize.height)
    }

    /// Index of one pixel of a cell, honouring flips. `x` and `y` are within the cell.
    func pixel(_ c: TileCell, _ x: Int, _ y: Int) -> UInt8 {
        tiles[c.tile][c.flipX ? tileSize.width - 1 - x : x, c.flipY ? tileSize.height - 1 - y : y]
    }

    /// A tile as a cell shows it.
    public func oriented(_ c: TileCell) -> IndexedBitmap {
        var b = tiles[c.tile]
        if c.flipX { b = b.flipped(horizontally: true) }
        if c.flipY { b = b.flipped(horizontally: false) }
        return b
    }

    /// Draws a map over a bitmap, top-left aligned and clipped.
    public func draw(_ map: TileMap, onto out: inout IndexedBitmap) {
        for cy in 0..<map.size.height {
            for cx in 0..<map.size.width {
                let c = map[cx, cy]
                guard !c.isEmpty else { continue }
                out.blit(c.flipX || c.flipY ? oriented(c) : tiles[c.tile], at: PixelPoint(cx * tileSize.width, cy * tileSize.height))
            }
        }
    }

    // MARK: Storage

    static let sheetColumns = 16

    /// As asked where possible; long sets widen instead of passing the height limit.
    func usableColumns(_ wanted: Int) -> Int {
        let widest = PixelSize.maxDimension / tileSize.width, maxRows = PixelSize.maxDimension / tileSize.height
        return max(min(max(1, wanted), widest, count), (count + maxRows - 1) / maxRows)
    }

    /// Every tile in one picture.
    func sheet(columns wanted: Int) -> IndexedBitmap {
        let cols = usableColumns(wanted), rows = (count + cols - 1) / cols
        var out = IndexedBitmap(size: PixelSize(cols * tileSize.width, rows * tileSize.height))
        for (i, t) in tiles.enumerated() {
            out.blit(t, at: PixelPoint(i % cols * tileSize.width, i / cols * tileSize.height), opaque: true)
        }
        return out
    }

    /// As stored in documents.
    public var sheet: IndexedBitmap { sheet(columns: Self.sheetColumns) }

    init?(sheet: IndexedBitmap, tileSize: PixelSize, count: Int) {
        guard Self.isValid(tileSize), (1...Self.maxCount(tileSize)).contains(count),
              sheet.width % tileSize.width == 0, sheet.height % tileSize.height == 0 else { return nil }
        let cols = sheet.width / tileSize.width
        guard count <= cols * (sheet.height / tileSize.height) else { return nil }
        self.tileSize = tileSize
        tiles = (0..<count).map { i in
            sheet.cropped(to: PixelRect(x: i % cols * tileSize.width, y: i / cols * tileSize.height,
                                        width: tileSize.width, height: tileSize.height))
        }
        guard tiles[0].isBlank else { return nil }
    }
}

/// What one layer shows in one frame. Tile layers are kept as maps and only turned into pixels
/// where something needs them.
public enum LayerContent: Hashable, Sendable {
    case pixels(IndexedBitmap)
    case tiles(TileMap, Tileset)

    public subscript(x: Int, y: Int) -> UInt8 {
        switch self {
        case .pixels(let b): return b[x, y]
        case .tiles(let map, let set):
            let w = set.tileSize.width, h = set.tileSize.height
            let c = map[x / w, y / h]
            return c.isEmpty ? 0 : set.pixel(c, x % w, y % h)
        }
    }

    public func draw(onto out: inout IndexedBitmap) {
        switch self {
        case .pixels(let b): out.merge(b)
        case .tiles(let map, let set): set.draw(map, onto: &out)
        }
    }

    public func expanded(_ size: PixelSize) -> IndexedBitmap {
        if case .pixels(let b) = self { return b }
        var out = IndexedBitmap(size: size)
        draw(onto: &out)
        return out
    }
}

// MARK: - Editing

extension Sprite {
    public var grid: PixelSize? { tileset?.grid(for: size) }

    public func isTileLayer(_ id: UUID) -> Bool { layers.first { $0.id == id }?.isTiles == true }

    public func map(_ key: CelKey) -> TileMap { maps[key] ?? TileMap(size: grid ?? PixelSize(1, 1)) }

    public mutating func setMap(_ map: TileMap, for key: CelKey) {
        guard let tileset, isTileLayer(key.layer) else { return }
        precondition(map.size == grid && map.maxTile < tileset.count)
        maps[key] = map.isBlank ? nil : map
    }

    public func content(_ key: CelKey) -> LayerContent? {
        if let map = maps[key], let tileset { return .tiles(map, tileset) }
        return cels[key].map { .pixels($0) }
    }

    /// Non-blank content of visible layers, bottom to top. Shares storage with the sprite.
    public func visibleContent(frame index: Int) -> [LayerContent] {
        let frame = frames[index].id
        return layers.compactMap { $0.isVisible ? content(CelKey(layer: $0.id, frame: frame)) : nil }
    }

    public static func flatten(_ stack: [LayerContent], size: PixelSize) -> IndexedBitmap {
        guard let first = stack.first else { return IndexedBitmap(size: size) }
        var out = first.expanded(size)
        for c in stack.dropFirst() { c.draw(onto: &out) }
        return out
    }

    /// The result of a stroke: changed tiles, and the map it happened on if that changed too.
    public mutating func setTiles(_ set: Tileset, map: TileMap? = nil, for key: CelKey? = nil) {
        guard let old = tileset, set.tileSize == old.tileSize, set.count >= old.count else { return }
        tileset = set
        if let map, let key { setMap(map, for: key) }
    }

    // MARK: Layers

    /// Makes the tileset, with one blank tile ready to draw, the first time.
    @discardableResult
    public mutating func addTileLayer(above id: UUID? = nil, tileSize: PixelSize) -> UUID {
        if tileset == nil {
            var set = Tileset(tileSize: tileSize)
            set.append(IndexedBitmap(size: tileSize))
            tileset = set
        }
        let new = addLayer(above: id)
        updateLayer(new) { $0.isTiles = true; $0.name = $0.name.replacingOccurrences(of: "Layer", with: "Tiles") }
        return new
    }

    /// Turns a tile layer into ordinary pixels.
    public mutating func rasterizeLayer(_ id: UUID) {
        guard isTileLayer(id) else { return }
        let drawn = frames.compactMap { f -> (CelKey, IndexedBitmap)? in
            let key = CelKey(layer: id, frame: f.id)
            return content(key).map { (key, $0.expanded(size)) }
        }
        for f in frames { maps[CelKey(layer: id, frame: f.id)] = nil }
        updateLayer(id) { $0.isTiles = false }
        for (key, b) in drawn { setCel(b, for: key) }
    }

    // MARK: Tiles

    public func tileUsage() -> [Int] {
        var n = [Int](repeating: 0, count: tileset?.count ?? 0)
        for map in maps.values { for r in map.raw { n[Int(r & 0xFFFF)] += 1 } }
        return n
    }

    @discardableResult
    public mutating func addTile(copying i: Int? = nil) -> Int? {
        guard let set = tileset else { return nil }
        let art = i.flatMap { set.tiles.indices.contains($0) ? set.tiles[$0] : nil } ?? IndexedBitmap(size: set.tileSize)
        return tileset?.append(art)
    }

    public mutating func setTile(_ i: Int, _ art: IndexedBitmap) {
        guard let set = tileset, set.tiles.indices.contains(i), i > 0 else { return }
        tileset?.set(i, art)
    }

    private mutating func renumber(_ table: [Int]) {
        for (key, var map) in maps {
            map.renumber(table)
            maps[key] = map.isBlank ? nil : map
        }
    }

    /// Cells using it become empty.
    public mutating func removeTile(_ i: Int) {
        guard let n = tileset?.count, i > 0, i < n else { return }
        tileset?.remove(at: i)
        renumber((0..<n).map { $0 == i ? 0 : $0 > i ? $0 - 1 : $0 })
    }

    /// Reorders while the stage keeps looking the same.
    public mutating func moveTile(from: Int, to: Int) {
        guard let n = tileset?.count, from != to, (1..<n).contains(from), (1..<n).contains(to) else { return }
        var order = Array(0..<n)
        order.insert(order.remove(at: from), at: to)
        var table = [Int](repeating: 0, count: n)
        for (new, old) in order.enumerated() { table[old] = new }
        tileset?.move(from: from, to: to)
        renumber(table)
    }

    /// Gives the cells in `rect` their own copies of their tiles, one copy per tile.
    /// False when there's no room for them.
    @discardableResult
    public mutating func makeUnique(_ rect: PixelRect, in key: CelKey) -> Bool {
        guard var set = tileset else { return false }
        var m = map(key)
        let r = rect.intersection(m.bounds)
        guard !r.isEmpty else { return false }
        var copies: [Int: Int] = [:]
        for y in r.y..<r.maxY {
            for x in r.x..<r.maxX where !m[x, y].isEmpty {
                let c = m[x, y]
                if copies[c.tile] == nil {
                    guard let new = set.append(set.tiles[c.tile]) else { return false }
                    copies[c.tile] = new
                }
                m[x, y] = c.with(tile: copies[c.tile]!)
            }
        }
        tileset = set
        setMap(m, for: key)
        return true
    }

    /// Appends another document's tiles, matching colours to this palette. Returns how many
    /// were added, or nil if they're a different size or don't fit.
    public mutating func importTiles(from other: Tileset, palette theirs: Palette) -> Int? {
        guard var set = tileset, set.tileSize == other.tileSize else { return nil }
        let table: [UInt8] = (0..<256).map { i in
            i == 0 || i >= theirs.count ? 0 : theirs.colors == palette.colors ? UInt8(i) : UInt8(palette.nearestIndex(to: theirs[i]))
        }
        for var t in other.tiles.dropFirst() {
            t.remap(table)
            guard set.append(t) != nil else { return nil }
        }
        tileset = set
        return other.count - 1
    }

    /// Writes pixels drawn on the stage back through the map into tiles, so every copy of a
    /// touched tile changes. Drawing on an empty cell makes a tile for it. `before` and `after`
    /// are the layer as pixels. Nil when the tileset is full.
    public func drawingThrough(_ key: CelKey, before: IndexedBitmap, after: IndexedBitmap) -> (Tileset, TileMap)? {
        guard var set = tileset, before.size == after.size, let (rect, _) = before.xor(with: after) else { return nil }
        var m = map(key)
        let tw = set.tileSize.width, th = set.tileSize.height
        for cy in (rect.y / th)...((rect.maxY - 1) / th) {
            for cx in (rect.x / tw)...((rect.maxX - 1) / tw) {
                var art: IndexedBitmap?
                let c = m[cx, cy]
                for y in (cy * th)..<min((cy + 1) * th, before.height) {
                    for x in (cx * tw)..<min((cx + 1) * tw, before.width) where before[x, y] != after[x, y] {
                        if art == nil { art = c.isEmpty ? IndexedBitmap(size: set.tileSize) : set.tiles[c.tile] }
                        let lx = x - cx * tw, ly = y - cy * th
                        art![c.flipX ? tw - 1 - lx : lx, c.flipY ? th - 1 - ly : ly] = after[x, y]
                    }
                }
                guard let art else { continue }
                if c.isEmpty {
                    guard let new = set.append(art) else { return nil }
                    m[cx, cy] = TileCell(tile: new)
                } else {
                    set.set(c.tile, art)
                }
            }
        }
        return (set, m)
    }
}
