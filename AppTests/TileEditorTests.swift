import AppKit
import ImmijCore
import Metal
import SwiftUI
import Testing
@testable import Immij

@MainActor
@Suite(.serialized) struct TileEditorTests {
    let undo = UndoManager()
    let editor: Editor

    init() {
        undo.groupsByEvent = false
        editor = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(32, 24))))
        editor.undoManager = undo
        step { editor.addTileLayer(tileSize: PixelSize(8, 8)) }
    }

    func step(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func stroke(_ points: [(Int, Int)], in pane: Editor.Pane = .stage, secondary: Bool = false, modifiers: NSEvent.ModifierFlags = []) {
        step {
            editor.pointerDown(at: PixelPoint(points[0].0, points[0].1), in: pane, secondary: secondary, modifiers: modifiers)
            for p in points.dropFirst() { editor.pointerDragged(to: PixelPoint(p.0, p.1), secondary: secondary, modifiers: modifiers) }
            editor.pointerUp()
        }
    }

    var map: TileMap { editor.sprite.map(editor.celKey) }
    var flat: IndexedBitmap { editor.sprite.flattened(frame: 0) }

    @Test func addingATileLayerIsReadyToUse() {
        #expect(editor.isTileLayer && editor.tileIndex == 1 && editor.sprite.tileset?.count == 2)
        undo.undo()
        #expect(!editor.isTileLayer && editor.sprite.tileset == nil && editor.tileIndex == 0)
        undo.redo()
        #expect(editor.sprite.tileset?.count == 2)
    }

    @Test func placingThenEditingATileUpdatesTheStageLive() {
        stroke([(1, 1), (17, 1)]) // Cells 0 to 2 of the top row.
        #expect((0...2).allSatisfy { map[$0, 0] == TileCell(tile: 1) } && map[3, 0].isEmpty)
        #expect(flat.isBlank)
        editor.foreground = 5
        editor.pointerDown(at: PixelPoint(3, 4), in: .tile, secondary: false, modifiers: [])
        let stage = editor.scene(frame: 0, onion: false).layers[0]
        #expect(stage[3, 4] == 5 && stage[11, 4] == 5 && stage[19, 4] == 5, "every copy shows the stroke before it's finished")
        #expect(flat.isBlank, "and the document is unchanged until it is")
        editor.cancelStroke()
        stroke([(3, 4)], in: .tile)
        #expect(flat[3, 4] == 5 && flat[19, 4] == 5 && editor.document.sprite == editor.sprite)
        undo.undo()
        #expect(flat.isBlank && map[2, 0].tile == 1)
    }

    @Test func everyStageToolWorksInTiles() {
        editor.tool = .rectangle
        editor.isFilled = true
        stroke([(9, 9), (30, 20)])
        #expect(map[1, 1].tile == 1 && map[3, 2].tile == 1 && map[0, 1].isEmpty)
        editor.tool = .eraser
        stroke([(10, 10)])
        #expect(map[1, 1].isEmpty)
        editor.tool = .fill
        editor.stampFlipX = true
        stroke([(1, 1)])
        #expect(map[0, 0] == TileCell(tile: 1, flipX: true) && map[1, 1] == TileCell(tile: 1, flipX: true) && !map[3, 2].flipX)
        editor.tool = .pencil
        stroke([(1, 1)], secondary: true)
        #expect(map[0, 0].isEmpty, "the other button erases")
    }

    @Test func pickingTakesTheTileAndItsFlips() {
        step { editor.addTile() }
        editor.stampFlipY = true
        stroke([(9, 1)])
        editor.tileIndex = 1
        editor.stampFlipY = false
        stroke([(10, 2)], modifiers: .option)
        #expect(editor.tileIndex == 2 && editor.stampFlipY && !editor.stampFlipX && editor.focusCell == PixelPoint(1, 0))
        stroke([(30, 20)], modifiers: .option)
        #expect(editor.tileIndex == 2, "picking an empty cell changes nothing")
    }

    @Test func stageSelectionsSnapAndNeverClipTheTilePane() {
        editor.tool = .select
        stroke([(9, 3), (18, 4)])
        #expect(editor.selection == PixelRect(x: 8, y: 0, width: 16, height: 8))
        editor.tool = .fill
        stroke([(9, 1)])
        #expect(map[1, 0].tile == 1 && map[2, 0].tile == 1 && map[0, 0].isEmpty)
        editor.foreground = 4
        stroke([(0, 0)], in: .tile)
        #expect(editor.sprite.tileset?.tiles[1].pixels.allSatisfy { $0 == 4 } == true)
        editor.tool = .select
        stroke([(1, 1), (4, 4)], in: .tile)
        #expect(editor.selection == PixelRect(x: 8, y: 0, width: 16, height: 8), "the tile pane doesn't select")
    }

    @Test func movingTilesRestoresWhatWasUnderneath() {
        stroke([(1, 1)])
        step { editor.addTile() }
        stroke([(17, 1)])
        editor.tool = .select
        stroke([(1, 1), (2, 2)])
        editor.tool = .move
        stroke([(1, 1), (17, 1)])
        #expect(map[0, 0].isEmpty && map[2, 0].tile == 1)
        stroke([(17, 1), (25, 9)])
        #expect(map[2, 0].tile == 2 && map[3, 1].tile == 1, "the tile beneath reappears")
        step { editor.nudge(0, 1) }
        #expect(map[3, 2].tile == 1 && map[3, 1].isEmpty)
    }

    @Test func commandsFollowTheActivePane() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        editor.pasteboard = board
        editor.foreground = 3
        stroke([(1, 2)], in: .tile)
        step { editor.flip(horizontally: true) }
        #expect(editor.sprite.tileset?.tiles[1][6, 2] == 3)
        step { editor.nudge(1, 0) }
        #expect(editor.sprite.tileset?.tiles[1][7, 2] == 3)
        step { editor.copy() }
        step { editor.addTile() }
        editor.activePane = .tile
        step { editor.paste() }
        #expect(editor.sprite.tileset?.tiles[2][7, 2] == 3)
        editor.tileIndex = 1
        editor.tool = .pencil
        stroke([(1, 1), (9, 1)])
        step { editor.flip(horizontally: true) }
        #expect(map[3, 0] == TileCell(tile: 1, flipX: true) && map[0, 0].isEmpty, "on the stage it flips the map")
        editor.selectAll()
        editor.copy()
        step { editor.deleteSelection() }
        #expect(map.isBlank)
        step { editor.paste() }
        #expect(map[3, 0] == TileCell(tile: 1, flipX: true))
    }

    @Test func drawOnStageReachesEveryCopyAndMakesTiles() {
        stroke([(1, 1)])
        editor.stampFlipX = true
        stroke([(9, 1)])
        editor.drawsOnStage = true
        editor.foreground = 6
        stroke([(2, 3)])
        #expect(flat[2, 3] == 6 && flat[13, 3] == 6, "mirrored in the flipped copy")
        #expect(editor.sprite.tileset?.count == 2)
        stroke([(22, 18), (26, 18)])
        #expect(editor.sprite.tileset?.count == 4 && (22...26).allSatisfy { flat[$0, 18] == 6 }, "two empty cells became tiles")
        undo.undo()
        #expect(editor.sprite.tileset?.count == 2 && map[2, 2].isEmpty, "as one undo step")
    }

    @Test func makeUniqueDetachesTheSelection() {
        stroke([(1, 1), (30, 1)])
        editor.tool = .select
        stroke([(9, 1), (10, 2)])
        step { editor.makeUnique() }
        #expect(map[1, 0].tile == 2 && map[0, 0].tile == 1 && editor.tileIndex == 2 && editor.focusCell == PixelPoint(1, 0))
        editor.tool = .pencil
        editor.foreground = 9
        stroke([(0, 0)], in: .tile)
        #expect(flat[8, 0] == 9 && flat[0, 0] == 0)
    }

    @Test func tilePaneShowsSurroundings() throws {
        editor.foreground = 2
        stroke([(0, 0)], in: .tile)
        step { editor.addTile() }
        editor.foreground = 7
        stroke([(7, 7)], in: .tile)
        stroke([(1, 1)])  // Tile 2 at cell 0,0.
        editor.tileIndex = 1
        stroke([(9, 1)])  // Tile 1 at cell 1,0, beside it.
        editor.tileContext = .repeating
        var shown = try #require(editor.tileScene)
        #expect(shown.scene.size == PixelSize(24, 24) && shown.scene.layers[0][0, 0] == 2 && shown.scene.layers[0][16, 16] == 2)
        editor.tileContext = .stage
        shown = try #require(editor.tileScene)
        #expect(shown.scene.layers[0][7, 15] == 7, "its left neighbour's corner")
        #expect(shown.scene.layers[0][8, 8] == 2 && shown.scene.layers[0][16, 16] == 0)
        editor.stampFlipX = true
        stroke([(9, 1)])
        shown = try #require(editor.tileScene)
        #expect(shown.scene.layers[0][8, 8] == 2, "the tile itself is never mirrored")
        #expect(shown.scene.layers[0][16, 15] == 7, "so its neighbour appears on the other side")
        editor.tileContext = .none
        #expect(editor.tileScene?.scene.size == PixelSize(8, 8))
    }

    @Test func tileZeroIsNeverDrawn() {
        editor.tileIndex = 0
        stroke([(2, 2)], in: .tile)
        step { editor.deleteSelection() }
        step { editor.removeTile(0) }
        #expect(editor.sprite.tileset?.tiles[0].isBlank == true && editor.sprite.tileset?.count == 2)
        #expect(editor.notice != nil)
    }

    @Test func lockedLayersProtectTilesToo() {
        step { editor.edit("lock") { $0.updateLayer(editor.layerID) { $0.isLocked = true } } }
        let before = editor.sprite
        for tool in Tool.allCases {
            editor.tool = tool
            stroke([(1, 1), (20, 20)])
            stroke([(1, 1), (5, 5)], in: .tile)
        }
        #expect(editor.sprite == before)
    }

    @Test func highlightMarksEveryCopy() throws {
        stroke([(1, 1), (30, 1)])
        editor.isPointerInTilePane = true
        let h = try #require(editor.tileHighlight)
        #expect(h.map.marks(of: h.tile).filter { $0 == 1 }.count == 4)
        editor.isPointerInTilePane = false
        #expect(editor.tileHighlight == nil)
        editor.drawsOnStage = true
        editor.hover = PixelPoint(2, 20)
        #expect(editor.tileHighlight == nil, "nothing under the pointer")
        editor.hover = PixelPoint(2, 2)
        #expect(editor.tileHighlight?.tile == 1)
    }

    @Test func ghostPreviewsPlacementOnTheCanvasOnly() {
        editor.foreground = 8
        stroke([(0, 0)], in: .tile)
        editor.hover = PixelPoint(9, 9)
        #expect(editor.scene(frame: 0, onion: true).layers.first?[8, 8] == 8)
        #expect(editor.scene(frame: 0, onion: false).layers.isEmpty, "not in the preview")
        #expect(map.isBlank)
    }

    @Test func exportsMatchWhatTheStageShows() throws {
        editor.foreground = 5
        stroke([(1, 1), (6, 6)], in: .tile)
        editor.stampFlipY = true
        stroke([(1, 1), (30, 20)])
        let shown = editor.scene(frame: 0, onion: false).layers[0]
        #expect(shown == flat)
        let png = try ExportJob(sprite: editor.sprite, format: .png, frame: 0, scale: 1, sheet: .init()).files(name: "x")[0].data
        #expect(try PNG.decodeIndexed(png).bitmap == flat)
    }

    @Test func liveViewsSurviveTilesComingAndGoing() async {
        let host = NSHostingView(rootView: HStack {
            TilesPanel(editor: editor)
            EditorArea(editor: editor)
        })
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        w.orderBack(nil)
        defer { w.close() }
        func settle() async { try? await Task.sleep(for: .milliseconds(50)) }
        await settle()
        #expect(editor.tileCanvas != nil)
        for _ in 0..<6 { step { editor.addTile() }; await settle() }
        for _ in 0..<5 { step { editor.removeTile(editor.tileIndex) }; await settle() }
        while undo.canUndo { undo.undo(); await settle() }
        #expect(!editor.isTileLayer)
        while undo.canRedo { undo.redo(); await settle() }
        step { editor.rasterizeLayer() }
        await settle()
        #expect(!editor.isTileLayer && editor.activePane == .stage)
    }

    @Test func convertingALayerIsLosslessAndOneUndo() throws {
        editor.selectLayer(editor.sprite.layers[0].id)
        editor.tool = .ellipse
        editor.foreground = 4
        stroke([(2, 2), (29, 21)])
        editor.selectAll()
        let before = editor.sprite, look = flat
        let c = try before.tileConversion(of: editor.layerID, tileSize: PixelSize(8, 8), matchingFlips: true)
        step { editor.convertToTiles(c) }
        #expect(editor.isTileLayer && flat == look && editor.selection == nil && editor.document.sprite == editor.sprite)
        editor.tool = .pencil
        editor.tileIndex = map[0, 0].tile
        stroke([(0, 0)], in: .tile)
        #expect(flat != look)
        undo.undo()
        undo.undo()
        #expect(editor.sprite == before && !editor.isTileLayer)
        undo.redo()
        #expect(flat == look && editor.isTileLayer)
    }

    @Test func tileExportsAreCompleteAndConsistent() throws {
        editor.foreground = 5
        stroke([(1, 1), (6, 6)], in: .tile)
        stroke([(1, 1), (30, 20)])
        step { editor.addFrame(duplicating: true) }
        step { editor.deleteSelection() }
        func names(_ f: TileExport.Format, all: Bool) throws -> [String] {
            try ExportJob(sprite: editor.sprite, format: .tiles, frame: 0, scale: 2, sheet: .init(), mapFormat: f, allFrames: all).files(name: "x").map(\.name)
        }
        #expect(try names(.tiled, all: false) == ["x_tiles.png", "x.tmj"])
        #expect(try names(.tiled, all: true) == ["x_tiles.png", "x_01.tmj", "x_02.tmj"])
        #expect(try names(.csv, all: true) == ["x_tiles.png", "x_map1_01.csv", "x_map1_02.csv"])
        let csv = try ExportJob(sprite: editor.sprite, format: .tiles, frame: 0, scale: 1, sheet: .init(), mapFormat: .csv).files(name: "x")[1].data
        #expect(TileMap(csv: String(decoding: csv, as: UTF8.self), size: PixelSize(4, 3)) == editor.sprite.map(CelKey(layer: editor.layerID, frame: editor.sprite.frames[0].id)))
        let plain = Sprite(size: PixelSize(8, 8))
        #expect(!ExportFormat.available(for: plain).contains(.tiles) && ExportFormat.available(for: editor.sprite).contains(.tiles))
        let impossible = ExportJob(sprite: plain, format: .tiles, frame: 0, scale: 1, sheet: .init())
        #expect(!impossible.outputSize.isValid)
        #expect(throws: (any Error).self) { try impossible.files(name: "x") }
    }

    /// Its own settings, so the test can't disturb anyone's.
    func gridEditor(_ suite: String, tiles: Bool) -> (Editor, UserDefaults) {
        let defaults = UserDefaults(suiteName: suite)!
        var sprite = Sprite(size: PixelSize(32, 32))
        if tiles { sprite.addTileLayer(tileSize: PixelSize(8, 8)) }
        return (Editor(document: SpriteDocument(sprite: sprite), viewDefaults: defaults), defaults)
    }

    @Test func gridsTurnOffSeparatelyAndAreRemembered() {
        let suite = "grids-\(UUID().uuidString)"
        let (e, defaults) = gridEditor(suite, tiles: true)
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(e.isTileLayer && e.stageGridSize == PixelSize(8, 8) && e.showsPaneGrid && e.showsStagePixels && e.showsPanePixels)
        e.showsStageGrid = false
        #expect(e.stageGridSize == nil && e.showsPaneGrid && e.showsStagePixels && e.showsPanePixels, "only the stage's lines")
        e.showsPanePixels = false
        let (again, _) = gridEditor(suite, tiles: true)
        #expect(again.stageGridSize == nil && !again.showsPanePixels && again.showsPaneGrid)
    }

    @Test func tileAndPixelLayersKeepTheirOwnStageGrid() {
        let suite = "grids-\(UUID().uuidString)"
        let (e, defaults) = gridEditor(suite, tiles: true)
        defer { defaults.removePersistentDomain(forName: suite) }
        e.selectLayer(e.sprite.layers[0].id)
        #expect(!e.isTileLayer && e.stageGridSize == nil, "off until asked for on pixel layers")
        e.tileSize = 16
        e.showsStageGrid = true
        #expect(e.stageGridSize == PixelSize(16, 16))
        e.showsStageGrid = false
        e.selectLayer(e.sprite.layers[1].id)
        #expect(e.stageGridSize == PixelSize(8, 8), "and turning that off leaves the tile grid alone")
    }

    @Test func hidingAllGridsRemembersWhichWereOn() {
        let suite = "grids-\(UUID().uuidString)"
        let (e, defaults) = gridEditor(suite, tiles: true)
        defer { defaults.removePersistentDomain(forName: suite) }
        e.showsPaneGrid = false
        e.showsGrids = false
        #expect(e.stageGridSize == nil && !e.showsStagePixels && !e.showsPanePixels)
        e.showsGrids = true
        #expect(e.stageGridSize != nil && !e.showsPaneGrid && e.showsStagePixels)
        e.showsGrids = false
        e.showsPanePixels = true
        #expect(e.showsGrids && e.showsPanePixels && e.stageGridSize == nil, "asking for one shows just that one")
    }

    /// The lines themselves, not just the settings.
    @Test func hiddenGridsDrawNothing() throws {
        let scene = RenderScene(size: PixelSize(32, 32), layers: [], palette: .dmg, isIndexZeroTransparent: false)
        func render(_ overlay: RenderOverlay) -> Set<[UInt8]> {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: 256, height: 256, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .shared
            let t = Renderer.device.makeTexture(descriptor: d)!
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = t
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            Renderer.render(scene, overlay: overlay, viewport: RenderViewport(origin: .zero, scale: 8, contentScale: 1, isDark: false),
                            layers: TextureStack(), pass: pass, present: nil)!.waitUntilCompleted()
            var out = [UInt8](repeating: 0, count: 256 * 256 * 4)
            out.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: 1024, from: MTLRegionMake2D(0, 0, 256, 256), mipmapLevel: 0) }
            return Set(stride(from: 0, to: out.count, by: 4).map { Array(out[$0..<($0 + 4)]) })
        }
        #expect(render(RenderOverlay()).count == 1)
        #expect(render(RenderOverlay(pixelGrid: true)).count > 1)
        #expect(render(RenderOverlay(tileSize: PixelSize(8, 8))).count > 1)
    }
}
