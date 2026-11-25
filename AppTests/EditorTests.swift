import AppKit
import ImmijCore
import Testing
@testable import Immij

@MainActor
@Suite(.serialized) struct EditorTests {
    let undo: UndoManager
    let editor: Editor

    init() {
        undo = UndoManager()
        undo.groupsByEvent = false
        editor = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(16, 16))))
        editor.undoManager = undo
    }

    /// One user action, as one undo group.
    func step(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func stroke(_ points: [PixelPoint], modifiers: NSEvent.ModifierFlags = [], secondary: Bool = false) {
        step {
            editor.pointerDown(at: points[0], secondary: secondary, modifiers: modifiers)
            for p in points.dropFirst() { editor.pointerDragged(to: p, secondary: secondary, modifiers: modifiers) }
            editor.pointerUp()
        }
    }

    var pixels: IndexedBitmap { editor.sprite.cel(editor.celKey) }

    @Test func strokesCommitOnceAndUndoWhole() {
        editor.foreground = 5
        editor.pointerDown(at: PixelPoint(1, 1), secondary: false, modifiers: [])
        editor.pointerDragged(to: PixelPoint(6, 1), secondary: false, modifiers: [])
        #expect(pixels.isBlank, "document must not change mid-stroke")
        #expect(editor.scene(frame: 0, onion: false).layers[0][6, 1] == 5, "but the canvas shows it")
        editor.cancelStroke()
        #expect(pixels.isBlank)

        stroke([PixelPoint(1, 1), PixelPoint(6, 1)])
        #expect((1...6).allSatisfy { pixels[$0, 1] == 5 })
        #expect(editor.document.sprite == editor.sprite, "saves must see the committed sprite")
        undo.undo()
        #expect(pixels.isBlank && editor.document.sprite == editor.sprite)
        undo.redo()
        #expect(pixels[3, 1] == 5)
    }

    @Test func offCanvasAndLockedStrokesAreHarmless() {
        stroke([PixelPoint(-50, -3), PixelPoint(40, 90)])
        step { editor.edit("Lock") { $0.updateLayer(editor.layerID) { $0.isLocked = true } } }
        let before = editor.sprite
        for tool in Tool.allCases {
            editor.tool = tool
            stroke([PixelPoint(2, 2), PixelPoint(9, 9), PixelPoint(-9, 99)])
        }
        #expect(editor.sprite == before)
    }

    @Test func everyToolSurvivesWildDrags() {
        for tool in Tool.allCases {
            editor.tool = tool
            for m in [NSEvent.ModifierFlags(), .shift, .option] {
                stroke([PixelPoint(3, 3), PixelPoint(-30, 7), PixelPoint(99, -99), PixelPoint(4, 4)], modifiers: m)
                stroke([PixelPoint(-5, -5), PixelPoint(-9, -9)], modifiers: m, secondary: true)
            }
        }
        while undo.canUndo { undo.undo() }
        #expect(editor.sprite.cels.isEmpty)
    }

    @Test func selectionClipsDrawing() {
        editor.tool = .select
        stroke([PixelPoint(2, 2), PixelPoint(4, 4)])
        #expect(editor.selection == PixelRect(x: 2, y: 2, width: 3, height: 3))
        editor.tool = .fill
        stroke([PixelPoint(3, 3)])
        #expect(pixels.pixels.filter { $0 != 0 }.count == 9)
    }

    @Test func movingTwiceDoesNotScoopUpWhatsBeneath() {
        editor.tool = .rectangle
        editor.isFilled = true
        editor.foreground = 2
        stroke([PixelPoint(0, 0), PixelPoint(1, 1)])
        editor.foreground = 7
        stroke([PixelPoint(5, 0), PixelPoint(6, 1)])
        editor.tool = .select
        stroke([PixelPoint(0, 0), PixelPoint(1, 1)])
        editor.tool = .move
        stroke([PixelPoint(0, 0), PixelPoint(5, 0)])
        #expect(pixels[5, 0] == 2 && pixels[0, 0] == 0)
        stroke([PixelPoint(5, 0), PixelPoint(-9, 0)])
        stroke([PixelPoint(5, 0), PixelPoint(0, 0)])
        #expect(pixels[5, 0] == 7, "pixels under the first drop must reappear")
        while undo.canUndo { undo.undo() }
        #expect(editor.sprite.cels.isEmpty)
    }

    @Test func pastingMatchesColorsAcrossPalettes() {
        editor.foreground = 3
        editor.tool = .rectangle
        editor.isFilled = true
        stroke([PixelPoint(1, 1), PixelPoint(2, 2)])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        editor.pasteboard = board
        editor.copy()
        let other = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(8, 8), palette: .gray)))
        other.pasteboard = board
        other.paste()
        let want = Palette.gray.nearestIndex(to: editor.sprite.palette[3])
        #expect(Int(other.sprite.cel(other.celKey)[1, 1]) == want)
    }

    @Test func colorDragsCoalesceButNotAcrossSaves() throws {
        /// Palette values seen while undoing everything; empty test groups add no new states.
        func undoneReds() -> [UInt8] {
            var seen: [UInt8] = []
            while undo.canUndo {
                undo.undo()
                let r = editor.sprite.palette[2].r
                if seen.last != r { seen.append(r) }
            }
            return seen
        }
        let original = editor.sprite.palette[2].r
        func set(_ v: UInt8) { step { editor.setColor(RGB(v, 0, 0), at: 2) } }

        (200..<210).forEach(set)
        #expect(undoneReds().filter { $0 != 209 } == [original], "ten live color changes are one undo")

        undo.removeAllActions()
        set(201)
        _ = try editor.document.snapshot(contentType: .immijSprite)
        set(202)
        #expect(undoneReds().filter { $0 != 202 } == [201, original], "a change after a save must register, or the document looks clean")
    }

    @Test func structureUndoKeepsSessionValid() {
        step { editor.addLayer() }
        step { editor.addFrame(duplicating: true) }
        #expect(editor.frameIndex == 1)
        undo.undo()
        #expect(editor.frameIndex == 0)
        undo.undo()
        #expect(editor.sprite.layers.contains { $0.id == editor.layerID })
        editor.foreground = 23
        step { editor.edit("p") { $0.replacePalette(with: .dmg, mode: .keepIndices) } }
        #expect(editor.foreground < 4)
    }

    @Test func exportsProduceEveryFormat() throws {
        stroke([PixelPoint(1, 1), PixelPoint(9, 9)])
        step { editor.addFrame(duplicating: true) }
        for format in ExportFormat.available(for: editor.sprite) {
            let job = ExportJob(sprite: editor.sprite, format: format, frame: 0, scale: 3, sheet: .init())
            let files = try job.files(name: "x")
            #expect(files.count == (format.isFolder ? 2 : 1))
            #expect(files.allSatisfy { !$0.data.isEmpty })
        }
        let huge = ExportJob(sprite: Sprite(size: PixelSize(4096, 1)), format: .png, frame: 0, scale: 2, sheet: .init())
        #expect(throws: (any Error).self) { try huge.files(name: "x") }
    }

    @Test func coalescedEditsRedoToTheirFinalState() {
        let before = editor.sprite
        for v in 10..<20 as Range<UInt8> { step { editor.setColor(RGB(v, 0, 0), at: 2) } }
        let after = editor.sprite
        while undo.canUndo { undo.undo() }
        #expect(editor.sprite == before)
        while undo.canRedo { undo.redo() }
        #expect(editor.sprite == after)
    }

    @Test func longMixedHistoryUndoesAndRedoesExactly() {
        var states = [editor.sprite]
        for i in 0..<60 {
            editor.foreground = 1 + i % 20
            editor.tool = [.pencil, .rectangle, .ellipse, .line, .fill][i % 5]
            stroke([PixelPoint(i % 16, (i * 3) % 16), PixelPoint((i * 5) % 16, (i * 7) % 16)])
            if i % 9 == 4 { step { editor.addLayer() } }
            if i % 11 == 5 { step { editor.addFrame(duplicating: i % 2 == 0) } }
            if i % 23 == 7 { step { editor.edit("r") { $0.resizeCanvas(to: PixelSize(16 + i % 5, 16)) } } }
            if states.last != editor.sprite { states.append(editor.sprite) }
        }
        let final = editor.sprite
        while undo.canUndo { undo.undo() }
        #expect(editor.sprite == states[0] && editor.document.sprite == states[0])
        while undo.canRedo { undo.redo() }
        #expect(editor.sprite == final && editor.document.sprite == final)
    }

    @Test func closingTheWindowKeepsTheDocumentsPixels() {
        stroke([PixelPoint(1, 1), PixelPoint(6, 1)])
        let saved = editor.sprite
        editor.windowWillClose()
        #expect(editor.document.sprite == saved, "a save may still be in flight")
    }

    @Test func brushSizeClampsWithoutRecursing() {
        for (set, want) in [(5, 5), (0, 1), (-9, 1), (99, 32)] {
            editor.brushSize = set
            #expect(editor.brushSize == want)
        }
    }

    @Test func nudgingABlankSelectionOffCanvasIsSafe() {
        step { editor.addFrame(duplicating: false) }
        editor.tool = .select
        stroke([PixelPoint(1, 1), PixelPoint(4, 4)])
        for _ in 0..<30 { step { editor.nudge(1, 0) } }
        editor.selectFrame(0)
        step { editor.nudge(1, 0) }
        #expect(editor.selection == nil)
    }

    @Test func staleIndicesFromViewsAreHarmless() {
        step { editor.addFrame(duplicating: true) }
        let gone = editor.sprite.frames[1].id
        step { editor.deleteFrame() }
        #expect(editor.frameThumbnail(gone) == nil)
        #expect(editor.sprite.palette.color(at: 999) == nil)
        step { editor.moveColor(from: 1, to: 999) }
        step { editor.setColor(RGB(0, 0, 0), at: -1) }
        #expect(editor.foreground < editor.sprite.palette.count)
    }

    @Test func hugeZoomedOutShapeDragsAreCheap() {
        editor.isFilled = true
        let clock = ContinuousClock()
        for tool in [Tool.rectangle, .ellipse] {
            editor.tool = tool
            let time = clock.measure { stroke([PixelPoint(-6000, -6000), PixelPoint(5000, 5000), PixelPoint(6000, 6000)]) }
            #expect(time < .seconds(1), "\(tool) took \(time)")
        }
    }
}
