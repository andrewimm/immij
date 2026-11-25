import AppKit
import ImmijCore
import SwiftUI
import Testing
@testable import Immij

/// Bugs that only show up with real views in a real window.
@MainActor
@Suite(.serialized) struct WindowTests {
    let editor: Editor
    let undo = UndoManager()

    init() {
        editor = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(16, 16))))
        undo.groupsByEvent = false
        editor.undoManager = undo
    }

    func window(_ view: NSView) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = view
        w.orderBack(nil)
        return w
    }

    /// Gives SwiftUI a chance to re-evaluate what changed.
    func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

    @Test func removingFramesAndColorsUnderLiveViewsIsSafe() async {
        let host = NSHostingView(rootView: VStack {
            FrameTimeline(editor: editor)
            PalettePanel(editor: editor)
        })
        let w = window(host)
        defer { w.close() }
        func step(_ body: () -> Void) async {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
            await settle()
        }
        for _ in 0..<8 { await step { editor.addFrame(duplicating: true) } }
        for _ in 0..<5 { await step { editor.deleteFrame() } }
        await step { editor.edit("Shrink") { $0.replacePalette(with: .dmg, mode: .keepIndices) } }
        while undo.canUndo { undo.undo(); await settle() }
        while undo.canRedo { undo.redo(); await settle() }
        #expect(editor.sprite.frames.count == 4 && editor.sprite.palette.count == 4)
    }

    @Test func spacePanningEndsWhenFocusMoves() throws {
        let canvas = CanvasView(editor: editor)
        let w = window(canvas)
        defer { w.close() }
        w.makeFirstResponder(canvas)
        func space(_ type: NSEvent.EventType) throws {
            NSApp.sendEvent(try #require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil,
                characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)))
        }
        try space(.keyDown)
        #expect(canvas.isSpaceDown)
        w.makeFirstResponder(nil)
        #expect(!canvas.isSpaceDown, "losing focus ends panning")

        w.makeFirstResponder(canvas)
        try space(.keyDown)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: w)
        #expect(!canvas.isSpaceDown, "so does switching windows")
    }

    @Test func tracingKeys() throws {
        let canvas = CanvasView(editor: editor)
        let w = window(canvas)
        defer { w.close() }
        w.makeFirstResponder(canvas)
        func key(_ s: String, _ code: UInt16 = 0, _ mods: NSEvent.ModifierFlags = []) throws {
            undo.beginUndoGrouping()
            NSApp.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: w.windowNumber, context: nil,
                characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)))
            undo.endUndoGrouping()
        }
        let right = String(NSEvent.SpecialKey.rightArrow.unicodeScalar)
        undo.beginUndoGrouping()
        editor.setTracing(try TracingImage(data: TracingTests.solid(16, 16, 1, 0, 0)), name: "t")
        undo.endUndoGrouping()
        editor.tool = .pencil
        try key("t")
        #expect(editor.sprite.tracing?.isVisible == false)
        try key("t")
        try key("r")
        #expect(editor.tool == .tracing && editor.sprite.tracing?.isVisible == true)
        let x = try #require(editor.sprite.tracing?.x)
        try key(right, 124)
        try key(right, 124, .option)
        try key(right, 124, .shift)
        #expect(abs(editor.sprite.tracing!.x - x - 9.1) < 1e-9)
        try key("b", 0, .option)
        #expect(editor.tool == .tracing, "Option with a letter isn't a tool shortcut")
        editor.tool = .move
        let before = editor.sprite
        try key(right, 124, .option)
        #expect(editor.sprite == before, "nor an arrow for other tools")
    }

    /// Contents wider than the window push both sidebars out of view.
    @Test func everythingFitsTheSmallestWindow() async {
        func split(_ v: NSView) -> NSSplitView? { (v as? NSSplitView) ?? v.subviews.lazy.compactMap(split).first }
        for tiles in [false, true] {
            var sprite = Sprite(size: PixelSize(160, 112))
            if tiles { sprite.addTileLayer(tileSize: PixelSize(8, 8)) }
            let w = window(NSHostingView(rootView: ContentView(document: SpriteDocument(sprite: sprite), name: "x")))
            w.setContentSize(NSSize(width: 870, height: 600))
            try? await Task.sleep(for: .milliseconds(700))
            let size = split(w.contentView!)?.frame.size
            #expect(size?.width ?? 9999 <= 870 && size?.height ?? 9999 <= 640, "tiles \(tiles): \(String(describing: size))")
            // The panes sit side by side, inside the window, each with room to work.
            func canvases(_ v: NSView) -> [CanvasView] { (v as? CanvasView).map { [$0] } ?? v.subviews.flatMap(canvases) }
            let panes = canvases(w.contentView!).map { ($0.pane, $0.convert($0.bounds, to: nil)) }.sorted { $0.1.minX < $1.1.minX }
            #expect(panes.map(\.0) == (tiles ? [.tile, .stage] : [.stage]))
            for (pane, r) in panes { #expect(r.minX >= 0 && r.maxX <= 870 && r.width >= 150 && r.height >= 400, "\(pane) \(r)") }
            if panes.count == 2 { #expect(panes[0].1.maxX <= panes[1].1.minX, "panes overlap") }
            w.close()
        }
    }
}
