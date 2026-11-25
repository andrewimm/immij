import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension IndexedBitmap {
    /// RGBA copy for thumbnails, the pasteboard, and true-colour exports.
    public func cgImage(palette: Palette, transparent: Bool) -> CGImage {
        var rgba: [UInt8] = []
        rgba.reserveCapacity(pixels.count * 4)
        for p in pixels {
            if p == 0 && transparent {
                rgba += [0, 0, 0, 0]
            } else {
                let c = Int(p) < palette.count ? palette[Int(p)] : RGB(255, 0, 255)
                rgba += [c.r, c.g, c.b, 255]
            }
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(rgba) as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

/// Small previews, sampled straight from a layer stack without flattening or expanding it.
public enum ThumbnailRenderer {
    public static func image(_ stack: [IndexedBitmap], size: PixelSize, palette: Palette, transparent: Bool, maxDimension: Int) -> CGImage {
        let longest = max(size.width, size.height)
        let w = longest <= maxDimension ? size.width : max(1, size.width * maxDimension / longest)
        let h = longest <= maxDimension ? size.height : max(1, size.height * maxDimension / longest)
        var rgba = Data(count: w * h * 4)
        rgba.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            var o = 0
            for y in 0..<h {
                let sy = (2 * y + 1) * size.height / (2 * h)
                for x in 0..<w {
                    let sx = (2 * x + 1) * size.width / (2 * w)
                    var index = 0
                    for b in stack.reversed() where index == 0 { index = Int(b[sx, sy]) }
                    if index != 0 || !transparent {
                        let c = index < palette.count ? palette[index] : RGB(255, 0, 255)
                        out[o] = c.r; out[o + 1] = c.g; out[o + 2] = c.b; out[o + 3] = 255
                    }
                    o += 4
                }
            }
        }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: rgba as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

public enum TrueColorFormat: Sendable {
    case png, tiff

    public func encode(_ image: CGImage) -> Data? {
        let type: UTType = self == .png ? .png : .tiff
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        // LZW (5) keeps TIFF lossless but small.
        let props = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary
        CGImageDestinationAddImage(dest, image, self == .tiff ? props : nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
