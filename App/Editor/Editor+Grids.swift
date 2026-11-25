import Foundation
import ImmijCore

/// Which grid lines are drawn. Remembered for every window and between launches.
struct Grids: OptionSet, Equatable {
    let rawValue: Int
    /// Tile edges on the stage, while a tile layer is selected.
    static let stageTiles = Grids(rawValue: 1 << 0)
    /// A grid of any chosen size, while a pixel layer is selected. Off unless asked for, since
    /// most sprites have no tiles.
    static let stageGuides = Grids(rawValue: 1 << 1)
    static let stagePixels = Grids(rawValue: 1 << 2)
    /// Tile edges between a tile and its surroundings in the tile pane.
    static let paneTiles = Grids(rawValue: 1 << 3)
    static let panePixels = Grids(rawValue: 1 << 4)

    static let standard: Grids = [.stageTiles, .stagePixels, .paneTiles, .panePixels]
    private static let key = "grids"

    static func load(_ defaults: UserDefaults) -> Grids {
        (defaults.object(forKey: key) as? Int).map(Grids.init) ?? standard
    }

    func save(_ defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}

extension Editor {
    private func shows(_ g: Grids) -> Bool { grids.contains(g) }
    private func show(_ g: Grids, _ on: Bool) {
        // Asking for one grid while all are hidden means wanting to see it, and only it.
        if hidesGrids {
            hidesGrids = false
            grids = on ? g : grids.subtracting(g)
        } else if on {
            grids.insert(g)
        } else {
            grids.remove(g)
        }
    }
    private func isOn(_ g: Grids) -> Bool { !hidesGrids && shows(g) }

    /// The one that applies to the selected layer.
    private var stageGridOption: Grids { isTileLayer ? .stageTiles : .stageGuides }

    var showsStageGrid: Bool { get { isOn(stageGridOption) } set { show(stageGridOption, newValue) } }
    var showsStagePixels: Bool { get { isOn(.stagePixels) } set { show(.stagePixels, newValue) } }
    var showsPaneGrid: Bool { get { isOn(.paneTiles) } set { show(.paneTiles, newValue) } }
    var showsPanePixels: Bool { get { isOn(.panePixels) } set { show(.panePixels, newValue) } }
    /// Everything at once, for a clean look, without forgetting which were on.
    var showsGrids: Bool { get { !hidesGrids } set { hidesGrids = !newValue } }

    /// Spacing of the lines to draw on the stage, if any.
    var stageGridSize: PixelSize? {
        guard showsStageGrid else { return nil }
        return isTileLayer ? sprite.tileset?.tileSize : PixelSize(tileSize, tileSize)
    }
}
