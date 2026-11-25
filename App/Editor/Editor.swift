import AppKit
import ImmijCore
import Metal
import Observation

/// Views that show the sprite and need a nudge when pixels change.
@MainActor
protocol SpriteDisplay: AnyObject {
    func spriteDidChange()
    /// The window is closing: give back buffers now rather than trusting deallocation to be prompt.
    func releaseBuffers()
}

/// Editing state for one document window.
///
/// In-progress strokes live in `live`, outside observation, so dragging redraws only the
/// Metal views. `sprite` changes once, when the stroke commits.
@MainActor
@Observable
final class Editor {
    private(set) var sprite: Sprite {
        didSet {
            document.sprite = sprite
            notifyDisplays()
        }
    }

    // MARK: Session state (not saved, not undoable)

    var tool = Tool.pencil {
        didSet {
            if tool != oldValue { endStroke(); notifyDisplays() }
        }
    }
    // Clamped by a computed property: assigning to itself in `didSet` recurses under @Observable.
    static let brushRange = 1...32
    private var storedBrushSize = 1 { didSet { notifyDisplays() } }
    var brushSize: Int {
        get { storedBrushSize }
        set { storedBrushSize = min(max(newValue, Self.brushRange.lowerBound), Self.brushRange.upperBound) }
    }
    var isPixelPerfect = true
    var isFilled = false
    var isFillContiguous = true
    var foreground = 1 { didSet { notifyDisplays() } }
    /// Painted by the secondary button. Index 0 erases.
    var background = 0
    private(set) var selection: PixelRect? { didSet { notifyDisplays() } }
    private(set) var layerID: UUID
    private(set) var frameIndex = 0 { didSet { notifyDisplays() } }

    // Tiles
    var tileIndex = 0 {
        didSet {
            guard tileIndex != oldValue else { return }
            if stroke?.tool != .eyedropper { endStroke() } // Picking a tile is itself a stroke.
            notifyDisplays()
        }
    }
    var stampFlipX = false { didSet { notifyDisplays() } }
    var stampFlipY = false { didSet { notifyDisplays() } }
    /// Pixel tools on the stage change the tiles underneath.
    var drawsOnStage = false { didSet { if drawsOnStage != oldValue { endStroke(); notifyDisplays() } } }
    enum TileContext: String, CaseIterable { case repeating, stage, none }
    var tileContext = TileContext.repeating { didSet { notifyDisplays() } }
    /// The cell last placed or picked, whose neighbours the tile pane can show.
    var focusCell: PixelPoint?
    /// Which pane commands act on.
    var activePane = Pane.stage
    @ObservationIgnored var isPointerInTilePane = false { didSet { if isPointerInTilePane != oldValue { notifyDisplays() } } }

    var grids: Grids {
        didSet {
            grids.save(viewDefaults)
            notifyDisplays()
        }
    }
    var hidesGrids = false { didSet { notifyDisplays() } }
    @ObservationIgnored private let viewDefaults: UserDefaults
    var tileSize = 8 { didSet { notifyDisplays() } }
    var showsOnionSkin = false { didSet { notifyDisplays() } }
    var onionBefore = 1 { didSet { notifyDisplays() } }
    var onionAfter = 1 { didSet { notifyDisplays() } }
    var showsTimeline = true

    private(set) var isPlaying = false
    private(set) var playbackFrame = 0
    var hover: PixelPoint?
    /// Canvas zoom in drawable pixels per image pixel, mirrored here for display.
    var zoom = 1.0
    private(set) var notice: String?

    /// Steps are compressed deltas, so this many is cheap; it only bounds the pathological case.
    static let undoLevels = 500
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = Self.undoLevels }
    }
    @ObservationIgnored let document: SpriteDocument
    @ObservationIgnored weak var canvas: CanvasView?
    @ObservationIgnored weak var tileCanvas: CanvasView?
    var activeCanvas: CanvasView? { activePane == .tile ? tileCanvas ?? canvas : canvas }
    @ObservationIgnored private let displays = NSHashTable<AnyObject>.weakObjects()
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init(document: SpriteDocument, viewDefaults: UserDefaults = .standard) {
        self.document = document
        self.viewDefaults = viewDefaults
        grids = Grids.load(viewDefaults)
        let sprite = document.sprite
        self.sprite = sprite
        layerID = sprite.layers.last!.id
        foreground = min(1, sprite.palette.count - 1)
    }

    // MARK: Displays

    func addDisplay(_ d: some SpriteDisplay) { displays.add(d) }

    private func notifyDisplays() {
        for case let d as SpriteDisplay in displays.allObjects { d.spriteDidChange() }
    }

    /// SwiftUI can keep a closed document window, and so this editor, alive while the window
    /// can't be seen (observed with the display asleep).
    /// Drop everything rebuildable. The document keeps its pixels, in case a save is in flight.
    func windowWillClose() {
        guard !isClosed else { return }
        cancelStroke()
        stopPlayback()
        isClosed = true
        undoManager?.removeAllActions(withTarget: self)
        coalescing = nil
        lifted = nil
        liftedCells = nil
        thumbnails = [:]
        tileThumbnails = []
        onionCache = [:]
        expansions = [:]
        for case let d as SpriteDisplay in displays.allObjects { d.releaseBuffers() }
        layerTextures.purge()
        onionTextures.purge()
        playbackTextures.purge()
        tileTextures.purge()
        Renderer.forgetHighlight()
        tracingPicture = nil
    }
    @ObservationIgnored private(set) var isClosed = false

    func say(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: Undo

    /// One undo step. A class so that coalesced edits can widen the step already registered.
    private final class Step {
        var delta: SpriteDelta
        init(_ delta: SpriteDelta) { self.delta = delta }
    }

    private struct Coalescing {
        let key: String, saves: Int
        var at: ContinuousClock.Instant
        /// The sprite before the first edit in the run.
        let base: Sprite
        let step: Step
    }
    @ObservationIgnored private var coalescing: Coalescing?

    /// The single path by which the sprite changes. Edits sharing a `coalesce` key in quick
    /// succession become one undo step.
    func commit(_ new: Sprite, _ name: String, coalesce key: String? = nil) {
        guard new != sprite else { return }
        let now = ContinuousClock.now, saves = document.saveCount
        if let c = coalescing, c.key == key, c.saves == saves, now - c.at < .seconds(1), undoManager?.canUndo == true {
            c.step.delta = SpriteDelta(from: c.base, to: new)
            coalescing?.at = now
        } else {
            let step = Step(SpriteDelta(from: sprite, to: new))
            coalescing = key.map { Coalescing(key: $0, saves: saves, at: now, base: sprite, step: step) }
            registerUndo(step, name, undoing: true)
        }
        lifted = nil // Movers set these again after committing.
        liftedCells = nil
        sprite = new
        validate()
        pruneCaches()
    }

    func edit(_ name: String, coalesce key: String? = nil, _ change: (inout Sprite) -> Void) {
        endStroke()
        var s = sprite
        change(&s)
        commit(s, name, coalesce: key)
    }

    private func registerUndo(_ step: Step, _ name: String, undoing: Bool) {
        undoManager?.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                editor.cancelStroke()
                editor.coalescing = nil
                editor.lifted = nil
                editor.liftedCells = nil
                editor.registerUndo(step, name, undoing: !undoing)
                editor.sprite = undoing ? step.delta.reverted(from: editor.sprite) : step.delta.applied(to: editor.sprite)
                editor.validate()
                editor.pruneCaches()
            }
        }
        undoManager?.setActionName(name)
    }

    /// Keeps the session pointing at things that still exist.
    private func validate() {
        if sprite.layerIndex(layerID) == nil { layerID = sprite.layers.last!.id }
        if frameIndex >= sprite.frames.count { frameIndex = sprite.frames.count - 1 }
        if playbackFrame >= sprite.frames.count { playbackFrame = 0 }
        if foreground >= sprite.palette.count { foreground = sprite.palette.count - 1 }
        if background >= sprite.palette.count { background = 0 }
        let tiles = sprite.tileset?.count ?? 0
        if tileIndex >= tiles { tileIndex = max(0, tiles - 1) }
        if !layer.isTiles { activePane = .stage }
        if let f = focusCell, sprite.grid.map({ $0.bounds.contains(f) }) != true { focusCell = nil }
        dropInvisibleSelection()
    }

    /// A selection may hang over the edge (its pixels are still held), but not leave entirely.
    private func dropInvisibleSelection() {
        if let s = selection, s.intersection(sprite.size.bounds).isEmpty { selection = nil }
    }

    /// First-run choice of size and palette; deliberately not undoable.
    func configure(_ new: Sprite) {
        cancelStroke()
        lifted = nil
        liftedCells = nil
        // Deltas only apply to the sprite they were made from.
        undoManager?.removeAllActions(withTarget: self)
        coalescing = nil
        sprite = new
        layerID = new.layers.last!.id
        frameIndex = 0
        selection = nil
        foreground = min(1, new.palette.count - 1)
        background = 0
        validate()
        canvas?.zoomToFit()
    }

    // MARK: Current cel

    var celKey: CelKey { CelKey(layer: layerID, frame: sprite.frames[frameIndex].id) }
    var layer: Layer { sprite.layers[sprite.layerIndex(layerID)!] }

    func selectLayer(_ id: UUID) {
        guard id != layerID, sprite.layerIndex(id) != nil else { return }
        endStroke()
        layerID = id
        if !layer.isTiles { activePane = .stage }
        notifyDisplays()
    }

    func selectFrame(_ i: Int) {
        guard sprite.frames.indices.contains(i), i != frameIndex else { return }
        endStroke()
        frameIndex = i
    }

    func stepFrame(_ delta: Int) {
        let n = sprite.frames.count
        selectFrame((frameIndex + delta + n) % n)
    }

    // MARK: Surfaces

    enum Pane { case stage, tile }

    /// What a tool acts on. Everything but `map` is pixels; map strokes draw a mask of cells
    /// with the same code, so every tool works on tiles.
    enum Surface: Equatable {
        case cel(CelKey)
        case tile(Int)
        case map(CelKey)
        /// Pixels drawn on the stage that land in the tiles underneath.
        case through(CelKey)
    }

    var isTileLayer: Bool { layer.isTiles && sprite.tileset != nil }
    /// The tile a map stroke lays down.
    var stamp: TileCell { TileCell(tile: tileIndex, flipX: stampFlipX, flipY: stampFlipY) }

    func surface(_ pane: Pane, _ tool: Tool) -> Surface {
        if pane == .tile { return .tile(tileIndex) }
        guard isTileLayer else { return .cel(celKey) }
        // Whole tiles move; dragging pixels through tiles would scramble them.
        return drawsOnStage && tool != .move ? .through(celKey) : .map(celKey)
    }

    private func canEdit(_ surface: Surface) -> Bool {
        if case .tile(let i) = surface, i == 0 {
            say("Tile 0 is always empty. Choose or add a tile to draw.")
            return false
        }
        return canEditLayer()
    }

    private func bitmap(of surface: Surface) -> IndexedBitmap {
        switch surface {
        case .cel(let key): sprite.cel(key)
        case .tile(let i): sprite.tileset?.tiles[i] ?? IndexedBitmap(size: sprite.size)
        case .map: IndexedBitmap(size: sprite.grid ?? sprite.size)
        case .through(let key): sprite.content(key)?.expanded(sprite.size) ?? IndexedBitmap(size: sprite.size)
        }
    }

    /// Where the pointer is in the surface's own units.
    private func local(_ p: PixelPoint, _ surface: Surface) -> PixelPoint {
        if case .map = surface { cell(at: p) } else { p }
    }

    func cell(at p: PixelPoint) -> PixelPoint {
        guard let t = sprite.tileset?.tileSize else { return p }
        return PixelPoint(Int((Double(p.x) / Double(t.width)).rounded(.down)), Int((Double(p.y) / Double(t.height)).rounded(.down)))
    }

    /// Cells touched by a pixel rectangle.
    private func cells(_ r: PixelRect) -> PixelRect {
        PixelRect(cell(at: r.origin), cell(at: PixelPoint(r.maxX - 1, r.maxY - 1)))
    }

    private func pixels(_ r: PixelRect) -> PixelRect {
        guard let t = sprite.tileset?.tileSize else { return r }
        return PixelRect(x: r.x * t.width, y: r.y * t.height, width: r.width * t.width, height: r.height * t.height)
    }

    /// The selection belongs to the stage, so it never limits drawing in the tile pane.
    private func clip(_ surface: Surface) -> PixelRect? {
        switch surface {
        case .tile: nil
        case .map: selection.map(cells)
        case .cel, .through: selection
        }
    }

    // MARK: Strokes

    private struct Stroke {
        var surface: Surface
        var base: IndexedBitmap
        var tool: Tool
        var index: UInt8
        /// What a map stroke paints.
        var cell = TileCell.empty
        var start: PixelPoint
        var last: PixelPoint
        var path: [PixelPoint]
        var lifted: Lifted?
        var liftedCells: LiftedCells?
        var originalSelection: PixelRect?
    }

    /// Pixels being moved, kept after the drop so a second drag doesn't scoop up what's beneath.
    private struct Lifted {
        var surface: Surface
        var ground: IndexedBitmap
        var content: IndexedBitmap
        var origin: PixelPoint
        var composed: IndexedBitmap {
            var b = ground
            b.blit(content, at: origin)
            return b
        }
        var rect: PixelRect { content.bounds.offsetBy(origin.x, origin.y) }
    }

    /// The same for tiles. `rect` is in cells.
    private struct LiftedCells {
        var key: CelKey
        var ground: TileMap
        var content: TileMap
        var origin: PixelPoint
        var composed: TileMap {
            var m = ground
            m.blit(content, at: origin)
            return m
        }
        var rect: PixelRect { content.bounds.offsetBy(origin.x, origin.y) }
    }

    /// What's on screen mid-stroke, before it's committed.
    enum Live {
        case cel(CelKey, IndexedBitmap)
        case tiles(Tileset, CelKey?, TileMap?)
    }

    @ObservationIgnored private var stroke: Stroke?
    @ObservationIgnored private(set) var live: Live?
    /// The surface's pixels as drawn so far.
    @ObservationIgnored private var working: IndexedBitmap?
    @ObservationIgnored private var lifted: Lifted?
    @ObservationIgnored private var liftedCells: LiftedCells?
    @ObservationIgnored private var lastPencilPoint: (point: PixelPoint, surface: Surface)?

    var isStroking: Bool { stroke != nil || tracingDrag != nil }

    @ObservationIgnored var tracingDrag: TracingDrag?

    @ObservationIgnored private var tracingPicture: (id: UUID, texture: MTLTexture?)?

    /// The tracing for the canvas. Loads off the main thread; blank until ready.
    var tracingOverlay: RenderTracing? {
        guard let t = shownTracing else {
            tracingPicture = nil
            return nil
        }
        if tracingPicture?.id != t.image.id {
            tracingPicture = (t.image.id, nil)
            let image = t.image
            Task {
                let decoded = await Task.detached { image.decoded() }.value
                guard !isClosed, tracingPicture?.id == image.id else { return }
                tracingPicture?.texture = decoded.flatMap(Renderer.makePicture)
                if tracingPicture?.texture == nil { say("The tracing image is damaged") }
                notifyDisplays()
            }
        }
        return RenderTracing(texture: tracingPicture?.texture, placement: t, showsHandles: tool == .tracing && t.isVisible)
    }

    func refreshCanvas() { notifyDisplays() }

    private func canEditLayer() -> Bool {
        if layer.isLocked { say("“\(layer.name)” is locked"); NSSound.beep(); return false }
        if !layer.isVisible { say("“\(layer.name)” is hidden"); NSSound.beep(); return false }
        return true
    }

    private func setLive(_ bitmap: IndexedBitmap, _ s: Stroke) {
        working = bitmap
        switch s.surface {
        case .cel(let key):
            live = .cel(key, bitmap)
        case .tile(let i):
            guard var set = sprite.tileset else { break }
            set.set(i, bitmap)
            live = .tiles(set, nil, nil)
        case .map(let key):
            guard let set = sprite.tileset else { break }
            var m = sprite.map(key)
            m.paint(bitmap, with: s.cell)
            live = .tiles(set, key, m)
        case .through(let key):
            if let (set, map) = sprite.drawingThrough(key, before: s.base, after: bitmap) {
                live = .tiles(set, key, map)
            } else {
                live = nil
                if sprite.tileset?.isFull == true { say("The tileset is full") }
            }
        }
        notifyDisplays()
    }

    private func setLiveMap(_ map: TileMap, _ key: CelKey) {
        if let set = sprite.tileset { live = .tiles(set, key, map) }
        notifyDisplays()
    }

    func pointerDown(at stagePoint: PixelPoint, in pane: Pane = .stage, secondary: Bool, modifiers: NSEvent.ModifierFlags) {
        endStroke()
        activePane = pane
        if tool == .tracing { return } // Placed in fractions of a pixel; see Editor+Tracing.
        var tool = tool
        if modifiers.contains(.option), tool.drawsColor || tool == .eraser { tool = .eyedropper }
        let surface = surface(pane, tool)
        let p = local(stagePoint, surface)
        if tool == .eyedropper {
            stroke = Stroke(surface: surface, base: IndexedBitmap(size: PixelSize(1, 1)), tool: tool, index: 0, start: p, last: p, path: [])
            pick(at: p, surface, secondary: secondary)
            return
        }
        if tool == .select {
            guard pane == .stage else {
                say("Selections are made on the stage")
                return
            }
            stroke = Stroke(surface: surface, base: IndexedBitmap(size: PixelSize(1, 1)), tool: tool, index: 0,
                            start: stagePoint, last: stagePoint, path: [], originalSelection: selection)
            return
        }
        guard canEdit(surface) else { return }

        let base = bitmap(of: surface)
        var s = Stroke(surface: surface, base: base, tool: tool, index: tool == .eraser ? 0 : UInt8(secondary ? background : foreground),
                       start: p, last: p, path: [p], originalSelection: pane == .stage ? selection : nil)
        if case .map(let key) = surface {
            s.index = 1 // Marks cells in the mask.
            s.cell = tool == .eraser || secondary ? .empty : stamp
            if tool != .move { focusCell = p }
            if tool == .fill {
                var m = sprite.map(key)
                m.floodFill(from: p, with: s.cell, contiguous: isFillContiguous, clip: clip(surface))
                commitMap(m, key, "Fill")
                return
            }
        }
        switch tool {
        case .fill:
            var b = base
            b.floodFill(from: p, index: s.index, contiguous: isFillContiguous, clip: clip(surface))
            setLive(b, s)
            commitLive("Fill")
        case .pencil, .eraser:
            if modifiers.contains(.shift), let from = lastPencilPoint, from.surface == surface {
                s.path = Raster.line(from.point, p)
            }
            stroke = s
            drawFreehand(adding: s.path)
        case .move:
            if case .map(let key) = surface { s.liftedCells = liftCells(sprite.map(key), key) } else { s.lifted = lift(base, surface) }
            stroke = s
        default:
            stroke = s
            drawShape(to: p, constrained: modifiers.contains(.shift))
        }
    }

    func pointerDragged(to stagePoint: PixelPoint, secondary: Bool, modifiers: NSEvent.ModifierFlags) {
        guard var s = stroke else { return }
        let p = s.tool == .select ? stagePoint : local(stagePoint, s.surface)
        guard p != s.last || s.tool.hasFilledOption || s.tool == .line else { return }
        switch s.tool {
        case .eyedropper:
            pick(at: p, s.surface, secondary: secondary)
        case .pencil, .eraser:
            let segment = Array(Raster.line(s.last, p).dropFirst())
            s.path += segment
            s.last = p
            stroke = s
            drawFreehand(adding: segment)
            return
        case .select:
            let end = modifiers.contains(.shift) ? squared(from: s.start, to: p) : p
            var r = PixelRect(s.start, end)
            if isTileLayer { r = pixels(cells(r)) }
            r = r.intersection(sprite.size.bounds)
            selection = r.isEmpty ? nil : r
        case .move:
            let dx = p.x - s.last.x, dy = p.y - s.last.y
            s.last = p
            if var l = s.liftedCells {
                l.origin = PixelPoint(l.origin.x + dx, l.origin.y + dy)
                s.liftedCells = l
                stroke = s
                if s.originalSelection != nil { selection = pixels(l.rect) }
                setLiveMap(l.composed, l.key)
            } else if var l = s.lifted {
                l.origin = PixelPoint(l.origin.x + dx, l.origin.y + dy)
                s.lifted = l
                stroke = s
                if s.originalSelection != nil { selection = l.rect }
                setLive(l.composed, s)
            }
            return
        default:
            s.last = p
            stroke = s
            drawShape(to: p, constrained: modifiers.contains(.shift))
            return
        }
        s.last = p
        stroke = s
    }

    func pointerUp() {
        if let s = stroke, s.tool == .select, s.start == s.last { selection = nil }
        endStroke()
    }

    /// Commits whatever is in progress.
    func endStroke() {
        endTracingDrag()
        guard let s = stroke else { return }
        stroke = nil
        switch s.tool {
        case .select, .eyedropper:
            clearLive()
        case .move:
            guard live != nil else { return }
            if s.originalSelection != nil {
                if let l = s.liftedCells { selection = pixels(l.rect) } else if let l = s.lifted { selection = l.rect }
            }
            // Here too, since moving blank pixels changes nothing and so never commits.
            dropInvisibleSelection()
            commitLive("Move")
            lifted = s.lifted
            liftedCells = s.liftedCells
        default:
            if s.tool == .pencil || s.tool == .eraser { lastPencilPoint = s.path.last.map { ($0, s.surface) } }
            commitLive(s.tool == .eraser ? "Erase" : "Draw \(s.tool.name)")
        }
    }

    func cancelStroke() {
        if tracingDrag != nil {
            tracingDrag = nil
            notifyDisplays()
        }
        guard let s = stroke else { return }
        stroke = nil
        clearLive()
        if s.tool == .select || s.tool == .move { selection = s.originalSelection }
        notifyDisplays()
    }

    private func clearLive() {
        live = nil
        working = nil
    }

    private func commitLive(_ name: String) {
        let result = live
        clearLive()
        var s = sprite
        switch result {
        case .cel(let key, let b): s.setCel(b, for: key)
        case .tiles(let set, let key, let map): s.setTiles(set, map: map, for: key)
        case nil: break
        }
        if s == sprite { notifyDisplays() } else { commit(s, name) }
    }

    private func commitBitmap(_ bitmap: IndexedBitmap, _ surface: Surface, _ name: String, coalesce: String? = nil) {
        var s = sprite
        switch surface {
        case .cel(let key): s.setCel(bitmap, for: key)
        case .tile(let i): s.setTile(i, bitmap)
        case .map, .through: return
        }
        if s == sprite { notifyDisplays() } else { commit(s, name, coalesce: coalesce) }
    }

    private func commitMap(_ map: TileMap, _ key: CelKey, _ name: String, coalesce: String? = nil) {
        var s = sprite
        s.setMap(map, for: key)
        if s == sprite { notifyDisplays() } else { commit(s, name, coalesce: coalesce) }
    }

    private func drawFreehand(adding segment: [PixelPoint]) {
        guard let s = stroke else { return }
        if case .map = s.surface, let end = segment.last { focusCell = end }
        if brushSize == 1 && isPixelPerfect && s.tool == .pencil, !isMap(s.surface) {
            // Corner removal can retract earlier pixels, so redraw from the base.
            var b = s.base
            b.stamp(Raster.pixelPerfect(s.path), index: s.index, clip: clip(s.surface))
            setLive(b, s)
        } else {
            var b = working ?? s.base
            clearLive() // Drop the other references so the stamp can mutate in place.
            b.stamp(segment, brush: brushSize, index: s.index, clip: clip(s.surface))
            setLive(b, s)
        }
    }

    private func isMap(_ s: Surface) -> Bool { if case .map = s { true } else { false } }

    private func squared(from a: PixelPoint, to b: PixelPoint) -> PixelPoint {
        let d = max(abs(b.x - a.x), abs(b.y - a.y))
        return PixelPoint(a.x + (b.x < a.x ? -d : d), a.y + (b.y < a.y ? -d : d))
    }

    private func snapped(from a: PixelPoint, to b: PixelPoint) -> PixelPoint {
        let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
        if dx > 2 * dy { return PixelPoint(b.x, a.y) }
        if dy > 2 * dx { return PixelPoint(a.x, b.y) }
        return squared(from: a, to: b)
    }

    private func drawShape(to p: PixelPoint, constrained: Bool) {
        guard let s = stroke else { return }
        var b = s.base
        let clip = clip(s.surface)
        switch s.tool {
        case .line:
            let end = constrained ? snapped(from: s.start, to: p) : p
            b.stamp(Raster.line(s.start, end), brush: brushSize, index: s.index, clip: clip)
        case .rectangle:
            let r = PixelRect(s.start, constrained ? squared(from: s.start, to: p) : p)
            b.drawRectangle(r, filled: isFilled, index: s.index, clip: clip)
        case .ellipse:
            let r = PixelRect(s.start, constrained ? squared(from: s.start, to: p) : p)
            b.drawEllipse(r, filled: isFilled, index: s.index, clip: clip)
        default: return
        }
        setLive(b, s)
    }

    /// Takes a colour, or a tile and its flips from a map.
    private func pick(at p: PixelPoint, _ surface: Surface, secondary: Bool) {
        let index: Int
        switch surface {
        case .map(let key):
            let map = sprite.map(key)
            guard map.bounds.contains(p), !map[p.x, p.y].isEmpty else { return }
            let c = map[p.x, p.y]
            tileIndex = c.tile
            stampFlipX = c.flipX
            stampFlipY = c.flipY
            focusCell = p
            return
        case .tile(let i):
            guard let t = sprite.tileset?.tiles[i], t.bounds.contains(p) else { return }
            index = Int(t[p])
        case .cel, .through:
            guard sprite.size.bounds.contains(p) else { return }
            index = Int(sprite.flattened(frame: frameIndex)[p])
        }
        if secondary { background = index } else if index != 0 { foreground = index }
    }

    // MARK: Selection

    private func lift(_ base: IndexedBitmap, _ surface: Surface) -> Lifted {
        let area = clip(surface)
        if let l = lifted, l.surface == surface, l.composed == base, area == nil || l.rect == area { return l }
        let rect = area?.intersection(base.bounds) ?? base.bounds
        var ground = base
        ground.clear(rect)
        return Lifted(surface: surface, ground: ground, content: base.cropped(to: rect), origin: rect.origin)
    }

    private func liftCells(_ map: TileMap, _ key: CelKey) -> LiftedCells {
        let area = clip(.map(key))
        if let l = liftedCells, l.key == key, l.composed == map, area == nil || l.rect == area { return l }
        let rect = area?.intersection(map.bounds) ?? map.bounds
        var ground = map
        ground.fill(rect, with: .empty)
        return LiftedCells(key: key, ground: ground, content: map.cropped(to: rect), origin: rect.origin)
    }

    func selectAll() {
        endStroke()
        if activePane == .stage { selection = sprite.size.bounds }
    }
    func deselect() { endStroke(); selection = nil }

    /// The surface for whole-area commands, which treat a tile layer as tiles.
    private var commandSurface: Surface { surface(activePane, .move) }

    /// By pixels, or by whole tiles on a tile layer's stage.
    func nudge(_ dx: Int, _ dy: Int) {
        endStroke()
        let surface = commandSurface
        guard canEdit(surface) else { return }
        if case .map(let key) = surface {
            var l = liftCells(sprite.map(key), key)
            l.origin = PixelPoint(l.origin.x + dx, l.origin.y + dy)
            if selection != nil { selection = pixels(l.rect) }
            dropInvisibleSelection()
            commitMap(l.composed, key, "Move", coalesce: "nudge")
            liftedCells = l
        } else {
            var l = lift(bitmap(of: surface), surface)
            l.origin = PixelPoint(l.origin.x + dx, l.origin.y + dy)
            if selection != nil, activePane == .stage { selection = l.rect }
            dropInvisibleSelection()
            commitBitmap(l.composed, surface, "Move", coalesce: "nudge")
            lifted = l
        }
    }

    func deleteSelection() {
        endStroke()
        let surface = commandSurface
        guard canEdit(surface) else { return }
        if case .map(let key) = surface {
            var m = sprite.map(key)
            m.fill(clip(surface) ?? m.bounds, with: .empty)
            commitMap(m, key, "Clear")
        } else {
            var b = bitmap(of: surface)
            b.clear(clip(surface) ?? b.bounds)
            commitBitmap(b, surface, "Clear")
        }
    }

    func flip(horizontally: Bool) {
        endStroke()
        let surface = commandSurface, name = horizontally ? "Flip Horizontal" : "Flip Vertical"
        guard canEdit(surface) else { return }
        if case .map(let key) = surface {
            var m = sprite.map(key)
            let rect = (clip(surface) ?? m.bounds).intersection(m.bounds)
            guard !rect.isEmpty else { return }
            m.blit(m.cropped(to: rect).flipped(horizontally: horizontally), at: rect.origin, opaque: true)
            commitMap(m, key, name)
        } else {
            var b = bitmap(of: surface)
            let rect = (clip(surface) ?? b.bounds).intersection(b.bounds)
            guard !rect.isEmpty else { return }
            b.blit(b.cropped(to: rect).flipped(horizontally: horizontally), at: rect.origin, opaque: true)
            commitBitmap(b, surface, name)
        }
    }

    // MARK: Pasteboard

    /// Indices plus the palette they refer to, so pasting between documents can match colours.
    private struct Clip: Codable {
        var width: Int, height: Int
        var pixels: Data
        var palette: Palette
        var x: Int, y: Int
    }
    /// Replaceable so tests never touch the real clipboard.
    @ObservationIgnored var pasteboard = NSPasteboard.general
    private static let clipType = NSPasteboard.PasteboardType("dev.immij.pixels")

    var canPaste: Bool {
        pasteboard.availableType(from: [Self.clipType, Self.cellType, .png, .tiff]) != nil
    }

    /// Tiles by number, so only meaningful with the same tileset.
    private struct CellClip: Codable {
        var width: Int, height: Int
        var cells: String
        var x: Int, y: Int
    }
    private static let cellType = NSPasteboard.PasteboardType("dev.immij.tiles")

    func copy() {
        endStroke()
        let surface = commandSurface, pb = pasteboard
        if case .map(let key) = surface {
            let m = sprite.map(key)
            let rect = (clip(surface) ?? m.bounds).intersection(m.bounds)
            guard !rect.isEmpty, let set = sprite.tileset else { return }
            let part = m.cropped(to: rect)
            guard let data = try? JSONEncoder().encode(CellClip(width: rect.width, height: rect.height, cells: part.csv, x: rect.x, y: rect.y)) else { return }
            pb.clearContents()
            pb.setData(data, forType: Self.cellType)
            // Other apps get a picture.
            let area = pixels(rect).intersection(sprite.size.bounds)
            pb.setData(PNG.encode(LayerContent.tiles(m, set).expanded(sprite.size).cropped(to: area), palette: sprite.palette, transparent: true), forType: .png)
            return
        }
        let art = bitmap(of: surface)
        let rect = (clip(surface) ?? art.bounds).intersection(art.bounds)
        guard !rect.isEmpty else { return }
        let b = art.cropped(to: rect)
        let clip = Clip(width: b.width, height: b.height, pixels: Data(b.pixels), palette: sprite.palette, x: rect.x, y: rect.y)
        guard let data = try? JSONEncoder().encode(clip) else { return }
        pb.clearContents()
        pb.setData(data, forType: Self.clipType)
        pb.setData(PNG.encode(b, palette: sprite.palette, transparent: true), forType: .png)
    }

    func cut() { copy(); deleteSelection() }

    func paste() {
        endStroke()
        let surface = commandSurface
        guard canEdit(surface) else { return }
        let pb = pasteboard
        if case .map(let key) = surface {
            pasteCells(key)
            return
        }
        var content: IndexedBitmap
        var source: Palette
        var origin = PixelPoint(0, 0)
        if let data = pb.data(forType: Self.clipType), let c = try? JSONDecoder().decode(Clip.self, from: data),
           PixelSize(c.width, c.height).isValid, c.pixels.count == c.width * c.height {
            content = IndexedBitmap(size: PixelSize(c.width, c.height), pixels: Array(c.pixels))
            source = c.palette
            origin = PixelPoint(c.x, c.y)
        } else if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            do {
                let s = try ImageImport.sprite(from: data, name: "")
                content = s.flattened(frame: 0)
                source = s.palette
            } catch {
                say(error.localizedDescription)
                return
            }
        } else { return }

        if source.colors != sprite.palette.colors {
            content.remap((0..<256).map { i in
                i == 0 || i >= source.count ? 0 : UInt8(sprite.palette.nearestIndex(to: source[i]))
            })
        }
        // A clip from a bigger canvas could land entirely out of view.
        if content.bounds.offsetBy(origin.x, origin.y).intersection(sprite.size.bounds).isEmpty { origin = PixelPoint(0, 0) }
        let base = bitmap(of: surface)
        if case .tile = surface { origin = PixelPoint(0, 0) }
        let l = Lifted(surface: surface, ground: base, content: content, origin: origin)
        commitBitmap(l.composed, surface, "Paste")
        lifted = l
        if activePane == .stage { selection = l.rect }
        dropInvisibleSelection()
        tool = .move
    }

    private func pasteCells(_ key: CelKey) {
        guard let data = pasteboard.data(forType: Self.cellType), let c = try? JSONDecoder().decode(CellClip.self, from: data),
              PixelSize(c.width, c.height).isValid, let content = TileMap(csv: c.cells, size: PixelSize(c.width, c.height)),
              content.maxTile < (sprite.tileset?.count ?? 0) else {
            say("Only tiles from this tileset can be pasted here. Paste pixels into a tile instead.")
            return
        }
        let map = sprite.map(key)
        var origin = PixelPoint(c.x, c.y)
        if content.bounds.offsetBy(origin.x, origin.y).intersection(map.bounds).isEmpty { origin = PixelPoint(0, 0) }
        let l = LiftedCells(key: key, ground: map, content: content, origin: origin)
        commitMap(l.composed, key, "Paste")
        liftedCells = l
        selection = pixels(l.rect)
        dropInvisibleSelection()
        tool = .move
    }

    // MARK: Scenes

    /// Shared by the canvas and, except mid-playback, the preview.
    @ObservationIgnored let layerTextures = TextureStack()
    @ObservationIgnored let onionTextures = TextureStack()
    @ObservationIgnored private let playbackTextures = TextureStack()

    var previewTextures: TextureStack { previewFrame == frameIndex ? layerTextures : playbackTextures }

    /// For the tile pane.
    @ObservationIgnored let tileTextures = TextureStack()

    /// Flattened neighbours, kept only while they're on screen as onion skins.
    @ObservationIgnored private var onionCache: [UUID: (stack: [LayerContent], flat: IndexedBitmap)] = [:]

    private func onionBitmap(_ index: Int) -> IndexedBitmap {
        let id = sprite.frames[index].id, stack = sprite.visibleContent(frame: index)
        if let c = onionCache[id], c.stack == stack { return c.flat }
        let flat = Sprite.flatten(stack, size: sprite.size)
        onionCache[id] = (stack, flat)
        return flat
    }

    /// Tile layers as pixels, only for frames on screen.
    @ObservationIgnored private var expansions: [CelKey: (content: LayerContent, bitmap: IndexedBitmap)] = [:]

    private func expanded(_ content: LayerContent, _ key: CelKey) -> IndexedBitmap {
        if case .pixels(let b) = content { return b }
        if let e = expansions[key], e.content == content { return e.bitmap }
        let b = content.expanded(sprite.size)
        expansions[key] = (content, b)
        return b
    }

    private var shownTileset: Tileset? { if case .tiles(let set, _, _) = live { set } else { sprite.tileset } }

    private func shownMap(_ key: CelKey) -> TileMap? {
        if case .tiles(_, key, let map?) = live { map } else { sprite.maps[key] }
    }

    /// Non-blank layers as drawn, mid-stroke included, so empty ones cost nothing on the GPU.
    /// `ghost` shows the tile that a click would place.
    private func stack(frame index: Int, ghost: Bool) -> [IndexedBitmap] {
        let frame = sprite.frames[index].id
        return sprite.layers.compactMap { l in
            guard l.isVisible else { return nil }
            let key = CelKey(layer: l.id, frame: frame)
            if l.isTiles {
                guard let set = shownTileset else { return nil }
                var map = shownMap(key)
                if ghost, key == celKey, let g = ghostCells {
                    var m = map ?? sprite.map(key)
                    m.fill(g, with: stamp)
                    map = m
                }
                return map.map { expanded(.tiles($0, set), key) }
            }
            if case .cel(key, let b) = live { return b }
            return sprite.cels[key]
        }
    }

    private var ghostCells: PixelRect? {
        guard let hover, stroke == nil, tool == .pencil, isTileLayer, !drawsOnStage, tileIndex > 0, !layer.isLocked else { return nil }
        let r = Raster.brushRect(at: cell(at: hover), size: brushSize)
        return clip(.map(celKey)).map(r.intersection) ?? r
    }

    /// What the pointer outlines on the stage: pixels, or whole tiles.
    var stageCursor: PixelRect? {
        guard let hover, stroke == nil, tool.usesBrush || tool.drawsColor else { return nil }
        let size = tool.usesBrush ? brushSize : 1
        if isTileLayer && !drawsOnStage { return pixels(Raster.brushRect(at: cell(at: hover), size: size)) }
        return Raster.brushRect(at: hover, size: size)
    }

    /// Where else a change to a tile will show: the one being edited, or the one under the
    /// pointer when drawing on the stage.
    var tileHighlight: RenderHighlight? {
        guard isTileLayer, let set = shownTileset, let map = shownMap(celKey) else { return nil }
        var tile = isPointerInTilePane ? tileIndex : 0
        if drawsOnStage, let hover {
            let c = cell(at: hover)
            if map.bounds.contains(c) { tile = map[c.x, c.y].tile }
        }
        return tile > 0 ? RenderHighlight(map: map, tile: tile, tileSize: set.tileSize) : nil
    }

    /// The tile pane: the tile, in its surroundings. `focus` is the editable part.
    var tileScene: (scene: RenderScene, focus: PixelRect)? {
        guard let set = shownTileset, set.tiles.indices.contains(tileIndex) else { return nil }
        let tile = set.tiles[tileIndex], w = set.tileSize.width, h = set.tileSize.height
        func scene(_ b: IndexedBitmap) -> RenderScene {
            RenderScene(size: b.size, layers: b.isBlank ? [] : [b], palette: sprite.palette, isIndexZeroTransparent: sprite.isIndexZeroTransparent)
        }
        guard tileIndex > 0, tileContext != .none else { return (scene(tile), tile.bounds) }
        var out = IndexedBitmap(size: PixelSize(3 * w, 3 * h))
        if tileContext == .stage, let f = focusCell, let map = shownMap(celKey), map.bounds.contains(f), map[f.x, f.y].tile == tileIndex {
            for dy in -1...1 {
                for dx in -1...1 where map.bounds.contains(PixelPoint(f.x + dx, f.y + dy)) {
                    out.blit(set.oriented(map[f.x + dx, f.y + dy]), at: PixelPoint((dx + 1) * w, (dy + 1) * h))
                }
            }
            // Turn the surroundings to match the tile as it's drawn, not as that cell mirrors it.
            if map[f.x, f.y].flipX { out = out.flipped(horizontally: true) }
            if map[f.x, f.y].flipY { out = out.flipped(horizontally: false) }
        } else {
            for y in 0..<3 { for x in 0..<3 { out.blit(tile, at: PixelPoint(x * w, y * h)) } }
        }
        let focus = PixelRect(x: w, y: h, width: w, height: h)
        out.blit(tile, at: focus.origin, opaque: true)
        return (scene(out), focus)
    }

    func scene(frame index: Int, onion: Bool) -> RenderScene {
        var scene = RenderScene(
            size: sprite.size,
            layers: stack(frame: index, ghost: onion),
            palette: sprite.palette,
            isIndexZeroTransparent: sprite.isIndexZeroTransparent)
        if onion {
            let shown = [sprite.frames[frameIndex].id, sprite.frames[previewFrame].id]
            expansions = expansions.filter { shown.contains($0.key.frame) && sprite.layerIndex($0.key.layer) != nil }
        }
        if onion && !showsOnionSkin { onionCache = [:] }
        if onion && showsOnionSkin {
            let near = Set(sprite.frames[max(0, index - onionBefore)...min(sprite.frames.count - 1, index + onionAfter)].map(\.id))
            onionCache = onionCache.filter { near.contains($0.key) }
            // Farthest first so nearer ghosts draw on top.
            for d in stride(from: max(onionBefore, onionAfter), to: 0, by: -1) {
                let alpha = Float(0.5) / Float(d)
                if d <= onionBefore, index - d >= 0 {
                    scene.onions.append(.init(bitmap: onionBitmap(index - d), tint: SIMD4(0.95, 0.25, 0.25, alpha)))
                }
                if d <= onionAfter, index + d < sprite.frames.count {
                    scene.onions.append(.init(bitmap: onionBitmap(index + d), tint: SIMD4(0.2, 0.45, 1, alpha)))
                }
            }
        }
        return scene
    }

    var previewFrame: Int { isPlaying ? playbackFrame : frameIndex }

    // MARK: Thumbnails

    /// Twice the largest size any thumbnail is shown at, in points.
    private static let thumbnailPixels = 88

    private struct CachedThumbnail {
        let stack: [LayerContent], palette: Palette, transparent: Bool
        let image: CGImage
    }
    /// The keys share pixel storage with the sprite; only the small images are extra.
    @ObservationIgnored private var thumbnails: [UUID: CachedThumbnail] = [:]

    private func thumbnail(_ id: UUID, _ stack: [LayerContent], transparent: Bool) -> CGImage {
        if let t = thumbnails[id], t.stack == stack, t.palette == sprite.palette, t.transparent == transparent { return t.image }
        let image = ThumbnailRenderer.image(stack, size: sprite.size, palette: sprite.palette, transparent: transparent,
                                    maxDimension: Self.thumbnailPixels)
        thumbnails[id] = CachedThumbnail(stack: stack, palette: sprite.palette, transparent: transparent, image: image)
        return image
    }

    /// By identity rather than index: a removed frame's cell can be evaluated once more.
    func frameThumbnail(_ id: Frame.ID) -> CGImage? {
        guard let i = sprite.frames.firstIndex(where: { $0.id == id }) else { return nil }
        return thumbnail(id, sprite.visibleContent(frame: i), transparent: sprite.isIndexZeroTransparent)
    }

    func layerThumbnail(_ id: UUID) -> CGImage {
        let content = sprite.content(CelKey(layer: id, frame: sprite.frames[frameIndex].id))
        return thumbnail(id, content.map { [$0] } ?? [], transparent: true)
    }

    @ObservationIgnored private var tileThumbnails: [(tile: IndexedBitmap, palette: Palette, image: CGImage)?] = []

    /// Nil for a tile that has just gone away.
    func tileThumbnail(_ i: Int) -> CGImage? {
        guard let set = sprite.tileset, set.tiles.indices.contains(i) else { return nil }
        if tileThumbnails.count != set.count { tileThumbnails = Array(tileThumbnails.prefix(set.count)) + Array(repeating: nil, count: max(0, set.count - tileThumbnails.count)) }
        if let t = tileThumbnails[i], t.tile == set.tiles[i], t.palette == sprite.palette { return t.image }
        let image = ThumbnailRenderer.image([.pixels(set.tiles[i])], size: set.tileSize, palette: sprite.palette, transparent: true, maxDimension: 64)
        tileThumbnails[i] = (set.tiles[i], sprite.palette, image)
        return image
    }

    /// Drops thumbnails for deleted layers and frames, which would otherwise pin their pixels.
    private func pruneCaches() {
        let alive = Set(sprite.layers.map(\.id)).union(sprite.frames.map(\.id))
        if thumbnails.keys.contains(where: { !alive.contains($0) }) {
            thumbnails = thumbnails.filter { alive.contains($0.key) }
        }
    }

    // MARK: Playback

    func togglePlayback() {
        if isPlaying { stopPlayback(); return }
        guard sprite.frames.count > 1 else { return }
        isPlaying = true
        playbackFrame = frameIndex
        notifyDisplays()
        playback = Task { [weak self] in
            var deadline = ContinuousClock.now
            while !Task.isCancelled {
                guard let ms = self?.playbackDurationMS else { return }
                // An absolute deadline keeps long loops from drifting.
                deadline = max(deadline + .milliseconds(ms), ContinuousClock.now - .milliseconds(100))
                try? await Task.sleep(until: deadline, clock: .continuous)
                guard !Task.isCancelled, let self else { return }
                playbackFrame = (playbackFrame + 1) % sprite.frames.count
                notifyDisplays()
            }
        }
    }

    private var playbackDurationMS: Int { sprite.frames[playbackFrame].durationMS }

    func stopPlayback() {
        playback?.cancel()
        playback = nil
        isPlaying = false
        playbackTextures.purge()
        notifyDisplays()
    }
}
