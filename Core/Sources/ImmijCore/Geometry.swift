public struct PixelPoint: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
}

public struct PixelSize: Hashable, Codable, Sendable {
    public var width: Int
    public var height: Int
    public init(_ width: Int, _ height: Int) { self.width = width; self.height = height }

    /// Guards every allocation sized from user or file input.
    public static let maxDimension = 4096
    public var isValid: Bool {
        (1...Self.maxDimension).contains(width) && (1...Self.maxDimension).contains(height)
    }
    public var bounds: PixelRect { PixelRect(x: 0, y: 0, width: width, height: height) }
}

public struct PixelRect: Hashable, Sendable {
    public var x: Int, y: Int, width: Int, height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// The inclusive rectangle spanned by two pixels, in any order.
    public init(_ a: PixelPoint, _ b: PixelPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y),
                  width: abs(a.x - b.x) + 1, height: abs(a.y - b.y) + 1)
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var origin: PixelPoint { PixelPoint(x, y) }
    public var size: PixelSize { PixelSize(width, height) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func contains(_ p: PixelPoint) -> Bool {
        p.x >= x && p.x < maxX && p.y >= y && p.y < maxY
    }

    public func intersection(_ o: PixelRect) -> PixelRect {
        let left = max(x, o.x), top = max(y, o.y)
        return PixelRect(x: left, y: top,
                         width: max(0, min(maxX, o.maxX) - left),
                         height: max(0, min(maxY, o.maxY) - top))
    }

    public func offsetBy(_ dx: Int, _ dy: Int) -> PixelRect {
        PixelRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}
