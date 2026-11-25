import ImmijCore
import SwiftUI

/// The tileset, laid out and used like the palette.
struct TilesPanel: View {
    @Bindable var editor: Editor
    @State private var isImporting = false
    private let columns = [GridItem(.adaptive(minimum: 30, maximum: 40), spacing: 4)]

    var body: some View {
        let set = editor.sprite.tileset
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tiles").font(.headline)
                if let set { Text(verbatim: "\(set.tileSize.width) × \(set.tileSize.height)").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Add Tile", systemImage: "plus") { editor.addTile() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Add a blank tile")
                menu
            }
            HStack(spacing: 6) {
                Text(editor.tileIndex == 0 ? "Empty" : "Tile \(editor.tileIndex)").font(.callout)
                Spacer()
                Toggle("Flip Horizontally", systemImage: "arrow.left.and.right", isOn: $editor.stampFlipX).help("Mirror the tile you place (H)")
                Toggle("Flip Vertically", systemImage: "arrow.up.and.down", isOn: $editor.stampFlipY).help("Flip the tile you place (J)")
            }
            .labelStyle(.iconOnly)
            .toggleStyle(.button)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(0..<(set?.count ?? 0), id: \.self) { TileSwatch(editor: editor, index: $0) }
                }
                .padding(2)
            }
            .frame(minHeight: 60, maxHeight: 190)
        }
        .padding(12)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.immijSprite]) { result in
            switch result {
            case .success(let url): editor.importTiles(from: url)
            case .failure(let error): editor.say(error.localizedDescription)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button("Duplicate Tile") { editor.duplicateTile() }.disabled(editor.tileIndex == 0)
            Button("Remove Tile", role: .destructive) { editor.removeTile(editor.tileIndex) }.disabled(editor.tileIndex == 0)
            Divider()
            Button("Make Selected Cells Unique") { editor.makeUnique() }.disabled(!editor.canMakeUnique)
            Divider()
            Button("Add Tiles From Document…") { isImporting = true }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Tile actions")
    }
}

struct TileSwatch: View {
    let editor: Editor
    let index: Int

    var body: some View {
        let isSelected = editor.tileIndex == index
        Thumbnail(image: index == 0 ? nil : editor.tileThumbnail(index))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if index == 0 { Image(systemName: "circle.slash").foregroundStyle(.red) }
            }
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 3) }
            }
            .contentShape(.rect)
            .onTapGesture { editor.tileIndex = index }
            .draggable("tile:\(index)")
            .dropDestination(for: String.self) { items, _ in
                guard let item = items.first, item.hasPrefix("tile:"), let from = Int(item.dropFirst(5)) else { return false }
                editor.moveTile(from: from, to: index)
                return true
            }
            .contextMenu {
                if index > 0 {
                    Button("Duplicate Tile") { editor.tileIndex = index; editor.duplicateTile() }
                    Button("Remove Tile", role: .destructive) { editor.removeTile(index) }
                }
            }
            .help(index == 0 ? "Empty: places nothing" : "Tile \(index), used \(editor.tileUse(index)) times")
            .accessibilityLabel(index == 0 ? "Empty tile" : "Tile \(index)")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Where tiles are drawn, beside the stage where they're placed.
struct TilePane: View {
    @Bindable var editor: Editor
    let bottomInset: Double

    var body: some View {
        SpriteCanvas(editor: editor, pane: .tile, insets: NSEdgeInsets(top: 0, left: 62, bottom: bottomInset, right: 0))
            .ignoresSafeArea(edges: .vertical)
            .overlay(alignment: .top) {
                // The Tiles panel names the tile too, so a narrow pane can leave it out.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(editor.tileIndex == 0 ? "No tile selected" : "Tile \(editor.tileIndex)").font(.callout).fixedSize()
                        surroundings
                    }
                    surroundings
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .glassEffect()
                .padding(10)
            }
    }

    private var surroundings: some View {
        Picker("Surroundings", selection: $editor.tileContext) {
            Text("Repeating").tag(Editor.TileContext.repeating)
            Text("On Stage").tag(Editor.TileContext.stage)
            Text("None").tag(Editor.TileContext.none)
        }
        .labelsHidden().fixedSize()
        .help("What to show around the tile. On Stage uses the last cell you placed or picked.")
    }
}

struct TileSizeSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var width = 8
    @State private var height = 8

    private var size: PixelSize { PixelSize(width, height) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker("Tile size", selection: Binding { width == height && [8, 16].contains(width) ? width : 0 } set: { if $0 > 0 { width = $0; height = $0 } }) {
                    Text("8 × 8").tag(8)
                    Text("16 × 16").tag(16)
                    Text("Custom").tag(0)
                }
                .pickerStyle(.segmented)
                TextField("Width", value: $width, format: .number.grouping(.never))
                TextField("Height", value: $height, format: .number.grouping(.never))
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Tile Layer") {
                    editor.addTileLayer(tileSize: size)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!Tileset.isValid(size))
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 400)
    }

    private var note: String {
        guard Tileset.isValid(size) else { return "Tiles can be \(Tileset.sideRange.lowerBound) to \(Tileset.sideRange.upperBound) pixels on a side." }
        let c = editor.sprite.size
        if c.width % width != 0 || c.height % height != 0 {
            return "The \(c.width) × \(c.height) canvas isn't a whole number of tiles, so tiles at the right or bottom edge will be cut off."
        }
        return "The stage will be \(c.width / width) × \(c.height / height) tiles. The tile size is fixed for this document."
    }
}

/// Shows what converting would produce before doing it.
struct ConvertToTilesSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var width = 8
    @State private var height = 8
    @State private var matchesFlips = true
    @State private var result: Result<TileConversion, any Error>?

    /// Everything the preview depends on.
    private struct Request: Equatable {
        let sprite: Sprite, layer: UUID, size: PixelSize, flips: Bool
    }
    private var size: PixelSize { editor.sprite.tileset?.tileSize ?? PixelSize(width, height) }
    private var request: Request { Request(sprite: editor.sprite, layer: editor.layerID, size: size, flips: matchesFlips) }
    private var conversion: TileConversion? { try? result?.get() }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                LabeledContent("Layer", value: editor.layer.name)
                if editor.sprite.tileset != nil {
                    LabeledContent("Tile size", value: "\(size.width) × \(size.height)")
                } else {
                    Picker("Tile size", selection: Binding { width == height && [8, 16].contains(width) ? width : 0 } set: { if $0 > 0 { width = $0; height = $0 } }) {
                        Text("8 × 8").tag(8)
                        Text("16 × 16").tag(16)
                        Text("Custom").tag(0)
                    }
                    .pickerStyle(.segmented)
                    TextField("Width", value: $width, format: .number.grouping(.never))
                    TextField("Height", value: $height, format: .number.grouping(.never))
                }
                Toggle("Match mirrored tiles", isOn: $matchesFlips)
                    .help("Use one tile for mirror images. Turn off if your game can't flip tiles.")
                LabeledContent("Result") {
                    switch result {
                    case nil: ProgressView().controlSize(.small)
                    case .success(let c): Text(summary(c)).multilineTextAlignment(.trailing)
                    case .failure(let e): Text(e.localizedDescription).foregroundStyle(.red).multilineTextAlignment(.trailing)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Convert") {
                    if let conversion { editor.convertToTiles(conversion) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(conversion == nil)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
        .task(id: request) {
            result = nil
            let r = request
            guard Tileset.isValid(r.size) else {
                result = .failure(TileSizeError())
                return
            }
            // Big layers take a moment; a newer request cancels this one.
            let done = await Task.detached {
                Result { try r.sprite.tileConversion(of: r.layer, tileSize: r.size, matchingFlips: r.flips) }
            }.value
            if !Task.isCancelled { result = done }
        }
    }

    private struct TileSizeError: LocalizedError {
        var errorDescription: String? { "Tiles can be \(Tileset.sideRange.lowerBound) to \(Tileset.sideRange.upperBound) pixels on a side." }
    }

    private func summary(_ c: TileConversion) -> String {
        if c.cells == 0 { return "This layer is empty" }
        var s = "\(c.cells) cells → \(c.newTiles) new tile\(c.newTiles == 1 ? "" : "s")"
        if c.mirrored > 0 { s += ", \(c.mirrored) cells mirrored" }
        return s
    }
}
