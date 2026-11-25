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

    var showsPixelGrid = true { didSet { notifyDisplays() } }
    var showsTileGrid = false { didSet { notifyDisplays() } }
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
    @ObservationIgnored private let displays = NSHashTable<AnyObject>.weakObjects()
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init(document: SpriteDocument) {
        self.document = document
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
        thumbnails = [:]
        onionCache = [:]
        for case let d as SpriteDisplay in displays.allObjects { d.releaseBuffers() }
        layerTextures.purge()
        onionTextures.purge()
        playbackTextures.purge()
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
        lifted = nil // Movers set it again after committing.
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

    // MARK: Strokes

    private struct Stroke {
        var key: CelKey
        var base: IndexedBitmap
        var tool: Tool
        var index: UInt8
        var start: PixelPoint
        var last: PixelPoint
        var path: [PixelPoint]
        var lifted: Lifted?
        var originalSelection: PixelRect?
    }

    /// Pixels being moved, kept after the drop so a second drag doesn't scoop up what's beneath.
    private struct Lifted {
        var key: CelKey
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

    @ObservationIgnored private var stroke: Stroke?
    @ObservationIgnored private(set) var live: (key: CelKey, bitmap: IndexedBitmap)?
    @ObservationIgnored private var lifted: Lifted?
    @ObservationIgnored private var lastPencilPoint: PixelPoint?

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

    private func setLive(_ bitmap: IndexedBitmap, _ key: CelKey) {
        live = (key, bitmap)
        notifyDisplays()
    }

    func pointerDown(at p: PixelPoint, secondary: Bool, modifiers: NSEvent.ModifierFlags) {
        endStroke()
        if tool == .tracing { return } // Placed in fractions of a pixel; see Editor+Tracing.
        var tool = tool
        if modifiers.contains(.option), tool.drawsColor || tool == .eraser { tool = .eyedropper }
        if tool == .eyedropper {
            stroke = Stroke(key: celKey, base: sprite.cel(celKey), tool: tool, index: 0, start: p, last: p, path: [])
            pickColor(at: p, secondary: secondary)
            return
        }
        if tool == .select {
            stroke = Stroke(key: celKey, base: sprite.cel(celKey), tool: tool, index: 0, start: p, last: p, path: [],
                            originalSelection: selection)
            return
        }
        guard canEditLayer() else { return }

        let index = tool == .eraser ? 0 : UInt8(secondary ? background : foreground)
        let key = celKey, base = sprite.cel(key)
        var s = Stroke(key: key, base: base, tool: tool, index: index, start: p, last: p, path: [p],
                       originalSelection: selection)
        switch tool {
        case .fill:
            var b = base
            b.floodFill(from: p, index: index, contiguous: isFillContiguous, clip: selection)
            commitCel(b, key, "Fill")
            return
        case .pencil, .eraser:
            if modifiers.contains(.shift), let from = lastPencilPoint {
                s.path = Raster.line(from, p)
            }
            stroke = s
            drawFreehand(adding: s.path)
        case .move:
            s.lifted = lift(base, key)
            stroke = s
        default:
            stroke = s
            drawShape(to: p, constrained: modifiers.contains(.shift))
        }
    }

    func pointerDragged(to p: PixelPoint, secondary: Bool, modifiers: NSEvent.ModifierFlags) {
        guard var s = stroke else { return }
        guard p != s.last || s.tool.hasFilledOption || s.tool == .line else { return }
        switch s.tool {
        case .eyedropper:
            pickColor(at: p, secondary: secondary)
        case .pencil, .eraser:
            let segment = Array(Raster.line(s.last, p).dropFirst())
            s.path += segment
            s.last = p
            stroke = s
            drawFreehand(adding: segment)
            return
        case .select:
            let end = modifiers.contains(.shift) ? squared(from: s.start, to: p) : p
            let r = PixelRect(s.start, end).intersection(sprite.size.bounds)
            selection = r.isEmpty ? nil : r
        case .move:
            var l = s.lifted!
            l.origin = PixelPoint(l.origin.x + p.x - s.last.x, l.origin.y + p.y - s.last.y)
            s.lifted = l
            s.last = p
            stroke = s
            if s.originalSelection != nil { selection = l.rect }
            setLive(l.composed, s.key)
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
        let result = live
        live = nil
        switch s.tool {
        case .select, .eyedropper: return
        case .move:
            guard let l = s.lifted, let result else { return }
            if s.originalSelection != nil { selection = l.rect }
            // Here too, since moving blank pixels changes nothing and so never commits.
            dropInvisibleSelection()
            commitCel(result.bitmap, s.key, "Move")
            lifted = l
        default:
            if s.tool == .pencil || s.tool == .eraser { lastPencilPoint = s.path.last }
            if let result { commitCel(result.bitmap, s.key, s.tool == .eraser ? "Erase" : "Draw \(s.tool.name)") }
        }
    }

    func cancelStroke() {
        if tracingDrag != nil {
            tracingDrag = nil
            notifyDisplays()
        }
        guard let s = stroke else { return }
        stroke = nil
        live = nil
        if s.tool == .select || s.tool == .move { selection = s.originalSelection }
        notifyDisplays()
    }

    private func commitCel(_ bitmap: IndexedBitmap, _ key: CelKey, _ name: String) {
        var s = sprite
        s.setCel(bitmap, for: key)
        if s == sprite { notifyDisplays() } else { commit(s, name) }
    }

    private func drawFreehand(adding segment: [PixelPoint]) {
        guard let s = stroke else { return }
        if brushSize == 1 && isPixelPerfect && s.tool == .pencil {
            // Corner removal can retract earlier pixels, so redraw from the base.
            var b = s.base
            b.stamp(Raster.pixelPerfect(s.path), index: s.index, clip: selection)
            setLive(b, s.key)
        } else {
            var b = live?.bitmap ?? s.base
            live = nil // Drop the other reference so the stamp can mutate in place.
            b.stamp(segment, brush: brushSize, index: s.index, clip: selection)
            setLive(b, s.key)
        }
    }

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
        switch s.tool {
        case .line:
            let end = constrained ? snapped(from: s.start, to: p) : p
            b.stamp(Raster.line(s.start, end), brush: brushSize, index: s.index, clip: selection)
        case .rectangle:
            let r = PixelRect(s.start, constrained ? squared(from: s.start, to: p) : p)
            b.drawRectangle(r, filled: isFilled, index: s.index, clip: selection)
        case .ellipse:
            let r = PixelRect(s.start, constrained ? squared(from: s.start, to: p) : p)
            b.drawEllipse(r, filled: isFilled, index: s.index, clip: selection)
        default: return
        }
        setLive(b, s.key)
    }

    private func pickColor(at p: PixelPoint, secondary: Bool) {
        guard sprite.size.bounds.contains(p) else { return }
        let index = Int(sprite.flattened(frame: frameIndex)[p])
        if secondary { background = index } else if index != 0 { foreground = index }
    }

    // MARK: Selection

    private func lift(_ base: IndexedBitmap, _ key: CelKey) -> Lifted {
        if let l = lifted, l.key == key, l.composed == base, selection == nil || l.rect == selection {
            return l
        }
        let rect = selection?.intersection(base.bounds) ?? base.bounds
        var ground = base
        ground.clear(rect)
        return Lifted(key: key, ground: ground, content: base.cropped(to: rect), origin: rect.origin)
    }

    func selectAll() { endStroke(); selection = sprite.size.bounds }
    func deselect() { endStroke(); selection = nil }

    func nudge(_ dx: Int, _ dy: Int) {
        endStroke()
        guard canEditLayer() else { return }
        let key = celKey
        var l = lift(sprite.cel(key), key)
        l.origin = PixelPoint(l.origin.x + dx, l.origin.y + dy)
        var s = sprite
        s.setCel(l.composed, for: key)
        if selection != nil { selection = l.rect }
        dropInvisibleSelection()
        commit(s, "Move", coalesce: "nudge")
        lifted = l
    }

    func deleteSelection() {
        endStroke()
        guard canEditLayer() else { return }
        var b = sprite.cel(celKey)
        b.clear(selection ?? b.bounds)
        commitCel(b, celKey, "Clear")
    }

    func flip(horizontally: Bool) {
        endStroke()
        guard canEditLayer() else { return }
        var b = sprite.cel(celKey)
        let rect = (selection ?? b.bounds).intersection(b.bounds)
        guard !rect.isEmpty else { return }
        b.blit(b.cropped(to: rect).flipped(horizontally: horizontally), at: rect.origin, opaque: true)
        commitCel(b, celKey, horizontally ? "Flip Horizontal" : "Flip Vertical")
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
        pasteboard.availableType(from: [Self.clipType, .png, .tiff]) != nil
    }

    func copy() {
        endStroke()
        let cel = sprite.cel(celKey)
        let rect = (selection ?? cel.bounds).intersection(cel.bounds)
        guard !rect.isEmpty else { return }
        let b = cel.cropped(to: rect)
        let clip = Clip(width: b.width, height: b.height, pixels: Data(b.pixels), palette: sprite.palette, x: rect.x, y: rect.y)
        guard let data = try? JSONEncoder().encode(clip) else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.setData(data, forType: Self.clipType)
        pb.setData(PNG.encode(b, palette: sprite.palette, transparent: true), forType: .png)
    }

    func cut() { copy(); deleteSelection() }

    func paste() {
        endStroke()
        guard canEditLayer() else { return }
        let pb = pasteboard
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
        let key = celKey
        let l = Lifted(key: key, ground: sprite.cel(key), content: content, origin: origin)
        commitCel(l.composed, key, "Paste")
        lifted = l
        selection = l.rect
        dropInvisibleSelection()
        tool = .move
    }

    // MARK: Scenes

    /// Shared by the canvas and, except mid-playback, the preview.
    @ObservationIgnored let layerTextures = TextureStack()
    @ObservationIgnored let onionTextures = TextureStack()
    @ObservationIgnored private let playbackTextures = TextureStack()

    var previewTextures: TextureStack { previewFrame == frameIndex ? layerTextures : playbackTextures }

    /// Flattened neighbours, kept only while they're on screen as onion skins.
    @ObservationIgnored private var onionCache: [UUID: (stack: [IndexedBitmap], flat: IndexedBitmap)] = [:]

    private func onionBitmap(_ index: Int) -> IndexedBitmap {
        let id = sprite.frames[index].id, stack = sprite.visibleCels(frame: index)
        if let c = onionCache[id], c.stack == stack { return c.flat }
        let flat = Sprite.flatten(stack, size: sprite.size)
        onionCache[id] = (stack, flat)
        return flat
    }

    /// Non-blank cels only, so empty layers cost nothing on the GPU.
    private func stack(frame index: Int) -> [IndexedBitmap] {
        let frame = sprite.frames[index].id
        guard let live, live.key.frame == frame else { return sprite.visibleCels(frame: index) }
        return sprite.layers.compactMap { l in
            guard l.isVisible else { return nil }
            return l.id == live.key.layer ? live.bitmap : sprite.cels[CelKey(layer: l.id, frame: frame)]
        }
    }

    func scene(frame index: Int, onion: Bool) -> RenderScene {
        var scene = RenderScene(
            size: sprite.size,
            layers: stack(frame: index),
            palette: sprite.palette,
            isIndexZeroTransparent: sprite.isIndexZeroTransparent)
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
        let stack: [IndexedBitmap], palette: Palette, transparent: Bool
        let image: CGImage
    }
    /// The keys share pixel storage with the sprite; only the small images are extra.
    @ObservationIgnored private var thumbnails: [UUID: CachedThumbnail] = [:]

    private func thumbnail(_ id: UUID, _ stack: [IndexedBitmap], transparent: Bool) -> CGImage {
        if let t = thumbnails[id], t.stack == stack, t.palette == sprite.palette, t.transparent == transparent { return t.image }
        let image = ThumbnailRenderer.image(stack, size: sprite.size, palette: sprite.palette, transparent: transparent,
                                    maxDimension: Self.thumbnailPixels)
        thumbnails[id] = CachedThumbnail(stack: stack, palette: sprite.palette, transparent: transparent, image: image)
        return image
    }

    /// By identity rather than index: a removed frame's cell can be evaluated once more.
    func frameThumbnail(_ id: Frame.ID) -> CGImage? {
        guard let i = sprite.frames.firstIndex(where: { $0.id == id }) else { return nil }
        return thumbnail(id, sprite.visibleCels(frame: i), transparent: sprite.isIndexZeroTransparent)
    }

    func layerThumbnail(_ id: UUID) -> CGImage {
        let cel = sprite.cels[CelKey(layer: id, frame: sprite.frames[frameIndex].id)]
        return thumbnail(id, cel.map { [$0] } ?? [], transparent: true)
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
