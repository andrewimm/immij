import Foundation

/// Reads parts of a package without decoding all of it. Finder's extensions run under a tight
/// memory limit, so frames are composited a layer at a time and never held as separate cels.
public struct SpriteReader {
    let header: SpriteFile.Header
    private let file: (String) -> Data?
    private let celFiles: [CelKey: String]

    public var size: PixelSize { header.size }
    public var palette: Palette { header.palette }
    public var layers: [Layer] { header.layers }
    public var frames: [Frame] { header.frames }
    public var isIndexZeroTransparent: Bool { header.isIndexZeroTransparent }

    public init(_ file: @escaping (String) -> Data?) throws {
        header = try SpriteFile.header(file)
        self.file = file
        celFiles = Dictionary(header.cels.map { ($0.key, $0.file) }, uniquingKeysWith: { a, _ in a })
    }

    public init(wrapper: FileWrapper) throws {
        try self.init(SpriteFile.lookup(wrapper))
    }

    /// Cels that drawing `count` frames would decode: the cost of a preview.
    public func visibleCelCount(frames count: Int) -> Int {
        let visible = layers.filter(\.isVisible)
        return frames.prefix(count).reduce(0) { n, f in
            n + visible.count { celFiles[CelKey(layer: $0.id, frame: f.id)] != nil }
        }
    }

    /// Holds at most two bitmaps at once, however many layers there are.
    public func flattened(frame index: Int) throws -> IndexedBitmap {
        var out: IndexedBitmap?
        for layer in layers where layer.isVisible {
            guard let name = celFiles[CelKey(layer: layer.id, frame: frames[index].id)] else { continue }
            let cel = try SpriteFile.decodeCel(name, header, file)
            if out == nil { out = cel } else { out!.merge(cel) }
        }
        return out ?? IndexedBitmap(size: size)
    }
}
