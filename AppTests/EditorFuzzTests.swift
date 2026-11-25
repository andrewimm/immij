import AppKit
import ImmijCore
import Metal
import Testing
@testable import Immij

/// A seeded monkey over every editor action. After each step the session must be consistent,
/// and regularly the GPU must match the CPU, undo/redo must be exact, and saves must round-trip.
@MainActor @Suite(.serialized) struct EditorFuzzTests {
    @Test(arguments: [1, 2, 3, 4] as [UInt64]) func survivesRandomEditing(seed: UInt64) throws {
        try EditorFuzzer(seed: seed, steps: 1500).run()
    }
}

@MainActor func renderBGRA(_ scene: RenderScene, _ stack: TextureStack, _ onions: TextureStack? = nil, scale: Float = 1, w: Int? = nil, h: Int? = nil, origin: SIMD2<Float> = .zero) -> [UInt8] {
    let w = w ?? scene.size.width, h = h ?? scene.size.height
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: w, height: h, mipmapped: false)
    d.usage = .renderTarget; d.storageMode = .shared
    let t = Renderer.device.makeTexture(descriptor: d)!
    let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].storeAction = .store
    Renderer.render(scene, overlay: RenderOverlay(), viewport: RenderViewport(origin: origin, scale: scale, contentScale: 1, isDark: false), layers: stack, onions: onions, pass: p, present: nil)?.waitUntilCompleted()
    var o = [UInt8](repeating: 0, count: w * h * 4)
    o.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
    return o
}

@MainActor final class EditorFuzzer {
    var rng: UInt64; let steps: Int; let seed: UInt64
    let picture = try! TracingImage(data: TracingTests.solid(30, 20, 1, 0, 0))
    let undo = UndoManager(); let ed: Editor; let board = NSPasteboard.withUniqueName(); var log: [String] = []
    init(seed: UInt64, steps: Int) {
        self.seed = seed; self.steps = steps; rng = seed &* 0x9E3779B97F4A7C15 | 1
        undo.groupsByEvent = false
        ed = Editor(document: SpriteDocument(sprite: Sprite(size: PixelSize(20, 14)))); ed.undoManager = undo; ed.pasteboard = board
    }
    func rnd(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(max(1, n))) }
    struct Failure: Error, CustomStringConvertible { let description: String }
    func fail(_ s: String) -> Failure { Failure(description: "seed \(seed): \(s); last: \(log.suffix(14).joined(separator: " | "))") }
    func pt() -> PixelPoint { let w = ed.sprite.size; return rnd(6) == 0 ? PixelPoint(rnd(400) - 200, rnd(400) - 200) : PixelPoint(rnd(w.width + 6) - 3, rnd(w.height + 6) - 3) }
    func mods() -> NSEvent.ModifierFlags { [[], [], .shift, .option, [.shift, .option]][rnd(5)] }
    func note(_ s: String) { log.append(s) }
    func one() throws {
        undo.beginUndoGrouping()
        let k = rnd(44)
        switch k {
        case 0...5: let p = pt(); note("down \(ed.tool) \(p) sel \(String(describing: ed.selection))"); ed.pointerDown(at: p, in: ed.isTileLayer && rnd(3) == 0 ? .tile : .stage, secondary: rnd(4) == 0, modifiers: mods())
        case 6...11: let p = pt(); note("drag \(p)"); ed.pointerDragged(to: p, secondary: rnd(4) == 0, modifiers: mods())
        case 12...14: note("up"); ed.pointerUp()
        case 15...17: let t = Tool.allCases[rnd(Tool.allCases.count)]; note("tool \(t)"); ed.tool = t
        case 18: note("addLayer"); if ed.sprite.layers.count < 9 { ed.addLayer() }
        case 19: note("dup/del/merge layer"); [ed.duplicateLayer, ed.deleteLayer, ed.mergeDown][ed.sprite.layers.count > 8 ? 1 + rnd(2) : rnd(3)]()
        case 20: note("sel layer/frame"); ed.selectLayer(ed.sprite.layers[rnd(ed.sprite.layers.count)].id); ed.selectFrame(rnd(12) - 2)
        case 21: note("frame add/del"); if ed.sprite.frames.count < 9 { ed.addFrame(duplicating: rnd(2) == 0) } else { ed.deleteFrame() }
        case 22: note("frame del/move/step"); [ed.deleteFrame, { self.ed.moveFrame(from: self.rnd(self.ed.sprite.frames.count), to: self.rnd(12) - 1) }, { self.ed.stepFrame(self.rnd(2) == 0 ? -1 : 1) }][rnd(3)]()
        case 23: note("dur"); ed.setDuration(rnd(20000) - 100); if rnd(3) == 0 { ed.setDurationForAll(rnd(500)) }
        case 24: note("color"); ed.setColor(RGB(UInt8(rnd(256)), 1, 2), at: rnd(300)); ed.foreground = rnd(ed.sprite.palette.count); ed.background = rnd(ed.sprite.palette.count)
        case 25: note("pal add/rm/mv"); [{ self.ed.addColor() }, { self.ed.removeColor(at: self.rnd(self.ed.sprite.palette.count)) }, { self.ed.moveColor(from: self.rnd(self.ed.sprite.palette.count + 1), to: self.rnd(self.ed.sprite.palette.count + 1)) }, { self.ed.swapColors() }][rnd(4)]()
        case 26: if rnd(3) == 0 { let n = [1, 2, 4, 24, 256][rnd(5)]; note("replace \(n)"); let p = Palette(name: "r", colors: (0..<n).map { _ in RGB(UInt8(rnd(256)), UInt8(rnd(256)), UInt8(rnd(256))) }); let m: Sprite.PaletteReplacement = rnd(2) == 0 ? .keepIndices : .matchColors; ed.edit("R") { $0.replacePalette(with: p, mode: m) } }
        case 27: let s = PixelSize(1 + rnd(30), 1 + rnd(30)); note("resize \(s)"); if rnd(2) == 0 { ed.edit("S") { $0.resizeCanvas(to: s, anchorX: 0.5, anchorY: 1) } }
        case 28...29: note("nudge"); ed.nudge(rnd(41) - 20, rnd(41) - 20)
        case 30: note("copy"); ed.copy()
        case 31: note("paste"); ed.paste()
        case 32: note("cut/del/flip"); [ed.cut, ed.deleteSelection, { self.ed.flip(horizontally: self.rnd(2) == 0) }][rnd(3)]()
        case 33: note("selall/desel/cancel"); [ed.selectAll, ed.deselect, ed.cancelStroke][rnd(3)]()
        case 34: note("lock/vis"); let l = ed.layerID; if rnd(2) == 0 { ed.edit("L") { $0.updateLayer(l) { $0.isLocked.toggle() } } } else { ed.edit("V") { $0.updateLayer(l) { $0.isVisible.toggle() } } }
        case 35: note("opts"); ed.brushSize = rnd(50) - 5; ed.isFilled.toggle(); ed.isPixelPerfect = rnd(2) == 0; ed.isFillContiguous = rnd(2) == 0; ed.showsOnionSkin = rnd(2) == 0; ed.onionBefore = rnd(5); ed.onionAfter = rnd(5)
        case 36: note("play"); ed.togglePlayback()
        case 39: note("tiles"); [
            { if self.ed.sprite.layers.count < 9 { self.ed.addTileLayer(tileSize: PixelSize(4 + self.rnd(6), 4 + self.rnd(6))) } },
            { if (self.ed.sprite.tileset?.count ?? 99) < 30 { self.ed.addTile() } }, { self.ed.duplicateTile() }, { self.ed.removeTile(self.rnd(8)) },
            { self.ed.moveTile(from: self.rnd(8), to: self.rnd(8)) }, { self.ed.makeUnique() }, { self.ed.rasterizeLayer() },
            { let s = self.ed.sprite; if let c = try? s.tileConversion(of: self.ed.layerID, tileSize: PixelSize(5, 4), matchingFlips: self.rnd(2) == 0) { let look = s.flattened(frame: 0); self.ed.convertToTiles(c); if self.ed.sprite.flattened(frame: 0) != look { self.mismatch = "conversion changed the art" } } },
            { self.ed.drawsOnStage.toggle() }, { self.ed.tileIndex = self.rnd(max(1, self.ed.sprite.tileset?.count ?? 1)) }, { self.ed.stampFlipX.toggle() }, { self.ed.stampFlipY.toggle() },
            { self.ed.tileContext = Editor.TileContext.allCases[self.rnd(3)] }, { self.ed.isPointerInTilePane.toggle() }, { self.ed.hover = self.pt() },
            { if let l = self.ed.sprite.layers.last(where: \.isTiles) { self.ed.selectLayer(l.id) } },
        ][rnd(16)]()
        case 38: note("tracing"); [
            { self.ed.setTracing(self.picture, name: "t") }, { self.ed.removeTracing() }, { self.ed.toggleTracing() },
            { self.ed.nudgeTracing(Double(self.rnd(9)) - 4.5, 0.1) },
            { self.ed.editTracing("s", coalesce: "s") { $0.sourcePixelsPerPixel = Double(self.rnd(40)) } },
            { self.ed.tracingDown(at: CGPoint(x: self.rnd(30), y: self.rnd(30)), reach: 2); self.ed.tracingDragged(to: CGPoint(x: self.rnd(90) - 30, y: self.rnd(90) - 30)) },
        ][rnd(6)]()
        case 37: if rnd(25) == 0 { let s = PixelSize(1 + rnd(24), 1 + rnd(24)); note("configure \(s)"); undo.endUndoGrouping(); ed.configure(Sprite(size: s, palette: Palette.builtIns[rnd(3)])); undo.beginUndoGrouping() }
        case 42, 43: note("tile focus"); if let l = ed.sprite.layers.last(where: \.isTiles) { ed.selectLayer(l.id) } else if ed.sprite.layers.count < 9 { ed.addTileLayer(tileSize: PixelSize(5, 4)) }
        default: undo.endUndoGrouping()
            let was = ed.sprite; let n = 1 + rnd(6); var did = 0
            note("undo x\(n)"); for _ in 0..<n where undo.canUndo { undo.undo(); did += 1; try check() }
            if rnd(2) == 0 { note("redo x\(did)"); for _ in 0..<did where undo.canRedo { undo.redo(); try check() }; if ed.sprite != was, did > 0 { throw fail("redo did not restore") } }
            return
        }
        undo.endUndoGrouping()
    }
    var mismatch: String?
    func check() throws {
        if let mismatch { throw fail(mismatch) }
        let s = ed.sprite
        if s.layerIndex(ed.layerID) == nil { throw fail("layerID dangling") }
        if !s.frames.indices.contains(ed.frameIndex) || !s.frames.indices.contains(ed.previewFrame) { throw fail("frame index") }
        if ed.foreground >= s.palette.count || ed.background >= s.palette.count || ed.foreground < 0 { throw fail("fg/bg \(ed.foreground)/\(ed.background) of \(s.palette.count)") }
        if let t = s.tracing, !Tracing.scaleRange.contains(t.scale) || !Tracing.positionRange.contains(t.x) { throw fail("tracing placement") }
        if ed.document.sprite != s { throw fail("document out of sync") }
        for (k, b) in s.cels { if b.size != s.size || b.isBlank || s.layerIndex(k.layer) == nil || !s.frames.contains(where: { $0.id == k.frame }) { throw fail("bad cel") }; if Int(b.pixels.max()!) >= s.palette.count { throw fail("index \(b.pixels.max()!) >= \(s.palette.count)") } }
        switch ed.live {
        case .cel(_, let b): if b.size != s.size || Int(b.pixels.max()!) >= s.palette.count { throw fail("live cel") }
        case .tiles(let set, _, let map): if set.tiles.contains(where: { Int($0.pixels.max()!) >= s.palette.count }) || (map.map { $0.maxTile >= set.count } ?? false) { throw fail("live tiles") }
        case nil: break
        }
        if ed.tileIndex < 0 || ed.tileIndex > max(0, (s.tileset?.count ?? 1) - 1) { throw fail("tileIndex \(ed.tileIndex)") }
        if let set = s.tileset {
            if !set.tiles[0].isBlank || set.tiles.contains(where: { $0.size != set.tileSize || Int($0.pixels.max()!) >= s.palette.count }) { throw fail("bad tileset") }
            for (k, m) in s.maps { if m.size != s.grid || m.isBlank || m.maxTile >= set.count || !s.isTileLayer(k.layer) || !s.frames.contains(where: { $0.id == k.frame }) { throw fail("bad map") } }
        } else if !s.maps.isEmpty || s.layers.contains(where: \.isTiles) { throw fail("tiles without a tileset") }
        if s.cels.keys.contains(where: { s.isTileLayer($0.layer) }) { throw fail("pixels on a tile layer") }
        if s.frames.contains(where: { !Frame.durationRange.contains($0.durationMS) }) { throw fail("duration") }
    }
    func run() throws {
        defer { board.releaseGlobally() }
        for i in 0..<steps {
            try one(); try check()
            if i % 7 == 0 { for f in ed.sprite.frames { _ = ed.frameThumbnail(f.id) }; for l in ed.sprite.layers { _ = ed.layerThumbnail(l.id) } }
            if i % 5 == 0 {
                var sc = ed.scene(frame: ed.frameIndex, onion: true)
                sc.isIndexZeroTransparent = false
                let opaque = renderBGRA(sc, ed.layerTextures, ed.onionTextures)
                sc.onions = []
                let flat = Sprite.flatten(sc.layers.map { LayerContent.pixels($0) }, size: sc.size)
                _ = ed.tileHighlight; for t in 0..<(ed.sprite.tileset?.count ?? 0) { _ = ed.tileThumbnail(t) }
                if let t = ed.tileScene { var q = t.scene; q.isIndexZeroTransparent = false; let g = renderBGRA(q, ed.tileTextures); let f = Sprite.flatten(q.layers.map { LayerContent.pixels($0) }, size: q.size).pixels.flatMap { v -> [UInt8] in let c = q.palette[Int(v)]; return [c.b, c.g, c.r, 255] }; if g != f { throw fail("tile pane GPU != CPU") } }
                let got = renderBGRA(sc, ed.layerTextures)
                let want = flat.pixels.flatMap { v -> [UInt8] in let c = sc.palette[Int(v)]; return [c.b, c.g, c.r, 255] }
                if got != want { throw fail("GPU != CPU \(sc.size) layers \(sc.layers.count)") }
                for (p, v) in flat.pixels.enumerated() where v != 0 { if Array(opaque[(p * 4)..<(p * 4 + 4)]) != Array(want[(p * 4)..<(p * 4 + 4)]) { throw fail("onion over art") } }
                _ = renderBGRA(ed.scene(frame: ed.previewFrame, onion: false), ed.previewTextures)
            }
            if i % 400 == 399 { guard let r = try? SpriteFile.read(wrapper: SpriteFile.wrapper(for: ed.sprite)), r == ed.sprite else { throw fail("save/load") }
                for f in ExportFormat.allCases { let j = ExportJob(sprite: ed.sprite, format: f, frame: ed.frameIndex, scale: 1 + rnd(4), sheet: .init(layout: .grid, columns: 1 + rnd(5), spacing: rnd(4), margin: rnd(4))); _ = try? j.files(name: "x") } }
        }
        ed.stopPlayback()
    }
}

