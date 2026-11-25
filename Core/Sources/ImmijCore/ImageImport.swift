import CoreGraphics
import Foundation
import ImageIO

/// Turns ordinary images into sprites without guessing: either the colours fit losslessly
/// or the import fails with a reason.
public enum ImageImport {
    public enum Failure: LocalizedError {
        case unreadable, tooLarge, tooManyColors, partialAlpha
        public var errorDescription: String? {
            switch self {
            case .unreadable: "The image couldn't be read."
            case .tooLarge: "The image is larger than \(PixelSize.maxDimension) pixels on a side."
            case .tooManyColors: "The image has more than 255 colors, so it can't be indexed without loss."
            case .partialAlpha: "The image has partly transparent pixels, which indexed sprites can't represent."
            }
        }
    }

    public static func sprite(from data: Data, name: String) throws -> Sprite {
        // Indexed PNGs whose transparency already follows our convention keep their exact indices.
        if let d = try? PNG.decodeIndexed(data), d.alpha.first == 0, d.alpha.dropFirst().allSatisfy({ $0 == 255 }) {
            return build(d.bitmap, Palette(name: name, colors: d.colors))
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        let size = PixelSize(image.width, image.height)
        guard size.isValid else { throw Failure.tooLarge }
        var rgba = [UInt8](repeating: 0, count: size.width * size.height * 4)
        let drawn = rgba.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: size.width, height: size.height,
                                      bitsPerComponent: 8, bytesPerRow: size.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.setBlendMode(.copy)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
            return true
        }
        guard drawn else { throw Failure.unreadable }

        var colors = [RGB(0, 0, 0)]
        var lookup: [RGB: UInt8] = [:]
        var pixels: [UInt8] = []
        pixels.reserveCapacity(size.width * size.height)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            switch rgba[i + 3] {
            case 0: pixels.append(0)
            case 255:
                let c = RGB(rgba[i], rgba[i + 1], rgba[i + 2])
                if let index = lookup[c] {
                    pixels.append(index)
                } else {
                    guard colors.count < Palette.maxCount else { throw Failure.tooManyColors }
                    lookup[c] = UInt8(colors.count)
                    pixels.append(UInt8(colors.count))
                    colors.append(c)
                }
            default: throw Failure.partialAlpha
            }
        }
        return build(IndexedBitmap(size: size, pixels: pixels), Palette(name: name, colors: colors))
    }

    private static func build(_ bitmap: IndexedBitmap, _ palette: Palette) -> Sprite {
        var s = Sprite(size: bitmap.size, palette: palette)
        s.setCel(bitmap, for: CelKey(layer: s.layers[0].id, frame: s.frames[0].id))
        return s
    }
}
