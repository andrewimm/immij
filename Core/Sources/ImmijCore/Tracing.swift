import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The original file behind a tracing, kept byte for byte. Identity is the ID, so comparing
/// sprites never compares megabytes of image data.
public struct TracingImage: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let data: Data
    public let fileExtension: String
    /// Upright pixel size of the original.
    public let width: Int
    public let height: Int

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }

    /// Past these the file isn't a sensible tracing, and decoding it could exhaust memory.
    public static let maxBytes = 64 << 20
    public static let maxDimension = 16_384
    public static let maxPixels = 100_000_000
    /// Decoded size limit. Ample for tracing, and bounds GPU memory at about 21 MB with mipmaps.
    public static let maxTextureDimension = 2048

    public enum Failure: LocalizedError {
        case unreadable, tooLarge
        public var failureReason: String? { errorDescription }
        public var errorDescription: String? {
            switch self {
            case .unreadable: "The image couldn't be read."
            case .tooLarge: "The image is too large to trace. The limit is \(TracingImage.maxPixels / 1_000_000) megapixels and \(TracingImage.maxBytes >> 20) MB."
            }
        }
    }

    public init(data: Data, id: UUID = UUID()) throws {
        guard data.count <= Self.maxBytes else { throw Failure.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw Failure.unreadable }
        guard w <= Self.maxDimension, h <= Self.maxDimension, w * h <= Self.maxPixels else { throw Failure.tooLarge }
        // Orientations 5 to 8 are quarter turns.
        let turned = (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        self.id = id
        self.data = data
        fileExtension = type.preferredFilenameExtension ?? "img"
        width = turned ? h : w
        height = turned ? w : h
    }

    /// Decodes upright and no larger than needed. Nil if the pixels turn out to be damaged.
    public func decoded() -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), Self.maxTextureDimension),
        ] as CFDictionary)
    }
}

/// A reference picture to draw over. Its resolution and position are independent of the
/// sprite's pixels, and it is never part of the artwork or exports.
public struct Tracing: Hashable, Sendable {
    public let image: TracingImage
    public var name: String
    /// Top-left corner in sprite pixels.
    public var x: Double { didSet { x = Self.clamp(x, Self.positionRange) } }
    public var y: Double { didSet { y = Self.clamp(y, Self.positionRange) } }
    /// Sprite pixels per image pixel.
    public var scale: Double { didSet { scale = Self.clamp(scale, Self.scaleRange) } }
    public var opacity: Double { didSet { opacity = Self.clamp(opacity, 0...1) } }
    public var isVisible: Bool
    /// In front of the artwork rather than behind it.
    public var isAbove: Bool

    public static let positionRange = -100_000.0...100_000.0
    public static let scaleRange = 0.0005...1000.0

    private static func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double {
        v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : r.lowerBound
    }

    public init(image: TracingImage, name: String, x: Double, y: Double, scale: Double,
                opacity: Double = 0.5, isVisible: Bool = true, isAbove: Bool = false) {
        self.image = image
        self.name = name
        self.x = Self.clamp(x, Self.positionRange)
        self.y = Self.clamp(y, Self.positionRange)
        self.scale = Self.clamp(scale, Self.scaleRange)
        self.opacity = Self.clamp(opacity, 0...1)
        self.isVisible = isVisible
        self.isAbove = isAbove
    }

    /// Centred and as large as fits.
    public init(image: TracingImage, name: String, fitting size: PixelSize) {
        self.init(image: image, name: name, x: 0, y: 0, scale: 1)
        fit(size)
    }

    public var width: Double { Double(image.width) * scale }
    public var height: Double { Double(image.height) * scale }

    /// Source pixels covered by one sprite pixel: 16 means a 1024 px image spans 64 pixels.
    public var sourcePixelsPerPixel: Double {
        get { 1 / scale }
        set { if newValue.isFinite, newValue > 0 { rescale(to: 1 / newValue) } }
    }

    /// Changes size about the centre, or a fixed point given in sprite pixels.
    public mutating func rescale(to newScale: Double, about fixed: (x: Double, y: Double)? = nil) {
        let f = fixed ?? (x + width / 2, y + height / 2)
        let old = scale
        scale = newScale
        x = f.x - (f.x - x) * scale / old
        y = f.y - (f.y - y) * scale / old
    }

    public mutating func center(in size: PixelSize) {
        x = (Double(size.width) - width) / 2
        y = (Double(size.height) - height) / 2
    }

    public mutating func fit(_ size: PixelSize) {
        scale = min(Double(size.width) / Double(image.width), Double(size.height) / Double(image.height))
        center(in: size)
    }

    public mutating func fill(_ size: PixelSize) {
        scale = max(Double(size.width) / Double(image.width), Double(size.height) / Double(image.height))
        center(in: size)
    }
}
