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
}
