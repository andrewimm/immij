import Foundation
import ImmijCore

/// Tile layer and tileset commands.
extension Editor {
    func addTileLayer(tileSize: PixelSize) {
        var id: UUID?
        edit("Add Tile Layer") { id = $0.addTileLayer(above: self.layerID, tileSize: tileSize) }
        guard let id else { return }
        selectLayer(id)
        if tileIndex == 0, sprite.tileset!.count > 1 { tileIndex = 1 }
        if tool == .tracing { tool = .pencil }
        tileCanvas?.zoomToFit()
    }

    func convertToTiles(_ c: TileConversion) {
        guard sprite.layerIndex(c.layer) != nil else { return }
        edit("Convert to Tiles") { $0.convert(c) }
        selectLayer(c.layer)
        // The selection was in pixels; the stage now works in whole tiles.
        deselect()
        if tileIndex == 0, (sprite.tileset?.count ?? 0) > 1 { tileIndex = 1 }
        if tool == .tracing { tool = .pencil }
        tileCanvas?.zoomToFit()
        say("\(c.cells) cells became \(c.newTiles) new tile\(c.newTiles == 1 ? "" : "s")")
    }

    func rasterizeLayer() {
        guard layer.isTiles else { return }
        let id = layerID
        edit("Convert to Pixels") { $0.rasterizeLayer(id) }
    }

    func addTile() { insertTile("Add Tile", copying: nil) }
    func duplicateTile() { if tileIndex > 0 { insertTile("Duplicate Tile", copying: tileIndex) } }

    private func insertTile(_ name: String, copying i: Int?) {
        var new: Int?
        edit(name) { new = $0.addTile(copying: i) }
        if let new { tileIndex = new } else { say("The tileset is full") }
    }

    func removeTile(_ i: Int) {
        guard i > 0, i < sprite.tileset?.count ?? 0 else { return }
        edit("Remove Tile") { $0.removeTile(i) }
        // Keep the same tile selected where it still exists.
        if tileIndex > i || tileIndex == i && tileIndex > 1 { tileIndex -= 1 }
    }

    func moveTile(from: Int, to: Int) {
        let movable = 1..<max(1, sprite.tileset?.count ?? 0)
        guard from != to, movable.contains(from), movable.contains(to) else { return }
        let tracked = tileIndex == from
        edit("Reorder Tiles") { $0.moveTile(from: from, to: to) }
        if tracked { tileIndex = to }
    }

    func tileUse(_ i: Int) -> Int {
        let usage = sprite.tileUsage()
        return usage.indices.contains(i) ? usage[i] : 0
    }

    var canMakeUnique: Bool { isTileLayer && selection != nil }

    func makeUnique() {
        guard let selection, isTileLayer else { return }
        let key = celKey
        let cells = PixelRect(cell(at: selection.origin), cell(at: PixelPoint(selection.maxX - 1, selection.maxY - 1)))
        var fits = true
        edit("Make Unique") { fits = $0.makeUnique(cells, in: key) }
        if fits {
            // Follow the copy, ready to change it.
            let c = cells.origin, map = sprite.map(key)
            if map.bounds.contains(c), !map[c.x, c.y].isEmpty {
                tileIndex = map[c.x, c.y].tile
                focusCell = c
            }
        } else {
            say("There's no room in the tileset")
        }
    }

    func importTiles(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let other = try SpriteFile.read(wrapper: FileWrapper(url: url))
            guard let theirs = other.tileset else { return say("That document has no tiles") }
            guard theirs.tileSize == sprite.tileset?.tileSize else {
                return say("Those tiles are \(theirs.tileSize.width) × \(theirs.tileSize.height), a different size")
            }
            var added: Int?
            edit("Add Tiles") { added = $0.importTiles(from: theirs, palette: other.palette) }
            say(added.map { "Added \($0) tiles" } ?? "There's no room for those tiles")
        } catch {
            say(error.localizedDescription)
        }
    }
}
