import AppKit
import ImmijCore
import MetalKit
import SwiftUI
import UniformTypeIdentifiers

extension MTKView {
    /// Frees the layer's buffers, including the one on screen. Only for views that won't draw again.
    fileprivate func dropDrawables() {
        delegate = nil
        autoResizeDrawable = false
        releaseDrawables()
        layer = CALayer()
    }
}

/// The main editing surface. Draws on demand; nothing runs while idle.
final class CanvasView: MTKView, SpriteDisplay, NSUserInterfaceValidations {
    static let zoomSteps: [Double] = [0.125, 0.25, 0.5, 1, 2, 3, 4, 6, 8, 10, 12, 16, 20, 24, 32, 40, 48, 64, 96, 128]

    private let editor: Editor
    let pane: Editor.Pane
    /// Image-space point shown at the centre of the visible area.
    private var center = CGPoint.zero
    private var zoom = 1.0 { didSet { if pane == .stage, editor.zoom != zoom { editor.zoom = zoom } } }
    private var pinch = 1.0
    private var needsFit = true
    private(set) var isSpaceDown = false
    private var panFrom: CGPoint?
    private var isSecondaryStroke = false
    private var keyMonitor: Any?
    private var antsTimer: Timer?
    private var phase: Float = 0
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init(editor: Editor, pane: Editor.Pane = .stage) {
        self.editor = editor
        self.pane = pane
        super.init(frame: .zero, device: Renderer.device)
        colorPixelFormat = Renderer.pixelFormat
        // Palette values are sRGB bytes; tagging the layer keeps them exact on wide-gamut displays.
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isPaused = true
        enableSetNeedsDisplay = true
        framebufferOnly = true
        // On-demand drawing never needs a third buffer, and each is the size of the canvas.
        (layer as? CAMetalLayer)?.maximumDrawableCount = 2
        if pane == .stage { editor.canvas = self } else { editor.tileCanvas = self }
        editor.addDisplay(self)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(pane == .stage ? "Canvas" : "Tile")
        if pane == .stage { registerForDraggedTypes([.fileURL, .png, .tiff]) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        editor.activePane = pane
        return super.becomeFirstResponder()
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Without this a drag on the canvas could move the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
        guard let window else { stopAnts(); return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: window)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(releaseSpace), name: NSWindow.didResignKeyNotification, object: window)
        // One per window: the stage handles keys for both panes.
        if pane == .stage { keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, event.window === self.window, self.handleKey(event) else { return event }
            return nil
        } }
        if pane == .tile { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window.makeFirstResponder(self)
            // After first responder, so a restored window still focuses the canvas.
            self.spriteDidChange()
        }
    }

    /// The key-up may go elsewhere once focus moves, which would leave panning stuck on.
    @objc private func releaseSpace() {
        guard isSpaceDown else { return }
        isSpaceDown = false
        needsDisplay = true
    }

    override func resignFirstResponder() -> Bool {
        releaseSpace()
        return super.resignFirstResponder()
    }

    @objc private func windowWillClose(_ note: Notification) {
        NSEvent.isMouseCoalescingEnabled = true
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        stopAnts()
        editor.windowWillClose()
    }

    func releaseBuffers() { dropDrawables() }

    // MARK: Drawing

    /// Pixels in the picture being shown, and where the editable part starts in it.
    private var pictureSize: PixelSize { pane == .stage ? editor.sprite.size : editor.tileScene?.scene.size ?? PixelSize(8, 8) }
    private var pictureOrigin: PixelPoint { pane == .stage ? PixelPoint(0, 0) : editor.tileScene?.focus.origin ?? PixelPoint(0, 0) }
    private var shownSize: PixelSize?

    func spriteDidChange() {
        guard !editor.isClosed else { return }
        needsDisplay = true
        if pane == .tile {
            // A different tile size or surroundings needs a fresh view.
            if shownSize != pictureSize { needsFit = true; shownSize = pictureSize }
            return
        }
        if editor.selection != nil, !reduceMotion { startAnts() } else { stopAnts() }
    }

    private func startAnts() {
        guard antsTimer == nil, window != nil else { return }
        antsTimer = Timer.scheduledTimer(withTimeInterval: 1 / 12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.phase += Float(self.backing)
                self.needsDisplay = true
            }
        }
    }

    private func stopAnts() {
        antsTimer?.invalidate()
        antsTimer = nil
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if isFitted { needsFit = true }
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private var backing: Double { Double(window?.backingScaleFactor ?? 2) }

    /// Space taken by SwiftUI overlays, which AppKit's safe area doesn't know about.
    var overlayInsets = NSEdgeInsets() {
        didSet {
            guard overlayInsets.bottom != oldValue.bottom || overlayInsets.left != oldValue.left else { return }
            // Follow layout until the person has chosen their own view of the art.
            if isFitted { needsFit = true }
            needsDisplay = true
        }
    }
    private var isFitted = false

    /// The part of the view not covered by the toolbar, tools or timeline, in drawable pixels, top-left origin.
    private var visibleArea: CGRect {
        let s = safeAreaInsets, o = overlayInsets
        let r = CGRect(x: s.left + o.left, y: s.top, width: bounds.width - s.left - s.right - o.left,
                       height: bounds.height - s.top - max(s.bottom, o.bottom))
        return CGRect(x: r.minX * backing, y: r.minY * backing, width: max(1, r.width * backing), height: max(1, r.height * backing))
    }

    private var origin: CGPoint {
        // Whole drawable pixels keep nearest-neighbour edges crisp.
        CGPoint(x: (visibleArea.midX - center.x * zoom).rounded(), y: (visibleArea.midY - center.y * zoom).rounded())
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !editor.isClosed else { return }
        if needsFit, bounds.width > 50, bounds.height > 50 {
            needsFit = false
            fit()
        }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        if pane == .tile { drawTile(pass, drawable); return }
        var overlay = RenderOverlay()
        overlay.pixelGrid = editor.showsPixelGrid
        overlay.tileSize = editor.isTileLayer ? editor.sprite.tileset?.tileSize
            : editor.showsTileGrid ? PixelSize(editor.tileSize, editor.tileSize) : nil
        overlay.highlight = editor.tileHighlight
        overlay.selection = editor.selection
        overlay.phase = phase
        overlay.tracing = editor.tracingOverlay
        if !isSpaceDown, let cursor = editor.stageCursor {
            overlay.cursor = cursor
            if editor.tool == .pencil, !editor.isTileLayer || editor.drawsOnStage { overlay.cursorIndex = editor.foreground }
        }
        let o = origin
        Renderer.render(
            editor.scene(frame: editor.frameIndex, onion: true),
            overlay: overlay,
            viewport: RenderViewport(origin: SIMD2(Float(o.x), Float(o.y)), scale: Float(zoom), contentScale: Float(backing),
                                     isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua),
            layers: editor.layerTextures, onions: editor.onionTextures,
            pass: pass, present: drawable)
    }

    private func drawTile(_ pass: MTLRenderPassDescriptor, _ drawable: any CAMetalDrawable) {
        let shown = editor.tileScene
        var overlay = RenderOverlay()
        overlay.pixelGrid = editor.showsPixelGrid
        if let shown, shown.scene.size != shown.focus.size {
            overlay.focus = shown.focus
            overlay.tileSize = shown.focus.size
        }
        if let p = tileHover, let shown, editor.tileIndex > 0, !isSpaceDown, !editor.isStroking, editor.tool.usesBrush || editor.tool.drawsColor {
            overlay.cursor = Raster.brushRect(at: PixelPoint(p.x + shown.focus.x, p.y + shown.focus.y), size: editor.tool.usesBrush ? editor.brushSize : 1)
            if editor.tool == .pencil { overlay.cursorIndex = editor.foreground }
        }
        let o = origin
        let blank = RenderScene(size: PixelSize(8, 8), layers: [], palette: editor.sprite.palette, isIndexZeroTransparent: true)
        Renderer.render(
            shown?.scene ?? blank, overlay: overlay,
            viewport: RenderViewport(origin: SIMD2(Float(o.x), Float(o.y)), scale: Float(zoom), contentScale: Float(backing),
                                     isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua),
            layers: editor.tileTextures, pass: pass, present: drawable)
    }

    // MARK: Viewport

    private func drawablePoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x * backing, y: (isFlipped ? p.y : bounds.height - p.y) * backing)
    }

    private func imagePoint(_ d: CGPoint) -> CGPoint {
        CGPoint(x: (d.x - origin.x) / zoom, y: (d.y - origin.y) / zoom)
    }

    private func pixel(_ event: NSEvent) -> PixelPoint {
        let p = imagePoint(drawablePoint(event)), o = pictureOrigin
        return PixelPoint(Int(p.x.rounded(.down)) - o.x, Int(p.y.rounded(.down)) - o.y)
    }

    private func clampCenter() {
        isFitted = false
        let s = pictureSize
        center.x = min(max(center.x, 0), Double(s.width))
        center.y = min(max(center.y, 0), Double(s.height))
    }

    private func setZoom(_ z: Double, around d: CGPoint? = nil) {
        let anchor = d ?? CGPoint(x: visibleArea.midX, y: visibleArea.midY)
        let before = imagePoint(anchor)
        zoom = min(max(z, Self.zoomSteps.first!), Self.zoomSteps.last!)
        center.x = before.x - (anchor.x - visibleArea.midX) / zoom
        center.y = before.y - (anchor.y - visibleArea.midY) / zoom
        clampCenter()
        needsDisplay = true
    }

    func zoomIn() { setZoom(Self.zoomSteps.first { $0 > zoom } ?? zoom) }
    func zoomOut() { setZoom(Self.zoomSteps.last { $0 < zoom } ?? zoom) }
    func zoomActual() { setZoom(backing.rounded()) }
    func zoomToFit() { needsFit = true; needsDisplay = true }

    private func fit() {
        let s = pictureSize
        center = CGPoint(x: Double(s.width) / 2, y: Double(s.height) / 2)
        let ratio = 0.9 * min(visibleArea.width / Double(s.width), visibleArea.height / Double(s.height))
        // Integer zooms only, so every pixel is the same size.
        let z = ratio >= 1 ? ratio.rounded(.down) : Self.zoomSteps.last { $0 <= ratio } ?? Self.zoomSteps[0]
        zoom = min(z, Self.zoomSteps.last!)
        isFitted = true
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
            if event.scrollingDeltaY == 0 { return }
            if event.hasPreciseScrollingDeltas {
                continuousZoom(1 + event.scrollingDeltaY * 0.01, at: drawablePoint(event))
            } else {
                let up = event.scrollingDeltaY > 0
                setZoom((up ? Self.zoomSteps.first { $0 > zoom } : Self.zoomSteps.last { $0 < zoom }) ?? zoom, around: drawablePoint(event))
            }
        } else {
            center.x -= event.scrollingDeltaX * backing / zoom
            center.y -= event.scrollingDeltaY * backing / zoom
            clampCenter()
            needsDisplay = true
        }
        updateHover(event)
    }

    override func magnify(with event: NSEvent) {
        if event.phase == .began { pinch = zoom }
        continuousZoom(1 + event.magnification, at: drawablePoint(event))
    }

    /// Accumulates smoothly but lands on crisp zooms.
    private func continuousZoom(_ factor: Double, at d: CGPoint) {
        if abs(pinch.rounded() - zoom) > 1 && zoom >= 1 { pinch = zoom }
        pinch = min(max(pinch * factor, Self.zoomSteps.first!), Self.zoomSteps.last!)
        let snapped = pinch >= 1 ? pinch.rounded() : Self.zoomSteps.last { $0 <= pinch } ?? zoom
        if snapped != zoom { setZoom(snapped, around: d) }
    }

    // MARK: Pointer

    private var tileHover: PixelPoint?

    private func updateHover(_ event: NSEvent) {
        let p = pixel(event)
        if pane == .tile {
            let inside = editor.sprite.tileset?.tileSize.bounds.contains(p) == true
            tileHover = inside ? p : nil
            editor.isPointerInTilePane = true
            needsDisplay = true
            return
        }
        let inside = editor.sprite.size.bounds.contains(p)
        let new = inside ? p : nil
        if editor.hover != new {
            editor.hover = new
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) { updateHover(event) }
    override func mouseExited(with event: NSEvent) {
        if pane == .stage { editor.hover = nil } else { tileHover = nil; editor.isPointerInTilePane = false }
        needsDisplay = true
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor() }
    private func updateCursor() {
        if panFrom != nil { NSCursor.closedHand.set() }
        else if isSpaceDown { NSCursor.openHand.set() }
        else if editor.tool == .move || editor.tool == .tracing { NSCursor.openHand.set() }
        else { NSCursor.crosshair.set() }
    }

    private func begin(_ event: NSEvent, secondary: Bool) {
        window?.makeFirstResponder(self)
        if isSpaceDown {
            panFrom = drawablePoint(event)
            updateCursor()
            return
        }
        isSecondaryStroke = secondary
        if editor.tool == .tracing {
            guard pane == .stage else { return }
            // Corners can be grabbed from a little way off, whatever the zoom.
            if !secondary { editor.tracingDown(at: imagePoint(drawablePoint(event)), reach: 9 * backing / zoom) }
            return
        }
        NSEvent.isMouseCoalescingEnabled = false // Keep every sample of a fast stroke.
        editor.pointerDown(at: pixel(event), in: pane, secondary: secondary, modifiers: event.modifierFlags)
    }

    private func drag(_ event: NSEvent) {
        if let from = panFrom {
            let d = drawablePoint(event)
            center.x -= (d.x - from.x) / zoom
            center.y -= (d.y - from.y) / zoom
            clampCenter()
            panFrom = d
            needsDisplay = true
            return
        }
        updateHover(event)
        if editor.tracingDrag != nil {
            editor.tracingDragged(to: imagePoint(drawablePoint(event)))
            return
        }
        editor.pointerDragged(to: pixel(event), secondary: isSecondaryStroke, modifiers: event.modifierFlags)
    }

    private func finish(_ event: NSEvent) {
        NSEvent.isMouseCoalescingEnabled = true
        if panFrom != nil {
            panFrom = nil
            updateCursor()
        } else {
            editor.pointerUp()
        }
        updateHover(event)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) { begin(event, secondary: false) }
    override func mouseDragged(with event: NSEvent) { drag(event) }
    override func mouseUp(with event: NSEvent) { finish(event) }
    override func rightMouseDown(with event: NSEvent) { begin(event, secondary: true) }
    override func rightMouseDragged(with event: NSEvent) { drag(event) }
    override func rightMouseUp(with event: NSEvent) { finish(event) }
    override func otherMouseDown(with event: NSEvent) { panFrom = drawablePoint(event); updateCursor() }
    override func otherMouseDragged(with event: NSEvent) { drag(event) }
    override func otherMouseUp(with event: NSEvent) { panFrom = nil; updateCursor() }

    // MARK: Keyboard

    /// Single-key tool shortcuts, which must not fire while someone is typing a layer name.
    private func handleKey(_ event: NSEvent) -> Bool {
        if event.type == .keyUp, event.keyCode == 49, let held = [self, editor.tileCanvas].compactMap({ $0 }).first(where: \.isSpaceDown) {
            held.releaseSpace()
            held.updateCursor()
            return true
        }
        guard let window, !(window.firstResponder is NSText), window.attachedSheet == nil,
              event.modifierFlags.isDisjoint(with: [.command, .control]),
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        let focused = window.firstResponder as? CanvasView
        let canvasFocused = focused != nil && focused?.editor === editor
        // Option is only a modifier for fine tracing nudges.
        if event.modifierFlags.contains(.option) && !(editor.tool == .tracing && event.specialKey != nil) { return false }

        if key == " " {
            guard canvasFocused else { return false }
            let down = event.type == .keyDown
            if let focused, down != focused.isSpaceDown {
                focused.isSpaceDown = down
                focused.updateCursor()
                focused.needsDisplay = true
            }
            return true
        }
        guard event.type == .keyDown else { return false }

        switch event.specialKey {
        case .some(let arrow) where [.leftArrow, .rightArrow, .upArrow, .downArrow].contains(arrow):
            guard canvasFocused else { return false }
            if editor.tool == .tracing {
                let step = event.modifierFlags.contains(.option) ? 0.1 : event.modifierFlags.contains(.shift) ? 8 : 1
                switch arrow {
                case .leftArrow: editor.nudgeTracing(-step, 0)
                case .rightArrow: editor.nudgeTracing(step, 0)
                case .upArrow: editor.nudgeTracing(0, -step)
                default: editor.nudgeTracing(0, step)
                }
                return true
            }
            let step = event.modifierFlags.contains(.shift) ? 8 : 1
            switch arrow {
            case .leftArrow: editor.nudge(-step, 0)
            case .rightArrow: editor.nudge(step, 0)
            case .upArrow: editor.nudge(0, -step)
            default: editor.nudge(0, step)
            }
            return true
        case .some(.delete), .some(.deleteForward), .some(.backspace):
            guard canvasFocused, editor.selection != nil || editor.activePane == .tile else { return false }
            editor.deleteSelection()
            return true
        case .some(.carriageReturn):
            guard canvasFocused else { return false }
            editor.togglePlayback()
            return true
        case .some: return false
        case nil: break
        }

        if event.keyCode == 53 { // Escape
            guard canvasFocused else { return false }
            if editor.isStroking { editor.cancelStroke() } else { editor.deselect() }
            return true
        }
        if let tool = Tool.allCases.first(where: { String($0.key) == key }) {
            editor.tool = tool
            updateCursor()
            return true
        }
        switch key {
        case "x": editor.swapColors()
        case "t": editor.toggleTracing()
        case "h" where editor.isTileLayer: editor.stampFlipX.toggle()
        case "j" where editor.isTileLayer: editor.stampFlipY.toggle()
        case "[": editor.brushSize -= 1
        case "]": editor.brushSize += 1
        case ",": editor.stepFrame(-1)
        case ".": editor.stepFrame(1)
        default: return false
        }
        return true
    }

    // MARK: Dropping a picture to trace

    private static let imageFiles: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier],
    ]

    private func canTrace(_ board: NSPasteboard) -> Bool {
        board.canReadObject(forClasses: [NSURL.self], options: Self.imageFiles)
            // Image data alone, as from a browser. Not a file of some other kind.
            || (board.availableType(from: [.fileURL]) == nil && board.availableType(from: [.png, .tiff]) != nil)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        canTrace(sender.draggingPasteboard) ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { acceptDrop(sender.draggingPasteboard) }

    func acceptDrop(_ board: NSPasteboard) -> Bool {
        guard canTrace(board) else { return false }
        if let url = board.readObjects(forClasses: [NSURL.self], options: Self.imageFiles)?.first as? URL {
            editor.importTracing(from: url)
        } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
            editor.importTracing(name: "Dropped image") { data }
        } else {
            return false
        }
        window?.makeFirstResponder(self)
        return true
    }

    // MARK: Edit menu

    @objc func copy(_ sender: Any?) { editor.copy() }
    @objc func cut(_ sender: Any?) { editor.cut() }
    @objc func paste(_ sender: Any?) { editor.paste() }
    @objc func delete(_ sender: Any?) { editor.deleteSelection() }
    override func selectAll(_ sender: Any?) { editor.selectAll() }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(paste(_:)): editor.canPaste
        case #selector(delete(_:)): editor.selection != nil || editor.activePane == .tile
        default: true
        }
    }
}

struct SpriteCanvas: NSViewRepresentable {
    let editor: Editor
    var pane = Editor.Pane.stage
    var insets = NSEdgeInsets()
    func makeNSView(context: Context) -> CanvasView { CanvasView(editor: editor, pane: pane) }
    func updateNSView(_ view: CanvasView, context: Context) { view.overlayInsets = insets }
}

/// The actual-size preview: a fixed viewport onto the sprite, so its buffers stay small
/// however large the art is. Scroll or drag to pan when the art doesn't fit.
final class PreviewMetalView: MTKView, SpriteDisplay {
    private let editor: Editor
    /// Offset of the image from centred, in points.
    private var pan = CGPoint.zero
    var pixelScale: PreviewScale = .one { didSet { needsDisplay = true } }

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: .zero, device: Renderer.device)
        colorPixelFormat = Renderer.pixelFormat
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isPaused = true
        enableSetNeedsDisplay = true
        (layer as? CAMetalLayer)?.maximumDrawableCount = 2
        editor.addDisplay(self)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Preview")
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    func spriteDidChange() { needsDisplay = true }
    func releaseBuffers() { dropDrawables() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) { move(event.scrollingDeltaX, event.scrollingDeltaY) }
    override func mouseDragged(with event: NSEvent) { move(event.deltaX, event.deltaY) }
    override func mouseDown(with event: NSEvent) {}

    private func move(_ dx: Double, _ dy: Double) {
        pan.x += dx
        pan.y += dy
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !editor.isClosed, let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        let backing = Double(window?.backingScaleFactor ?? 2)
        let scale = pixelScale.drawablePixels(backing: backing)
        let size = editor.sprite.size
        // Half the overhang per axis: zero keeps art that fits centred.
        func limit(_ view: Double, _ image: Int) -> Double { max(0, Double(image) * scale / backing - view) / 2 }
        let lx = limit(bounds.width, size.width), ly = limit(bounds.height, size.height)
        pan = CGPoint(x: min(max(pan.x, -lx), lx), y: min(max(pan.y, -ly), ly))
        let x = ((bounds.width * backing - Double(size.width) * scale) / 2 + pan.x * backing).rounded()
        let y = ((bounds.height * backing - Double(size.height) * scale) / 2 + pan.y * backing).rounded()
        Renderer.render(
            editor.scene(frame: editor.previewFrame, onion: false), overlay: RenderOverlay(),
            viewport: RenderViewport(origin: SIMD2(Float(x), Float(y)), scale: Float(scale), contentScale: Float(backing),
                                     isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua),
            layers: editor.previewTextures, pass: pass, present: drawable)
    }
}

enum PreviewScale: String, CaseIterable, Identifiable {
    /// One image pixel per physical display pixel.
    case device
    case one, two, three, four

    var id: Self { self }
    var label: String {
        switch self {
        case .device: "Display pixel"
        case .one: "1:1"
        case .two: "2×"
        case .three: "3×"
        case .four: "4×"
        }
    }
    private var points: Double? {
        switch self {
        case .device: nil
        case .one: 1
        case .two: 2
        case .three: 3
        case .four: 4
        }
    }
    func drawablePixels(backing: Double) -> Double { points.map { $0 * backing } ?? 1 }
}

struct PreviewCanvas: NSViewRepresentable {
    let editor: Editor
    let scale: PreviewScale
    func makeNSView(context: Context) -> PreviewMetalView { PreviewMetalView(editor: editor) }
    func updateNSView(_ view: PreviewMetalView, context: Context) { view.pixelScale = scale }
}
