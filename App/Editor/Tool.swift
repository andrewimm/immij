import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case pencil, eraser, fill, eyedropper, line, rectangle, ellipse, select, move, tracing

    var id: Self { self }

    var name: String {
        switch self {
        case .pencil: "Pencil"
        case .eraser: "Eraser"
        case .fill: "Fill"
        case .eyedropper: "Eyedropper"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .select: "Select"
        case .move: "Move"
        case .tracing: "Adjust Tracing"
        }
    }

    var symbol: String {
        switch self {
        case .pencil: "pencil"
        case .eraser: "eraser"
        case .fill: "drop.fill"
        case .eyedropper: "eyedropper"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .select: "rectangle.dashed"
        case .move: "arrow.up.and.down.and.arrow.left.and.right"
        case .tracing: "photo"
        }
    }

    var key: Character {
        switch self {
        case .pencil: "b"
        case .eraser: "e"
        case .fill: "g"
        case .eyedropper: "i"
        case .line: "l"
        case .rectangle: "u"
        case .ellipse: "o"
        case .select: "m"
        case .move: "v"
        case .tracing: "r"
        }
    }

    var usesBrush: Bool { [.pencil, .eraser, .line].contains(self) }
    var drawsColor: Bool { [.pencil, .fill, .line, .rectangle, .ellipse].contains(self) }
    var hasFilledOption: Bool { self == .rectangle || self == .ellipse }
}
