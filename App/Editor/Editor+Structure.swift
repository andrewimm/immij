import ImmijCore
import SwiftUI

/// Layer, frame and palette commands.
extension Editor {
    // MARK: Layers

    func addLayer() {
        var id: UUID?
        edit("Add Layer") { id = $0.addLayer(above: self.layerID) }
        if let id { selectLayer(id) }
    }

    func duplicateLayer() {
        var id: UUID?
        edit("Duplicate Layer") { id = $0.duplicateLayer(self.layerID) }
        if let id { selectLayer(id) }
    }

    func deleteLayer() {
        guard sprite.layers.count > 1, let i = sprite.layerIndex(layerID) else { return }
        let next = sprite.layers[i > 0 ? i - 1 : 1].id
        let doomed = layerID
        selectLayer(next)
        edit("Delete Layer") { $0.removeLayer(doomed) }
    }

    var canMergeDown: Bool {
        guard let i = sprite.layerIndex(layerID), i > 0 else { return false }
        let pair = sprite.layers[(i - 1)...i]
        return !sprite.layers[i - 1].isTiles && pair.allSatisfy { $0.isVisible && !$0.isLocked }
    }

    func mergeDown() {
        guard canMergeDown, let i = sprite.layerIndex(layerID) else { return }
        let below = sprite.layers[i - 1].id, top = layerID
        selectLayer(below)
        edit("Merge Down") { $0.mergeDown(top) }
    }

    // MARK: Frames

    func addFrame(duplicating: Bool) {
        var i: Int?
        edit(duplicating ? "Duplicate Frame" : "Add Frame") { i = $0.addFrame(after: self.frameIndex, duplicating: duplicating) }
        if let i { selectFrame(i) }
    }

    func deleteFrame() {
        let i = frameIndex
        guard sprite.frames.count > 1 else { return }
        edit("Delete Frame") { $0.removeFrame(at: i) }
        if sprite.frames.count == 1 { stopPlayback() }
    }

    func moveFrame(from: Int, to: Int) {
        guard from != to, sprite.frames.indices.contains(to) else { return }
        edit("Move Frame") { $0.moveFrame(from: from, to: to) }
        selectFrame(to)
    }

    func setDuration(_ ms: Int) {
        let i = frameIndex
        edit("Frame Duration", coalesce: "duration\(i)") { $0.setDuration(ms, frame: i) }
    }

    func setDurationForAll(_ ms: Int) {
        edit("Frame Durations") { s in
            for i in s.frames.indices { s.setDuration(ms, frame: i) }
        }
    }

    // MARK: Palette

    func swapColors() {
        guard background != 0 else { return }
        (foreground, background) = (background, foreground)
    }

    func setColor(_ color: RGB, at i: Int) {
        guard sprite.palette.colors.indices.contains(i) else { return }
        edit("Change Color", coalesce: "color\(i)") { $0.palette[i] = color }
    }

    func addColor() {
        guard sprite.palette.count < Palette.maxCount else { say("Palettes hold at most 256 colors"); return }
        let color = sprite.palette[foreground]
        edit("Add Color") { $0.palette.append(color) }
        foreground = sprite.palette.count - 1
    }

    func removeColor(at i: Int) {
        edit("Remove Color") { $0.removeColor(at: i) }
    }

    func moveColor(from: Int, to: Int) {
        let movable = 1..<max(1, sprite.palette.count)
        guard from != to, movable.contains(from), movable.contains(to) else { return }
        let tracked = foreground == from
        edit("Reorder Palette") { $0.moveColor(from: from, to: to) }
        if tracked { foreground = to }
    }
}

extension RGB {
    var color: Color { Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }

    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        self.init(byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}
