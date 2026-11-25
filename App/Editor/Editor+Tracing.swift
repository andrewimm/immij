import AppKit
import ImmijCore

/// Importing and positioning the picture being traced.
extension Editor {
    /// What the canvas shows: mid-drag placement if there is one.
    var shownTracing: Tracing? { tracingDrag?.current ?? sprite.tracing }

    enum TracingError: LocalizedError {
        case noImage
        var errorDescription: String? { "There's no image to trace." }
    }

    // MARK: Import

    func importTracing(from url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        importTracing(name: name) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // Check before reading, so a huge file is refused rather than loaded.
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > TracingImage.maxBytes {
                throw TracingImage.Failure.tooLarge
            }
            return try Data(contentsOf: url)
        }
    }

    /// Reads and checks off the main thread; big pictures take a moment.
    func importTracing(name: String, _ load: @escaping @Sendable () throws -> Data) {
        Task {
            do {
                let image = try await Task.detached { try TracingImage(data: load()) }.value
                guard !isClosed else { return }
                setTracing(image, name: name)
            } catch {
                say(error.localizedDescription)
            }
        }
    }

    /// A picture the same size as the one it replaces keeps its placement, so regenerating an
    /// idea and dropping it in again needs no realigning.
    func setTracing(_ image: TracingImage, name: String) {
        edit(sprite.tracing == nil ? "Add Tracing" : "Replace Tracing") { s in
            var new = Tracing(image: image, name: name, fitting: s.size)
            if let old = s.tracing {
                new.opacity = old.opacity
                new.isAbove = old.isAbove
                if old.image.width == image.width, old.image.height == image.height {
                    new.x = old.x
                    new.y = old.y
                    new.scale = old.scale
                }
            }
            s.tracing = new
        }
        tool = .tracing
    }

    var canPasteTracing: Bool { pasteboard.availableType(from: [.png, .tiff]) != nil }

    func pasteTracing() {
        guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else {
            say(TracingError.noImage.localizedDescription)
            return
        }
        importTracing(name: "Pasted image") { data }
    }

    // MARK: Adjust

    func removeTracing() {
        edit("Remove Tracing") { $0.tracing = nil }
        if tool == .tracing { tool = .pencil }
    }

    func editTracing(_ name: String, coalesce key: String? = nil, _ change: (inout Tracing) -> Void) {
        guard sprite.tracing != nil else { return }
        edit(name, coalesce: key) { s in
            if var t = s.tracing {
                change(&t)
                s.tracing = t
            }
        }
    }

    func toggleTracing() {
        editTracing(sprite.tracing?.isVisible == true ? "Hide Tracing" : "Show Tracing") { $0.isVisible.toggle() }
    }

    func nudgeTracing(_ dx: Double, _ dy: Double) {
        editTracing("Move Tracing", coalesce: "nudgeTracing") { $0.x += dx; $0.y += dy }
    }

    // MARK: Dragging

    struct TracingDrag {
        enum Mode {
            case move
            /// Scaling with the opposite corner pinned, in sprite pixels.
            case scale(fixed: CGPoint)
        }
        var mode: Mode
        var start: CGPoint
        var original: Tracing
        var current: Tracing
    }

    /// `reach` is how close, in sprite pixels, counts as grabbing a corner.
    func tracingDown(at p: CGPoint, reach: Double) {
        endStroke()
        guard let t = sprite.tracing else {
            say("Import an image to trace first")
            return
        }
        guard t.isVisible else {
            say("The tracing is hidden. Press T to show it.")
            return
        }
        let left = t.x, top = t.y, right = t.x + t.width, bottom = t.y + t.height
        let corners = [(left, top, right, bottom), (right, top, left, bottom), (left, bottom, right, top), (right, bottom, left, top)]
        let near = corners.filter { abs($0.0 - p.x) <= reach && abs($0.1 - p.y) <= reach }
            .min { hypot($0.0 - p.x, $0.1 - p.y) < hypot($1.0 - p.x, $1.1 - p.y) }
        if let c = near {
            tracingDrag = TracingDrag(mode: .scale(fixed: CGPoint(x: c.2, y: c.3)), start: p, original: t, current: t)
        } else if p.x >= left, p.x <= right, p.y >= top, p.y <= bottom {
            tracingDrag = TracingDrag(mode: .move, start: p, original: t, current: t)
        }
    }

    func tracingDragged(to p: CGPoint) {
        guard var d = tracingDrag else { return }
        d.current = d.original
        switch d.mode {
        case .move:
            d.current.x += p.x - d.start.x
            d.current.y += p.y - d.start.y
        case .scale(let fixed):
            // Project onto the original diagonal, so the picture never distorts or flips.
            let from = CGVector(dx: d.start.x - fixed.x, dy: d.start.y - fixed.y)
            let to = CGVector(dx: p.x - fixed.x, dy: p.y - fixed.y)
            let length = from.dx * from.dx + from.dy * from.dy
            guard length > 0 else { return }
            let ratio = max(0.01, (to.dx * from.dx + to.dy * from.dy) / length)
            d.current.rescale(to: d.original.scale * ratio, about: (x: Double(fixed.x), y: Double(fixed.y)))
        }
        tracingDrag = d
        refreshCanvas()
    }

    func endTracingDrag() {
        guard let d = tracingDrag else { return }
        tracingDrag = nil
        var s = sprite
        s.tracing = d.current
        switch d.mode {
        case .move: commit(s, "Move Tracing")
        case .scale: commit(s, "Scale Tracing")
        }
        refreshCanvas()
    }
}
