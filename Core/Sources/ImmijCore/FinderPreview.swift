import CoreGraphics
import Foundation

/// What Finder shows: thumbnails and the Quick Look page. Here rather than in the extensions
/// so it can be tested.
public enum FinderPreview {
    /// Points to draw a thumbnail at. Whole-number scaling when it nearly fills the space,
    /// because uneven pixels are obvious at small sizes; otherwise a plain aspect fit.
    public static func thumbnailSize(for art: PixelSize, in box: CGSize, scale: CGFloat) -> CGSize {
        let w = CGFloat(art.width), h = CGFloat(art.height)
        let fit = min(box.width * scale / w, box.height * scale / h)
        let whole = fit.rounded(.down)
        let used = fit >= 1 && whole / fit >= 0.8 ? whole : fit
        return CGSize(width: max(1, (w * used).rounded()) / scale, height: max(1, (h * used).rounded()) / scale)
    }

    public static func thumbnail(_ reader: SpriteReader, pixels: CGSize) throws -> CGImage {
        let flat = try reader.flattened(frame: 0)
        return ThumbnailRenderer.image([.pixels(flat)], size: reader.size, palette: reader.palette, transparent: reader.isIndexZeroTransparent,
                                       maxDimension: Int(max(pixels.width, pixels.height, 1)))
    }

    /// A plain error that survives XPC. Raw decoding errors carry coding paths that can't be
    /// archived, and replying with one aborts the extension.
    public static func portableError(_ error: any Error) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadCorruptFile.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "\(error.localizedDescription)"])
    }

    // MARK: Quick Look

    /// Beyond these, a preview shows just the first frame. Indices are a byte each.
    static let maxFlattenedPixels = 48 << 20
    static let maxDecodedPixels = 192 << 20

    public struct Page {
        public let html: String
        public let image: Data
        public let isAnimated: Bool
        public static let imageID = "sprite"
    }

    public static func page(_ reader: SpriteReader, box: CGSize) throws -> Page {
        let area = reader.size.width * reader.size.height, count = reader.frames.count
        let animates = count > 1 && count * area <= maxFlattenedPixels
            && reader.visibleCelCount(frames: count) * area <= maxDecodedPixels
        let transparent = reader.isIndexZeroTransparent
        let image: Data
        if animates {
            let frames = try reader.frames.indices.map { (bitmap: try reader.flattened(frame: $0), durationMS: reader.frames[$0].durationMS) }
            image = PNG.encodeAnimated(frames, palette: reader.palette, transparent: transparent)
        } else {
            image = PNG.encode(try reader.flattened(frame: 0), palette: reader.palette, transparent: transparent)
        }

        let w = reader.size.width, h = reader.size.height
        // Leave room for the caption below.
        let fit = min(box.width * 0.9 / CGFloat(w), (box.height - 110) * 0.95 / CGFloat(h))
        let zoom = fit >= 1 ? fit.rounded(.down) : fit
        var facts = ["\(w) × \(h)", plural(reader.layers.count, "layer"), plural(count, "frame")]
        if count > 1 {
            let ms = reader.frames.reduce(0) { $0 + $1.durationMS }
            facts.append(String(format: "%.2f s", locale: Locale(identifier: "en_US_POSIX"), Double(ms) / 1000))
            if !animates { facts.append("showing frame 1") }
        }
        let swatches = reader.palette.colors.enumerated()
            .map { i, c in i == 0 && transparent ? "<i class=t></i>" : "<i style=background:\(c.hex)></i>" }.joined()
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src cid: data:; style-src 'unsafe-inline'">
        <style>
        :root { color-scheme: light dark; --a: #fff; --b: #ededed; }
        @media (prefers-color-scheme: dark) { :root { --a: #404040; --b: #333; } }
        html, body { height: 100%; margin: 0; }
        body { font: 12px -apple-system; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; }
        img { width: \(Int((CGFloat(w) * zoom).rounded(.up)))px; max-width: 94vw; height: auto; image-rendering: pixelated;
              background: repeating-conic-gradient(var(--b) 0 25%, var(--a) 0 50%) 0 0 / 16px 16px; }
        p { margin: 0; opacity: .7; }
        div { display: flex; flex-wrap: wrap; justify-content: center; max-width: 80vw; max-height: 56px; overflow: hidden; }
        i { width: 14px; height: 14px; }
        .t { background: linear-gradient(to bottom right, #fff 45%, #f33 45% 55%, #fff 55%); box-shadow: inset 0 0 0 1px #8886; }
        </style></head><body>
        <img src="cid:\(Page.imageID)" alt="">
        <p>\(facts.joined(separator: " &nbsp;·&nbsp; "))</p>
        <div title="\(escaped(reader.palette.name))">\(swatches)</div>
        </body></html>
        """
        return Page(html: html, image: image, isAnimated: animates)
    }

    private static func plural(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    /// Palette names come from the document, so they're untrusted.
    private static func escaped(_ s: String) -> String {
        s.reduce(into: "") { out, c in
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(c)
            }
        }
    }
}
