import Foundation

/// The result of cutting a pixel layer into tiles, worked out before anything changes.
public struct TileConversion: Sendable {
    public let layer: UUID
    let tileset: Tileset
    let maps: [CelKey: TileMap]
    /// Cells with something in them, over all frames.
    public let cells: Int
    public let newTiles: Int
    /// Cells drawn with a mirrored tile.
    public let mirrored: Int
    public var tiles: Int { tileset.count - 1 }

    public enum Failure: LocalizedError, Equatable {
        case tooMany(needed: Int, limit: Int)
        case notPixels
        public var errorDescription: String? {
            switch self {
            case .tooMany(let n, let limit): "This needs at least \(n) tiles, and a tileset of this size holds \(limit)."
            case .notPixels: "Only pixel layers can be converted."
            }
        }
    }
}

extension Sprite {
    /// Cuts every frame of a layer along the grid, using each distinct piece once. Pieces that
    /// match existing tiles use them. With `matchingFlips`, mirror images share a tile too.
    /// Exactly reproduces the layer. `tileSize` only matters when there's no tileset yet.
    public func tileConversion(of id: UUID, tileSize: PixelSize, matchingFlips: Bool) throws -> TileConversion {
        guard let layer = layers.first(where: { $0.id == id }), !layer.isTiles else { throw TileConversion.Failure.notPixels }
        var set = tileset ?? Tileset(tileSize: tileSize)
        let existing = set.count, w = set.tileSize.width, h = set.tileSize.height, grid = set.grid(for: size)

        var known: [IndexedBitmap: TileCell] = [:]
        /// Unmirrored first, so a symmetrical tile is never needlessly mirrored.
        func learn(_ art: IndexedBitmap, _ tile: Int) {
            for (x, y) in matchingFlips ? [(false, false), (true, false), (false, true), (true, true)] : [(false, false)] {
                var b = art
                if x { b = b.flipped(horizontally: true) }
                if y { b = b.flipped(horizontally: false) }
                if known[b] == nil { known[b] = TileCell(tile: tile, flipX: x, flipY: y) }
            }
        }
        for i in set.tiles.indices where i > 0 && !set.tiles[i].isBlank { learn(set.tiles[i], i) }

        var maps: [CelKey: TileMap] = [:]
        var cells = 0, mirrored = 0
        for frame in frames {
            let key = CelKey(layer: id, frame: frame.id)
            guard let cel = cels[key] else { continue }
            var map = TileMap(size: grid)
            for cy in 0..<grid.height {
                for cx in 0..<grid.width {
                    // Cells cut off by the canvas edge are padded with nothing.
                    var art = IndexedBitmap(size: set.tileSize)
                    art.blit(cel, at: PixelPoint(-cx * w, -cy * h))
                    if art.isBlank { continue }
                    cells += 1
                    if known[art] == nil {
                        guard let new = set.append(art) else {
                            throw TileConversion.Failure.tooMany(needed: set.count, limit: Tileset.maxCount(set.tileSize) - 1)
                        }
                        learn(art, new)
                    }
                    let c = known[art]!
                    if c.flipX || c.flipY { mirrored += 1 }
                    map[cx, cy] = c
                }
            }
            if !map.isBlank { maps[key] = map }
        }
        return TileConversion(layer: id, tileset: set, maps: maps, cells: cells, newTiles: set.count - existing, mirrored: mirrored)
    }

    public mutating func convert(_ c: TileConversion) {
        guard let layer = layers.first(where: { $0.id == c.layer }), !layer.isTiles else { return }
        for f in frames { removeCel(CelKey(layer: c.layer, frame: f.id)) }
        updateLayer(c.layer) { $0.isTiles = true }
        tileset = c.tileset
        for (key, map) in c.maps { setMap(map, for: key) }
    }
}

// MARK: - Export

/// A tileset picture and maps for game engines.
public enum TileExport {
    public enum Format: String, CaseIterable, Sendable { case tiled, csv }

    /// Every tile in order, the empty one first, so tile N is square N. Nil when too big.
    public static func sheet(_ set: Tileset, columns: Int, scale: Int) -> IndexedBitmap? {
        sheetSize(set, columns: columns, scale: scale) == nil ? nil : set.sheet(columns: columns).scaled(by: scale)
    }

    /// Nil when the picture would be too big.
    public static func sheetSize(_ set: Tileset, columns: Int, scale: Int) -> PixelSize? {
        let cols = set.usableColumns(columns), rows = (set.count + cols - 1) / cols
        let s = PixelSize(cols * set.tileSize.width * scale, rows * set.tileSize.height * scale)
        return s.isValid ? s : nil
    }

    /// Tiled's JSON map format. Pixel layers aren't included.
    public static func tiledMap(_ sprite: Sprite, frame: Int, name: String, imageName: String, columns: Int, scale: Int) throws -> Data? {
        guard let set = sprite.tileset, let grid = sprite.grid, let sheet = sheetSize(set, columns: columns, scale: scale) else { return nil }
        struct TiledSet: Encodable {
            let firstgid = 1
            let name: String, image: String
            let imagewidth: Int, imageheight: Int, tilewidth: Int, tileheight: Int, columns: Int, tilecount: Int
            let margin = 0, spacing = 0
        }
        struct TiledLayer: Encodable {
            let id: Int, name: String, width: Int, height: Int, visible: Bool, data: [UInt32]
            let type = "tilelayer"
            let opacity = 1, x = 0, y = 0
        }
        struct Map: Encodable {
            let width: Int, height: Int, tilewidth: Int, tileheight: Int, nextlayerid: Int
            let layers: [TiledLayer], tilesets: [TiledSet]
            let type = "map", version = "1.10", tiledversion = "1.10.2"
            let orientation = "orthogonal", renderorder = "right-down"
            let infinite = false
            let compressionlevel = -1, nextobjectid = 1
        }
        let layers = sprite.layers.filter(\.isTiles).enumerated().map { i, l in
            let map = sprite.map(CelKey(layer: l.id, frame: sprite.frames[frame].id))
            return TiledLayer(id: i + 1, name: l.name, width: grid.width, height: grid.height, visible: l.isVisible,
                              data: (0..<(grid.width * grid.height)).map { gid(map[$0 % grid.width, $0 / grid.width]) })
        }
        let cols = set.usableColumns(columns), w = set.tileSize.width * scale, h = set.tileSize.height * scale
        let map = Map(width: grid.width, height: grid.height, tilewidth: w, tileheight: h, nextlayerid: layers.count + 1, layers: layers,
                      tilesets: [TiledSet(name: name, image: imageName, imagewidth: sheet.width, imageheight: sheet.height,
                                          tilewidth: w, tileheight: h, columns: cols, tilecount: cols * (sheet.height / h))])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(map)
    }

    /// Tiled numbers tiles from 1, keeping 0 for empty, with flips in the top bits.
    private static func gid(_ c: TileCell) -> UInt32 {
        c.isEmpty ? 0 : UInt32(c.tile + 1) | (c.flipX ? 1 << 31 : 0) | (c.flipY ? 1 << 30 : 0)
    }
}
