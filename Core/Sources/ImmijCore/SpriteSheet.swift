import Foundation

/// Packs every frame into one image plus Aseprite-style JSON, which most engines import.
public struct SpriteSheet: Sendable {
    public enum Layout: String, CaseIterable, Sendable { case horizontal, vertical, grid }

    public struct Options: Sendable {
        public var layout: Layout
        public var columns: Int
        /// Pixels between neighbouring frames, before scaling.
        public var spacing: Int
        /// Pixels around the outside, before scaling.
        public var margin: Int
        public init(layout: Layout = .horizontal, columns: Int = 4, spacing: Int = 0, margin: Int = 0) {
            self.layout = layout; self.columns = columns; self.spacing = spacing; self.margin = margin
        }
    }

    public let image: IndexedBitmap
    public let frames: [PixelRect]

    public static func sheetSize(frame: PixelSize, count: Int, options o: Options) -> PixelSize {
        let cols = columns(count, o)
        let rows = (count + cols - 1) / cols
        return PixelSize(2 * o.margin + cols * frame.width + (cols - 1) * o.spacing,
                         2 * o.margin + rows * frame.height + (rows - 1) * o.spacing)
    }

    private static func columns(_ count: Int, _ o: Options) -> Int {
        switch o.layout {
        case .horizontal: count
        case .vertical: 1
        case .grid: min(max(1, o.columns), count)
        }
    }

    /// Nil when the sheet would exceed the maximum bitmap size.
    public init?(_ sprite: Sprite, options o: Options = Options()) {
        let f = sprite.size, count = sprite.frames.count
        let size = Self.sheetSize(frame: f, count: count, options: o)
        guard size.isValid else { return nil }
        let cols = Self.columns(count, o)
        var image = IndexedBitmap(size: size)
        frames = (0..<count).map { i in
            let r = PixelRect(x: o.margin + (i % cols) * (f.width + o.spacing),
                              y: o.margin + (i / cols) * (f.height + o.spacing),
                              width: f.width, height: f.height)
            image.blit(sprite.flattened(frame: i), at: r.origin)
            return r
        }
        self.image = image
    }

    public func json(sprite: Sprite, name: String, imageName: String, scale: Int) throws -> Data {
        struct Rect: Encodable { let x, y, w, h: Int }
        struct Size: Encodable { let w, h: Int }
        struct Entry: Encodable {
            let filename: String
            let frame: Rect
            let rotated = false
            let trimmed = false
            let spriteSourceSize: Rect
            let sourceSize: Size
            let duration: Int
        }
        struct Meta: Encodable {
            let app = "Immij"
            let version = "1.0"
            let image: String
            let format = "I8"
            let size: Size
            let scale: String
        }
        struct File: Encodable { let frames: [Entry]; let meta: Meta }

        let w = sprite.size.width * scale, h = sprite.size.height * scale
        let entries = frames.enumerated().map { i, r in
            Entry(filename: "\(name) \(i)",
                  frame: Rect(x: r.x * scale, y: r.y * scale, w: w, h: h),
                  spriteSourceSize: Rect(x: 0, y: 0, w: w, h: h),
                  sourceSize: Size(w: w, h: h),
                  duration: sprite.frames[i].durationMS)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(File(frames: entries, meta: Meta(
            image: imageName, size: Size(w: image.width * scale, h: image.height * scale), scale: "\(scale)")))
    }
}
