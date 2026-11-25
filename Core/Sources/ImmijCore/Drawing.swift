/// Rasterisation. Everything takes an optional clip so selections constrain all tools alike.
public enum Raster {
    /// Bresenham, inclusive of both ends.
    public static func line(_ a: PixelPoint, _ b: PixelPoint) -> [PixelPoint] {
        var points: [PixelPoint] = []
        let dx = abs(b.x - a.x), dy = -abs(b.y - a.y)
        let sx = a.x < b.x ? 1 : -1, sy = a.y < b.y ? 1 : -1
        var err = dx + dy, p = a
        while true {
            points.append(p)
            if p == b { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; p.x += sx }
            if e2 <= dx { err += dx; p.y += sy }
        }
        return points
    }

    public static func rectangle(_ r: PixelRect, filled: Bool) -> [PixelPoint] {
        guard !r.isEmpty else { return [] }
        var out: [PixelPoint] = []
        for y in r.y..<r.maxY {
            let edgeRow = y == r.y || y == r.maxY - 1
            for x in r.x..<r.maxX where filled || edgeRow || x == r.x || x == r.maxX - 1 {
                out.append(PixelPoint(x, y))
            }
        }
        return out
    }

    /// Ellipse inscribed in `r`, symmetric for both odd and even sizes.
    public static func ellipse(_ r: PixelRect, filled: Bool) -> [PixelPoint] {
        guard !r.isEmpty else { return [] }
        func inside(_ i: Int, _ j: Int) -> Bool {
            guard i >= 0, j >= 0, i < r.width, j < r.height else { return false }
            // Doubled coordinates keep the centre integral for even sizes.
            let dx = Double(2 * i + 1 - r.width) / Double(r.width)
            let dy = Double(2 * j + 1 - r.height) / Double(r.height)
            return dx * dx + dy * dy <= 1
        }
        var out: [PixelPoint] = []
        for j in 0..<r.height {
            for i in 0..<r.width where inside(i, j) {
                let interior = inside(i - 1, j) && inside(i + 1, j) && inside(i, j - 1) && inside(i, j + 1)
                if filled || !interior { out.append(PixelPoint(r.x + i, r.y + j)) }
            }
        }
        return out
    }

    /// Drops the corner of each L-shaped step, giving clean one-pixel diagonals.
    public static func pixelPerfect(_ path: [PixelPoint]) -> [PixelPoint] {
        var out: [PixelPoint] = []
        for p in path {
            if p == out.last { continue }
            if out.count >= 2 {
                let a = out[out.count - 2], corner = out[out.count - 1]
                let isL = (a.x == corner.x || a.y == corner.y)
                    && (p.x == corner.x || p.y == corner.y)
                    && a.x != p.x && a.y != p.y
                    && abs(a.x - p.x) == 1 && abs(a.y - p.y) == 1
                if isL { out.removeLast() }
            }
            out.append(p)
        }
        return out
    }

    /// The area covered by a square brush centred (rounding up-left) on `p`.
    public static func brushRect(at p: PixelPoint, size: Int) -> PixelRect {
        PixelRect(x: p.x - (size - 1) / 2, y: p.y - (size - 1) / 2, width: size, height: size)
    }
}

extension IndexedBitmap {
    public mutating func stamp(_ points: [PixelPoint], brush: Int = 1, index: UInt8, clip: PixelRect? = nil) {
        let area = clip.map { $0.intersection(bounds) } ?? bounds
        guard !area.isEmpty else { return }
        for p in points {
            if brush == 1 {
                if area.contains(p) { self[p] = index }
            } else {
                fill(Raster.brushRect(at: p, size: brush).intersection(area), with: index)
            }
        }
    }

    private func area(_ clip: PixelRect?) -> PixelRect { clip.map { $0.intersection(bounds) } ?? bounds }

    private mutating func fillSpan(_ left: Int, _ right: Int, y: Int, index: UInt8, in area: PixelRect) {
        let l = max(left, area.x), r = min(right, area.maxX - 1)
        guard l <= r else { return }
        for x in l...r { self[x, y] = index }
    }

    /// Same pixels as `Raster.rectangle`, but costs only what's visible: a drag while zoomed
    /// out can describe a shape thousands of times bigger than the canvas.
    public mutating func drawRectangle(_ r: PixelRect, filled: Bool, index: UInt8, clip: PixelRect? = nil) {
        let area = area(clip), visible = r.intersection(area)
        guard !visible.isEmpty else { return }
        for y in visible.y..<visible.maxY {
            if filled || y == r.y || y == r.maxY - 1 {
                fillSpan(r.x, r.maxX - 1, y: y, index: index, in: area)
            } else {
                fillSpan(r.x, r.x, y: y, index: index, in: area)
                fillSpan(r.maxX - 1, r.maxX - 1, y: y, index: index, in: area)
            }
        }
    }

    /// Same pixels as `Raster.ellipse`, a row at a time and only for visible rows.
    public mutating func drawEllipse(_ r: PixelRect, filled: Bool, index: UInt8, clip: PixelRect? = nil) {
        let area = area(clip), visible = r.intersection(area)
        guard !visible.isEmpty else { return }
        /// Columns covered on row `j`, relative to `r`; nil when the row is empty.
        func span(_ j: Int) -> (Int, Int)? {
            guard j >= 0, j < r.height else { return nil }
            let dy = Double(2 * j + 1 - r.height) / Double(r.height)
            func inside(_ i: Int) -> Bool {
                let dx = Double(2 * i + 1 - r.width) / Double(r.width)
                return dx * dx + dy * dy <= 1
            }
            let half = (max(0, 1 - dy * dy)).squareRoot()
            var left = min(max(Int((Double(r.width) * (1 - half) - 1) / 2), 0), r.width - 1)
            // The square root may land a pixel off; settle on the exact test.
            while left > 0, inside(left - 1) { left -= 1 }
            while left < (r.width + 1) / 2, !inside(left) { left += 1 }
            guard left <= r.width - 1 - left, inside(left) else { return nil }
            return (left, r.width - 1 - left)
        }
        for y in visible.y..<visible.maxY {
            let j = y - r.y
            guard let (left, right) = span(j) else { continue }
            guard !filled, let above = span(j - 1), let below = span(j + 1) else {
                fillSpan(r.x + left, r.x + right, y: y, index: index, in: area)
                continue
            }
            let innerLeft = max(left + 1, above.0, below.0), innerRight = min(right - 1, above.1, below.1)
            if innerLeft > innerRight {
                fillSpan(r.x + left, r.x + right, y: y, index: index, in: area)
            } else {
                fillSpan(r.x + left, r.x + innerLeft - 1, y: y, index: index, in: area)
                fillSpan(r.x + innerRight + 1, r.x + right, y: y, index: index, in: area)
            }
        }
    }

    /// Scanline flood fill. Non-contiguous mode replaces every matching pixel.
    public mutating func floodFill(from start: PixelPoint, index: UInt8, contiguous: Bool = true, clip: PixelRect? = nil) {
        let area = clip.map { $0.intersection(bounds) } ?? bounds
        guard area.contains(start) else { return }
        let target = self[start]
        guard target != index else { return }

        guard contiguous else {
            for y in area.y..<area.maxY {
                for x in area.x..<area.maxX where self[x, y] == target { self[x, y] = index }
            }
            return
        }

        var stack = [start]
        while let p = stack.popLast() {
            guard self[p] == target else { continue }
            var left = p.x, right = p.x
            while left > area.x, self[left - 1, p.y] == target { left -= 1 }
            while right < area.maxX - 1, self[right + 1, p.y] == target { right += 1 }
            for x in left...right { self[x, p.y] = index }
            for y in [p.y - 1, p.y + 1] where y >= area.y && y < area.maxY {
                var x = left
                while x <= right {
                    if self[x, y] == target {
                        stack.append(PixelPoint(x, y))
                        while x <= right, self[x, y] == target { x += 1 }
                    } else {
                        x += 1
                    }
                }
            }
        }
    }
}
