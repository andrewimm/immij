import Foundation

/// An opaque sRGB colour. Transparency is a property of index 0, not of colours, which is
/// what keeps flattened art losslessly indexed.
public struct RGB: Hashable, Sendable, Codable {
    public var r: UInt8, g: UInt8, b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }

    public init?(hex: String) {
        var s = Substring(hex.trimmingCharacters(in: .whitespaces))
        if s.hasPrefix("#") { s = s.dropFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit), let v = UInt32(s, radix: 16) else { return nil }
        self.init(UInt8(v >> 16), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let v = RGB(hex: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "bad colour \(s)")
        }
        self = v
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }

    /// "Redmean" weighted distance: cheap and much closer to perception than plain RGB.
    public func distance(to o: RGB) -> Int {
        let rm = (Int(r) + Int(o.r)) / 2
        let dr = Int(r) - Int(o.r), dg = Int(g) - Int(o.g), db = Int(b) - Int(o.b)
        return (((512 + rm) * dr * dr) >> 8) + 4 * dg * dg + (((767 - rm) * db * db) >> 8)
    }
}

public struct Palette: Hashable, Sendable, Codable {
    public static let maxCount = 256

    public var name: String
    /// 1...256 colours; entry 0 is the transparent/backdrop slot.
    public private(set) var colors: [RGB]

    public init(name: String, colors: [RGB]) {
        self.name = name
        self.colors = Array(colors.prefix(Self.maxCount))
        if self.colors.isEmpty { self.colors = [RGB(0, 0, 0)] }
    }

    private enum CodingKeys: String, CodingKey { case name, colors }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let colors = try c.decode([RGB].self, forKey: .colors)
        guard (1...Self.maxCount).contains(colors.count) else {
            throw DecodingError.dataCorruptedError(forKey: .colors, in: c, debugDescription: "palette needs 1 to 256 colours")
        }
        self.init(name: try c.decode(String.self, forKey: .name), colors: colors)
    }

    public var count: Int { colors.count }

    public subscript(index: Int) -> RGB {
        get { colors[index] }
        set { colors[index] = newValue }
    }

    /// For views, which SwiftUI may evaluate once more with an index that has just gone away.
    public func color(at index: Int) -> RGB? { colors.indices.contains(index) ? colors[index] : nil }

    /// Returns the new index, or nil when full.
    @discardableResult
    public mutating func append(_ color: RGB) -> Int? {
        guard count < Self.maxCount else { return nil }
        colors.append(color)
        return count - 1
    }

    mutating func remove(at index: Int) { colors.remove(at: index) }
    mutating func move(from: Int, to: Int) { colors.insert(colors.remove(at: from), at: to) }

    /// Nearest drawable colour, never the transparent slot unless it is the only one.
    public func nearestIndex(to color: RGB) -> Int {
        (1..<max(count, 1)).min { colors[$0].distance(to: color) < colors[$1].distance(to: color) } ?? 0
    }
}

extension Palette {
    private static func make(_ name: String, _ hex: [String]) -> Palette {
        Palette(name: name, colors: hex.compactMap(RGB.init(hex:)))
    }

    public static let standard = make("Immij 24", [
        "000000",
        "14121D", "3A3547", "6B6579", "A39DAB", "D8D3D6", "FBF7EF",
        "5A1A33", "A32B3B", "DE5246", "F4935A", "FBD07A",
        "173A34", "24694A", "4FA05A", "A5CF6B",
        "1B2558", "2B55A5", "3F97D6", "8BDDE8",
        "452063", "8A3F97", "D273AE", "F5BFC1",
    ])
    public static let dmg = make("Game Boy", ["E0F0C0", "88B068", "386850", "102028"])
    public static let gray: Palette = {
        let ramp = (0..<16).map { step -> RGB in
            let v = UInt8(step * 17)
            return RGB(v, v, v)
        }
        return Palette(name: "Grayscale 16", colors: [RGB(0, 0, 0)] + ramp)
    }()

    public static let builtIns: [Palette] = [.standard, .dmg, .gray]
}

/// Interchange with other tools.
public enum PaletteText {
    public enum Failure: LocalizedError {
        case unrecognised
        case tooMany(Int)
        public var errorDescription: String? {
            switch self {
            case .unrecognised: "This isn't a palette Immij can read (GPL, JASC PAL, hex list, or Immij JSON)."
            case .tooMany(let n): "The palette has \(n) colors; Immij supports up to 256."
            }
        }
    }

    /// Reads GIMP `.gpl`, JASC `.pal`, plain hex lists, or Immij palette JSON.
    /// Colours keep their file order, so entry 0 becomes the transparent slot.
    public static func parse(_ data: Data, fallbackName: String) throws -> Palette {
        if let p = try? JSONDecoder().decode(Palette.self, from: data) { return p }
        guard let text = String(data: data, encoding: .utf8) else { throw Failure.unrecognised }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        var name = fallbackName
        var colors: [RGB] = []

        func triple(_ line: String) -> RGB? {
            let n = line.split(whereSeparator: \.isWhitespace).prefix(3).compactMap { UInt8($0) }
            return n.count == 3 ? RGB(n[0], n[1], n[2]) : nil
        }

        if lines.first == "GIMP Palette" {
            for line in lines.dropFirst() {
                if line.hasPrefix("Name:") { name = line.dropFirst(5).trimmingCharacters(in: .whitespaces) }
                else if let c = triple(line) { colors.append(c) }
            }
        } else if lines.first == "JASC-PAL" {
            colors = lines.dropFirst(3).compactMap(triple)
        } else {
            for line in lines where !line.isEmpty && !line.hasPrefix(";") {
                guard let c = RGB(hex: line) else { throw Failure.unrecognised }
                colors.append(c)
            }
        }
        guard !colors.isEmpty else { throw Failure.unrecognised }
        guard colors.count <= Palette.maxCount else { throw Failure.tooMany(colors.count) }
        return Palette(name: name, colors: colors)
    }

    public static func gpl(_ p: Palette) -> String {
        "GIMP Palette\nName: \(p.name)\nColumns: 8\n#\n"
            + p.colors.map { "\($0.r) \($0.g) \($0.b)\t\($0.hex)\n" }.joined()
    }

    public static func hexList(_ p: Palette) -> String {
        p.colors.map { $0.hex.dropFirst().lowercased() + "\n" }.joined()
    }
}
