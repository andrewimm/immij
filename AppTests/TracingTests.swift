import AppKit
import ImmijCore
import Metal
import Testing
@testable import Immij

@MainActor
@Suite(.serialized) struct TracingTests {
    let undo = UndoManager()
    let editor: Editor

    init() {
        undo.groupsByEvent = false
        editor = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(16, 16))))
        editor.undoManager = undo
    }

    static func solid(_ w: Int, _ h: Int, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> Data {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: alpha))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return TrueColorFormat.png.encode(c.makeImage()!)!
    }

    func step(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func add(_ w: Int = 64, _ h: Int = 32) {
        step { editor.setTracing(try! TracingImage(data: Self.solid(w, h, 1, 0, 0)), name: "t") }
    }

    /// Renders the canvas at 4× with room around the sprite, and reads pixels back as RGB.
    func render(origin: Float = 16, _ overlay: RenderOverlay) -> (Int, Int) -> [UInt8] {
        let n = 96
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: n, height: n, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        let target = Renderer.device.makeTexture(descriptor: d)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        Renderer.render(editor.scene(frame: 0, onion: false), overlay: overlay,
                        viewport: RenderViewport(origin: SIMD2(origin, origin), scale: 4, contentScale: 1, isDark: false),
                        layers: TextureStack(), pass: pass, present: nil)!.waitUntilCompleted()
        var out = [UInt8](repeating: 0, count: n * n * 4)
        out.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0) }
        return { x, y in [out[(y * n + x) * 4 + 2], out[(y * n + x) * 4 + 1], out[(y * n + x) * 4]] }
    }

    func overlay(_ change: (inout Tracing) -> Void) throws -> RenderOverlay {
        var t = Tracing(image: try TracingImage(data: Self.solid(8, 8, 1, 0, 0)), name: "", x: 4, y: 4, scale: 1, opacity: 1)
        change(&t)
        let picture = try #require(t.image.decoded().flatMap(Renderer.makePicture))
        return RenderOverlay(tracing: RenderTracing(texture: picture, placement: t))
    }

    @Test func drawsBehindOrInFrontAtTheRightPlaceAndOpacity() throws {
        step { editor.edit("art") { s in
            s.isIndexZeroTransparent = false
            s.palette[0] = RGB(0, 0, 200)
            s.palette[1] = RGB(0, 255, 0)
            var b = s.cel(editor.celKey)
            b.fill(PixelRect(x: 8, y: 0, width: 8, height: 16), with: 1)
            s.setCel(b, for: editor.celKey)
        } }
        // Sprite pixel p is at 16 + 4p. The picture covers pixels 4 to 11.
        func at(_ p: Int) -> Int { 16 + 4 * p + 2 }
        var px = render(try overlay { _ in })
        #expect(px(at(5), at(8)) == [255, 0, 0], "over the empty part")
        #expect(px(at(9), at(8)) == [0, 255, 0], "behind the art")
        #expect(px(at(2), at(8)) == [0, 0, 200], "not where it isn't")
        px = render(try overlay { $0.isAbove = true })
        #expect(px(at(9), at(8)) == [255, 0, 0], "in front of the art")
        #expect(px(at(13), at(8)) == [0, 255, 0])
        px = render(try overlay { $0.opacity = 0.5 })
        #expect(abs(Int(px(at(5), at(8))[0]) - 128) <= 1 && abs(Int(px(at(5), at(8))[2]) - 100) <= 1, "faded over the backdrop")
        px = render(try overlay { $0.isVisible = false })
        #expect(px(at(5), at(8)) == [0, 0, 200])
        // Fractional placement: shifted half a sprite pixel, so half of pixel 4 is uncovered.
        px = render(try overlay { $0.x = 4.5 })
        #expect(px(16 + 16, at(8)) == [0, 0, 200] && px(16 + 16 + 3, at(8)) == [255, 0, 0])
        // Past the canvas edge it shows, but fainter.
        px = render(try overlay { $0.x = -4 })
        let outside = px(4, at(8))
        #expect(outside[0] > outside[2] && outside[2] > 100, "visible outside, faintly: \(outside)")
    }

    @Test func draggingMovesAndScalesAsOneUndoStep() throws {
        add()
        let start = try #require(editor.sprite.tracing)
        #expect(editor.tool == .tracing && start.width == 16 && start.height == 8)
        step {
            editor.tracingDown(at: CGPoint(x: 8, y: 8), reach: 1)
            editor.tracingDragged(to: CGPoint(x: 9.25, y: 7.5))
            #expect(editor.sprite.tracing == start, "document unchanged mid-drag")
            #expect(editor.shownTracing?.x == 1.25)
            editor.tracingDragged(to: CGPoint(x: 10.5, y: 8))
            editor.pointerUp()
        }
        #expect(editor.sprite.tracing?.x == 2.5 && editor.sprite.tracing?.y == start.y)
        step {
            let t = editor.sprite.tracing!
            editor.tracingDown(at: CGPoint(x: t.x + t.width + 0.5, y: t.y + t.height), reach: 1)
            editor.tracingDragged(to: CGPoint(x: t.x + t.width * 2 + 0.5, y: t.y + t.height * 2))
            editor.pointerUp()
        }
        let scaled = try #require(editor.sprite.tracing)
        #expect(abs(scaled.width - 32) < 0.6 && scaled.x == 2.5 && scaled.y == start.y, "top left stays put")
        undo.undo()
        #expect(editor.sprite.tracing?.width == 16)
        undo.undo()
        #expect(editor.sprite.tracing == start)
        undo.undo()
        #expect(editor.sprite.tracing == nil)
        undo.redo()
        #expect(editor.sprite.tracing == start)
    }

    @Test func wildDragsNeverFlipOrVanish() throws {
        add()
        for target in [CGPoint(x: -900, y: -900), CGPoint(x: 1e7, y: 1e7), CGPoint(x: 0, y: 8), CGPoint(x: 16, y: 4)] {
            step {
                let t = editor.sprite.tracing!
                editor.tracingDown(at: CGPoint(x: t.x + t.width, y: t.y + t.height), reach: 1)
                editor.tracingDragged(to: target)
                editor.pointerUp()
            }
            let t = editor.sprite.tracing!
            #expect(t.scale > 0 && t.width.isFinite && Tracing.positionRange.contains(t.x))
        }
    }

    @Test func tracingToolNeverPaints() {
        add()
        let key = editor.celKey
        step {
            editor.pointerDown(at: PixelPoint(3, 3), secondary: false, modifiers: [])
            editor.pointerDragged(to: PixelPoint(9, 9), secondary: false, modifiers: [])
            editor.pointerUp()
        }
        #expect(editor.sprite.cels[key] == nil)
    }

    @Test func escapeAndToolChangesMidDragAreSafe() throws {
        add()
        let start = editor.sprite.tracing
        editor.tracingDown(at: CGPoint(x: 8, y: 8), reach: 1)
        editor.tracingDragged(to: CGPoint(x: 12, y: 8))
        #expect(editor.isStroking)
        editor.cancelStroke()
        #expect(editor.sprite.tracing == start && !editor.isStroking)
        step {
            editor.tracingDown(at: CGPoint(x: 8, y: 8), reach: 1)
            editor.tracingDragged(to: CGPoint(x: 12, y: 8))
            editor.removeTracing()
        }
        #expect(editor.sprite.tracing == nil && !editor.isStroking)
        editor.tracingDragged(to: CGPoint(x: 1, y: 1))
        editor.pointerUp()
        #expect(editor.sprite.tracing == nil, "a stale drag can't bring it back")
    }

    @Test func sameSizeReplacementKeepsItsPlacement() throws {
        add()
        step { editor.editTracing("x") { $0.x = 3.3; $0.scale = 0.4; $0.opacity = 0.2; $0.isAbove = true } }
        add()
        let same = try #require(editor.sprite.tracing)
        #expect(same.x == 3.3 && same.scale == 0.4 && same.opacity == 0.2 && same.isAbove)
        add(40, 40)
        let other = try #require(editor.sprite.tracing)
        #expect(other.width == 16 && other.opacity == 0.2, "a different shape is refitted but keeps its look")
    }

    @Test func dropAndPasteImportPicturesOnly() async throws {
        let canvas = CanvasView(editor: editor)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        editor.pasteboard = board
        func settle(until done: () -> Bool) async { for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(20)) } }

        board.clearContents()
        board.setString("hello", forType: .string)
        #expect(!canvas.acceptDrop(board))
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let text = dir.appending(path: "a.txt"), png = dir.appending(path: "idea.png"), fake = dir.appending(path: "fake.png")
        try Data("x".utf8).write(to: text)
        try Self.solid(20, 10, 0, 1, 0).write(to: png)
        try Data("not a png".utf8).write(to: fake)
        board.clearContents()
        board.writeObjects([text as NSURL])
        #expect(!canvas.acceptDrop(board))

        undo.beginUndoGrouping()
        board.clearContents()
        board.writeObjects([png as NSURL])
        #expect(canvas.acceptDrop(board))
        await settle { editor.sprite.tracing != nil }
        #expect(editor.sprite.tracing?.name == "idea" && editor.sprite.tracing?.image.width == 20)

        board.clearContents()
        board.writeObjects([fake as NSURL])
        _ = canvas.acceptDrop(board)
        await settle { editor.notice != nil }
        #expect(editor.notice != nil && editor.sprite.tracing?.name == "idea", "a bad file is reported and changes nothing")

        board.clearContents()
        board.setData(Self.solid(7, 7, 0, 0, 1), forType: .png)
        editor.pasteTracing()
        await settle { editor.sprite.tracing?.image.width == 7 }
        #expect(editor.sprite.tracing?.image.width == 7)
        undo.endUndoGrouping()
    }

    @Test func exportsIgnoreIt() throws {
        step { editor.edit("art") { s in
            var b = s.cel(editor.celKey)
            b.fill(PixelRect(x: 1, y: 1, width: 3, height: 3), with: 2)
            s.setCel(b, for: editor.celKey)
        } }
        func all() throws -> [Data] {
            try ExportFormat.available(for: editor.sprite).flatMap { f in
                try ExportJob(sprite: editor.sprite, format: f, frame: 0, scale: 2, sheet: .init()).files(name: "x").map(\.data)
            }
        }
        let before = try all()
        add()
        #expect(try all() == before)
    }
}
