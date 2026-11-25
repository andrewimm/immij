import ImmijCore
import SwiftUI

struct InspectorView: View {
    @Bindable var editor: Editor
    @Binding var isImportingTracing: Bool
    @Binding var asksTileSize: Bool
    @Binding var convertsToTiles: Bool

    var body: some View {
        VStack(spacing: 0) {
            ToolOptions(editor: editor)
            Divider()
            TracingPanel(editor: editor, isImporting: $isImportingTracing)
            Divider()
            LayersPanel(editor: editor, asksTileSize: $asksTileSize, convertsToTiles: $convertsToTiles)
        }
    }
}

struct ToolOptions: View {
    @Bindable var editor: Editor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editor.tool.name).font(.headline)
            if editor.tool.usesBrush {
                StepperRow(title: "Size", unit: " px", value: $editor.brushSize, range: Editor.brushRange)
            }
            if editor.tool == .pencil {
                Toggle("Pixel-perfect lines", isOn: $editor.isPixelPerfect)
                    .help("Removes extra corner pixels from freehand strokes")
                    .disabled(editor.brushSize > 1)
            }
            if editor.tool.hasFilledOption { Toggle("Filled", isOn: $editor.isFilled) }
            if editor.tool == .fill { Toggle("Contiguous", isOn: $editor.isFillContiguous) }
            if editor.isTileLayer {
                Toggle("Draw on stage", isOn: $editor.drawsOnStage)
                    .help("Draw pixels on the stage. Every copy of a tile you touch changes, outlined in orange.")
            }
            if let hint {
                // Not fixedSize: at the minimum-width probe that wraps per character and inflates the window.
                Text(hint).font(.caption).foregroundStyle(.secondary).lineLimit(3).layoutPriority(1)
            }
            if !editor.isTileLayer {
                Divider()
                HStack {
                    Toggle("Tile grid", isOn: $editor.showsTileGrid)
                    Spacer()
                    Picker("Tile size", selection: $editor.tileSize) {
                        ForEach([8, 16, 24, 32, 48, 64], id: \.self) { Text("\($0)").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!editor.showsTileGrid)
                }
            }
            if editor.showsOnionSkin {
                StepperRow(title: "Onion before", value: $editor.onionBefore, range: 0...4)
                StepperRow(title: "Onion after", value: $editor.onionAfter, range: 0...4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hint: String? {
        switch editor.tool {
        case .pencil, .eraser: "Shift-click draws a line from the last stroke. Option picks a color."
        case .line, .rectangle, .ellipse, .select: "Hold Shift to constrain."
        case .move: "Drag, or use the arrow keys. Moves the selection, or the whole layer if nothing is selected."
        case .tracing: "Drag to move, or a corner to scale. Arrow keys nudge; add Option for a tenth of a pixel."
        case .fill, .eyedropper: nil
        }
    }
}

struct StepperRow: View {
    let title: LocalizedStringKey
    var unit = ""
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Stepper(value: $value, in: range) { Text(verbatim: "\(value)\(unit)").monospacedDigit() }
        }
    }
}

struct LayersPanel: View {
    @Bindable var editor: Editor
    @Binding var asksTileSize: Bool
    @Binding var convertsToTiles: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Layers").font(.headline).padding([.horizontal, .top], 12).padding(.bottom, 4)
            List(selection: Binding { editor.layerID } set: { editor.selectLayer($0) }) {
                // Listed top-first, the way they stack.
                ForEach(editor.sprite.layers.reversed()) { layer in
                    LayerRow(editor: editor, layer: layer).tag(layer.id)
                        .contextMenu {
                            if layer.isTiles {
                                Button("Convert to Pixels") { editor.selectLayer(layer.id); editor.rasterizeLayer() }
                            } else {
                                Button("Convert to Tiles…") { editor.selectLayer(layer.id); convertsToTiles = true }
                            }
                        }
                }
                .onMove(perform: move)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            HStack(spacing: 14) {
                Button("Add Layer", systemImage: "plus") { editor.addLayer() }.help("Add layer")
                Button("Add Tile Layer", systemImage: "squareshape.split.3x3") {
                    if let set = editor.sprite.tileset { editor.addTileLayer(tileSize: set.tileSize) } else { asksTileSize = true }
                }
                .help("Add tile layer")
                Button("Duplicate Layer", systemImage: "plus.square.on.square") { editor.duplicateLayer() }.help("Duplicate layer")
                Button("Merge Down", systemImage: "arrow.down.to.line") { editor.mergeDown() }
                    .help("Merge into the layer below")
                    .disabled(!editor.canMergeDown)
                Spacer()
                Button("Delete Layer", systemImage: "trash") { editor.deleteLayer() }
                    .help("Delete layer")
                    .disabled(editor.sprite.layers.count < 2)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(12)
        }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        guard let from = offsets.first else { return }
        let n = editor.sprite.layers.count
        let id = editor.sprite.layers[n - 1 - from].id
        let shownAt = destination > from ? destination - 1 : destination
        editor.edit("Move Layer") { $0.moveLayer(id, to: n - 1 - shownAt) }
    }
}

struct LayerRow: View {
    let editor: Editor
    let layer: Layer
    @State private var name = ""
    @FocusState private var isNaming: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button {
                editor.edit(layer.isVisible ? "Hide Layer" : "Show Layer") { $0.updateLayer(layer.id) { $0.isVisible.toggle() } }
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(layer.isVisible ? .primary : .tertiary)
                    .frame(width: 20)
            }
            .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")

            Thumbnail(image: editor.layerThumbnail(layer.id)).frame(width: 28, height: 28)
            if layer.isTiles {
                Image(systemName: "squareshape.split.3x3").foregroundStyle(.secondary).accessibilityLabel("Tile layer")
            }

            TextField("Layer name", text: $name)
                .textFieldStyle(.plain)
                .focused($isNaming)
                .onSubmit(commitName)
                .onChange(of: isNaming) { if !isNaming { commitName() } }
                .onChange(of: layer.name, initial: true) { name = layer.name }

            Button {
                editor.edit(layer.isLocked ? "Unlock Layer" : "Lock Layer") { $0.updateLayer(layer.id) { $0.isLocked.toggle() } }
            } label: {
                Image(systemName: layer.isLocked ? "lock.fill" : "lock.open")
                    .foregroundStyle(layer.isLocked ? .primary : .quaternary)
            }
            .accessibilityLabel(layer.isLocked ? "Unlock \(layer.name)" : "Lock \(layer.name)")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func commitName() {
        let new = name.trimmingCharacters(in: .whitespaces)
        if new.isEmpty { name = layer.name; return }
        if new != layer.name { editor.edit("Rename Layer") { $0.updateLayer(layer.id) { $0.name = new } } }
    }
}

struct Thumbnail: View {
    let image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white)
            .clipShape(.rect(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.separator) }
    }
}
