import Foundation
import Synchronization

/// The `.immij` package:
///
///     manifest.json   format version, size, layers, frames, cel list
///     palette.json    the palette on its own, so it can be reused or diffed
///     cels/*.png      one 8-bit indexed PNG per non-blank cel
///     tracing/*       the tracing's original image file, if there is one
///
/// Cels are ordinary PNGs so artwork survives even without Immij. `palette.json` is the
/// authority on colour; the PLTE inside each cel is just a convenience for other viewers.
public enum SpriteFile {
    public static let currentVersion = 2
    /// Files are stamped with the oldest version that can hold them, so adding a feature only
    /// locks older apps out of documents that use it. Version 2 added tracings.
    private static func version(for sprite: Sprite) -> Int { sprite.tracing == nil ? 1 : 2 }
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
            layers: sprite.layers, frames: sprite.frames, cels: cels, tracing: tracing))
        return out
    }

    /// Everything but pixels, validated.
    struct Header {
        struct Cel { let key: CelKey; let file: String }
        fileprivate let tracing: Manifest.Tracing?
        let size: PixelSize, palette: Palette, isIndexZeroTransparent: Bool
        let layers: [Layer], frames: [Frame], cels: [Cel]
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
        var seen = Set<CelKey>()
        let cels = try m.cels.map { c in
            let key = CelKey(layer: c.layer, frame: c.frame)
            guard layerIDs.contains(c.layer), frameIDs.contains(c.frame) else { throw Failure.invalid("orphaned cel") }
            guard seen.insert(key).inserted else { throw Failure.invalid("duplicate cel") }
            guard isPlainName(c.file) else { throw Failure.invalid("bad cel name") }
            return Header.Cel(key: key, file: c.file)
        }
        if let t = m.tracing, !isPlainName(t.file) { throw Failure.invalid("bad tracing name") }
        return Header(tracing: m.tracing, size: size, palette: palette, isIndexZeroTransparent: m.indexZeroTransparent, layers: m.layers,
                      frames: m.frames.map { Frame(id: $0.id, durationMS: $0.durationMS) }, cels: cels)
    }

    /// So a document can never point outside its own package.
    private static func isPlainName(_ s: String) -> Bool { !s.isEmpty && !s.contains("/") && !s.hasPrefix(".") }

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
        var cels: [CelKey: IndexedBitmap] = [:]
        for c in h.cels {
            let bitmap = try decodeCel(c.file, h, file)
            cels[c.key] = bitmap.isBlank ? nil : bitmap
        }
        return Sprite(size: h.size, palette: h.palette, isIndexZeroTransparent: h.isIndexZeroTransparent,
                      layers: h.layers, frames: h.frames, cels: cels, tracing: try tracing(h, file))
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
        let folders = ["cels": children(top["cels"]), "tracing": children(top["tracing"])]
        return { path in
            let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
            return parts.count == 2 ? contents(folders[parts[0]]?[parts[1]]) : contents(top[path])
        }
    }
}
