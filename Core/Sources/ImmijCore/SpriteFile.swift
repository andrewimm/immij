import Foundation
import Synchronization

/// The `.immij` package:
///
///     manifest.json   format version, size, layers, frames, cel list
///     palette.json    the palette on its own, so it can be reused or diffed
///     cels/*.png      one 8-bit indexed PNG per non-blank cel
///     tileset.png     every tile in one 8-bit indexed PNG, if there are tile layers
///     maps/*.csv      one grid of tile numbers per non-blank layer and frame
///     tracing/*       the tracing's original image file, if there is one
///
/// Cels are ordinary PNGs so artwork survives even without Immij. `palette.json` is the
/// authority on colour; the PLTE inside each cel is just a convenience for other viewers.
public enum SpriteFile {
    public static let currentVersion = 3
    /// Files are stamped with the oldest version that can hold them, so adding a feature only
    /// locks older apps out of documents that use it. Version 2 added tracings,
    /// version 3 tiles.
    private static func version(for sprite: Sprite) -> Int { sprite.tileset != nil ? 3 : sprite.tracing != nil ? 2 : 1 }
    /// One byte each in memory: 2 GB.
    public static let maxPixels = 2 << 30

    public enum Failure: LocalizedError {
        case missing(String), newer(Int), invalid(String), tooLarge
        /// NSDocument shows this part in its "could not be opened" alert.
        public var failureReason: String? { errorDescription }
        public var errorDescription: String? {
            switch self {
            case .missing(let s): "The document is incomplete: \(s) is missing."
            case .newer(let v): "This document was made by a newer version of Immij (format \(v))."
            case .invalid(let s): "The document is damaged: \(s)."
            case .tooLarge: "The document is too large to open."
            }
        }
    }

    fileprivate struct Manifest: Codable {
        struct Cel: Codable { let layer: UUID; let frame: UUID; let file: String }
        struct Tracing: Codable {
            let id: UUID, file: String, name: String
            let x: Double, y: Double, scale: Double, opacity: Double
            let visible: Bool, above: Bool
        }
        var version: Int
        var width: Int
        var height: Int
        var indexZeroTransparent: Bool
        var layers: [Layer]
        var frames: [Frame]
        var cels: [Cel]
        var tracing: Tracing?
        struct Tiles: Codable { let width: Int, height: Int, count: Int }
        var tiles: Tiles?
        var maps: [Cel]?
    }
    private struct Version: Codable { var version: Int }

    public static func files(for sprite: Sprite, cache: CelCache? = nil) throws -> [String: Data] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var out: [String: Data] = [:]
        var cels: [Manifest.Cel] = []
        for layer in sprite.layers {
            for frame in sprite.frames {
                guard let bitmap = sprite.cels[CelKey(layer: layer.id, frame: frame.id)] else { continue }
                let file = "\(layer.id.uuidString)_\(frame.id.uuidString).png"
                let key = CelKey(layer: layer.id, frame: frame.id)
                out["cels/" + file] = cache?.data(key, bitmap, sprite.palette)
                    ?? PNG.encode(bitmap, palette: sprite.palette, transparent: true, pack: false)
                cels.append(.init(layer: layer.id, frame: frame.id, file: file))
            }
        }
        cache?.keepOnly(sprite)
        var tiles: Manifest.Tiles?, maps: [Manifest.Cel]?
        if let set = sprite.tileset {
            tiles = .init(width: set.tileSize.width, height: set.tileSize.height, count: set.count)
            out["tileset.png"] = PNG.encode(set.sheet, palette: sprite.palette, transparent: true, pack: false)
            maps = []
            for layer in sprite.layers {
                for frame in sprite.frames {
                    guard let map = sprite.maps[CelKey(layer: layer.id, frame: frame.id)] else { continue }
                    let file = "\(layer.id.uuidString)_\(frame.id.uuidString).csv"
                    out["maps/" + file] = Data(map.csv.utf8)
                    maps?.append(.init(layer: layer.id, frame: frame.id, file: file))
                }
            }
        }
        var tracing: Manifest.Tracing?
        if let t = sprite.tracing {
            let file = "\(t.image.id.uuidString).\(t.image.fileExtension)"
            out["tracing/" + file] = t.image.data
            tracing = .init(id: t.image.id, file: file, name: t.name, x: t.x, y: t.y, scale: t.scale,
                            opacity: t.opacity, visible: t.isVisible, above: t.isAbove)
        }
        out["palette.json"] = try encoder.encode(sprite.palette)
        out["manifest.json"] = try encoder.encode(Manifest(
            version: version(for: sprite), width: sprite.size.width, height: sprite.size.height,
            indexZeroTransparent: sprite.isIndexZeroTransparent,
            layers: sprite.layers, frames: sprite.frames, cels: cels, tracing: tracing, tiles: tiles, maps: maps))
        return out
    }

    /// Everything but pixels, validated.
    struct Header {
        struct Cel { let key: CelKey; let file: String }
        fileprivate let tracing: Manifest.Tracing?
        let size: PixelSize, palette: Palette, isIndexZeroTransparent: Bool
        let layers: [Layer], frames: [Frame], cels: [Cel]
        fileprivate let tiles: Manifest.Tiles?
        let maps: [Cel]
        let grid: PixelSize?
    }

    static func header(_ file: (String) -> Data?) throws -> Header {
        func need(_ path: String) throws -> Data {
            guard let d = file(path) else { throw Failure.missing(path) }
            return d
        }
        let decoder = JSONDecoder()
        let manifestData = try need("manifest.json")
        // Check the version before the full schema: a newer manifest may not decode at all.
        let version = try decoder.decode(Version.self, from: manifestData).version
        guard version <= currentVersion else { throw Failure.newer(version) }
        let m = try decoder.decode(Manifest.self, from: manifestData)
        let palette = try decoder.decode(Palette.self, from: need("palette.json"))

        let size = PixelSize(m.width, m.height)
        guard size.isValid else { throw Failure.invalid("bad canvas size") }
        let layerIDs = Set(m.layers.map(\.id)), frameIDs = Set(m.frames.map(\.id))
        guard !m.layers.isEmpty, layerIDs.count == m.layers.count,
              !m.frames.isEmpty, frameIDs.count == m.frames.count else {
            throw Failure.invalid("bad layer or frame list")
        }
        var grid: PixelSize?
        if let t = m.tiles {
            let tileSize = PixelSize(t.width, t.height)
            guard Tileset.isValid(tileSize), (1...Tileset.maxCount(tileSize)).contains(t.count) else { throw Failure.invalid("bad tileset") }
            grid = Tileset(tileSize: tileSize).grid(for: size)
        }
        let tileLayers = Set(m.layers.filter(\.isTiles).map(\.id))
        guard tileLayers.isEmpty || grid != nil else { throw Failure.invalid("tile layer without a tileset") }
        var seen = Set<CelKey>()
        func check(_ c: Manifest.Cel, inTiles: Bool) throws -> Header.Cel {
            let key = CelKey(layer: c.layer, frame: c.frame)
            guard layerIDs.contains(c.layer), frameIDs.contains(c.frame) else { throw Failure.invalid("orphaned cel") }
            guard seen.insert(key).inserted else { throw Failure.invalid("duplicate cel") }
            guard isPlainName(c.file) else { throw Failure.invalid("bad cel name") }
            guard tileLayers.contains(c.layer) == inTiles else { throw Failure.invalid("wrong kind of layer") }
            return Header.Cel(key: key, file: c.file)
        }
        let cels = try m.cels.map { try check($0, inTiles: false) }
        let maps = try (m.maps ?? []).map { try check($0, inTiles: true) }
        if let t = m.tracing, !isPlainName(t.file) { throw Failure.invalid("bad tracing name") }
        return Header(tracing: m.tracing, size: size, palette: palette, isIndexZeroTransparent: m.indexZeroTransparent, layers: m.layers,
                      frames: m.frames.map { Frame(id: $0.id, durationMS: $0.durationMS) }, cels: cels,
                      tiles: m.tiles, maps: maps, grid: grid)
    }

    /// So a document can never point outside its own package.
    private static func isPlainName(_ s: String) -> Bool { !s.isEmpty && !s.contains("/") && !s.hasPrefix(".") }

    static func tileset(_ h: Header, _ file: (String) -> Data?) throws -> Tileset? {
        guard let t = h.tiles else { return nil }
        guard let data = file("tileset.png") else { throw Failure.missing("tileset.png") }
        let sheet = try PNG.decodeIndexed(data).bitmap
        guard sheet.pixels.allSatisfy({ Int($0) < h.palette.count }) else {
            throw Failure.invalid("a tile uses colors missing from the palette")
        }
        guard let set = Tileset(sheet: sheet, tileSize: PixelSize(t.width, t.height), count: t.count) else {
            throw Failure.invalid("the tileset doesn't match its description")
        }
        return set
    }

    static func decodeMap(_ name: String, _ h: Header, _ set: Tileset, _ file: (String) -> Data?) throws -> TileMap {
        guard let data = file("maps/" + name) else { throw Failure.missing("maps/" + name) }
        guard let map = String(data: data, encoding: .utf8).flatMap({ TileMap(csv: $0, size: set.grid(for: h.size)) }) else {
            throw Failure.invalid("unreadable tile map")
        }
        guard map.maxTile < set.count else { throw Failure.invalid("a map uses missing tiles") }
        return map
    }

    private static func tracing(_ h: Header, _ file: (String) -> Data?) throws -> Tracing? {
        guard let t = h.tracing else { return nil }
        guard let data = file("tracing/" + t.file) else { throw Failure.missing("the tracing image") }
        return Tracing(image: try TracingImage(data: data, id: t.id), name: t.name, x: t.x, y: t.y, scale: t.scale,
                       opacity: t.opacity, isVisible: t.visible, isAbove: t.above)
    }

    static func decodeCel(_ name: String, _ h: Header, _ file: (String) -> Data?) throws -> IndexedBitmap {
        guard let data = file("cels/" + name) else { throw Failure.missing("cels/" + name) }
        let bitmap = try PNG.decodeIndexed(data).bitmap
        guard bitmap.size == h.size else { throw Failure.invalid("cel size mismatch") }
        guard bitmap.pixels.allSatisfy({ Int($0) < h.palette.count }) else {
            throw Failure.invalid("cel uses colors missing from the palette")
        }
        return bitmap
    }

    public static func read(_ file: (String) -> Data?) throws -> Sprite {
        let h = try header(file)
        // Compressed cels can expand a thousandfold, so bound the total before decoding any.
        guard h.cels.count <= maxPixels / (h.size.width * h.size.height) else { throw Failure.tooLarge }
        if let g = h.grid, h.maps.count > maxPixels / 4 / (g.width * g.height) { throw Failure.tooLarge }
        let set = try tileset(h, file)
        var maps: [CelKey: TileMap] = [:]
        if let set {
            for c in h.maps {
                let map = try decodeMap(c.file, h, set, file)
                maps[c.key] = map.isBlank ? nil : map
            }
        }
        var cels: [CelKey: IndexedBitmap] = [:]
        for c in h.cels {
            let bitmap = try decodeCel(c.file, h, file)
            cels[c.key] = bitmap.isBlank ? nil : bitmap
        }
        return Sprite(size: h.size, palette: h.palette, isIndexZeroTransparent: h.isIndexZeroTransparent,
                      layers: h.layers, frames: h.frames, cels: cels, tileset: set, maps: maps, tracing: try tracing(h, file))
    }
}

/// Remembers the encoded form of each cel so an autosave only compresses what changed.
/// Costs about the document's size on disk.
public final class CelCache: Sendable {
    private struct Entry: Sendable { let bitmap: IndexedBitmap; let colors: [RGB]; let png: Data }
    private let entries = Mutex<[CelKey: Entry]>([:])

    public init() {}

    func data(_ key: CelKey, _ bitmap: IndexedBitmap, _ palette: Palette) -> Data {
        if let e = entries.withLock({ $0[key] }), e.bitmap == bitmap, e.colors == palette.colors { return e.png }
        let png = PNG.encode(bitmap, palette: palette, transparent: true, pack: false)
        entries.withLock { $0[key] = Entry(bitmap: bitmap, colors: palette.colors, png: png) }
        return png
    }

    func keepOnly(_ sprite: Sprite) {
        entries.withLock { e in e = e.filter { sprite.cels[$0.key] != nil } }
    }
}

extension SpriteFile {
    /// The package as a FileWrapper, shared by the app and anything else that writes documents.
    public static func wrapper(for sprite: Sprite, cache: CelCache? = nil) throws -> FileWrapper {
        var folders: [String: [String: FileWrapper]] = ["cels": [:]], top: [String: FileWrapper] = [:]
        for (path, data) in try files(for: sprite, cache: cache) {
            let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
            let w = FileWrapper(regularFileWithContents: data)
            if parts.count == 2 { folders[parts[0], default: [:]][parts[1]] = w } else { top[path] = w }
        }
        for (name, contents) in folders { top[name] = FileWrapper(directoryWithFileWrappers: contents) }
        return FileWrapper(directoryWithFileWrappers: top)
    }

    public static func read(wrapper: FileWrapper) throws -> Sprite { try read(lookup(wrapper)) }

    static func lookup(_ wrapper: FileWrapper) -> (String) -> Data? {
        // `fileWrappers` bridges the whole dictionary on every access, so take each one once.
        func children(_ w: FileWrapper?) -> [String: FileWrapper] { w?.isDirectory == true ? w?.fileWrappers ?? [:] : [:] }
        func contents(_ w: FileWrapper?) -> Data? { w?.isRegularFile == true ? w?.regularFileContents : nil }
        let top = children(wrapper)
        let folders = ["cels", "maps", "tracing"].reduce(into: [:]) { $0[$1] = children(top[$1]) }
        return { path in
            let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
            return parts.count == 2 ? contents(folders[parts[0]]?[parts[1]]) : contents(top[path])
        }
    }
}
