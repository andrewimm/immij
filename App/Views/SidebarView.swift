import ImmijCore
import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    @Bindable var editor: Editor

    var body: some View {
        VStack(spacing: 0) {
            PreviewPanel(editor: editor)
            Divider()
            if editor.isTileLayer {
                TilesPanel(editor: editor)
                Divider()
            }
            PalettePanel(editor: editor)
        }
    }
}

struct PreviewPanel: View {
    let editor: Editor
    @AppStorage("previewScale") private var scale = PreviewScale.one

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Preview").font(.headline)
                Spacer()
                Picker("Preview scale", selection: $scale) {
                    ForEach(PreviewScale.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .buttonStyle(.borderless)
                .fixedSize()
            }
            PreviewCanvas(editor: editor, scale: scale)
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 8))
        }
        .padding(12)
    }
}

struct PalettePanel: View {
    @Bindable var editor: Editor
    @State private var replacement: Palette?
    @State private var isImporting = false
    @State private var exporting: PaletteExport?
    @State private var savingName: String?
    @State private var error: String?

    private var library: PaletteLibrary { .shared }
    private let columns = [GridItem(.adaptive(minimum: 24, maximum: 30), spacing: 3)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(editor.sprite.palette.name).font(.headline).lineLimit(1)
                Spacer()
                Button("Add Color", systemImage: "plus") { editor.addColor() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Add a color, starting from the selected one")
                menu
            }
            CurrentColors(editor: editor)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(editor.sprite.palette.colors.indices, id: \.self) { i in
                        Swatch(editor: editor, index: i)
                    }
                }
                .padding(2)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .confirmationDialog("Replace the palette with “\(replacement?.name ?? "")”?",
                            isPresented: Binding { replacement != nil } set: { if !$0 { replacement = nil } },
                            presenting: replacement) { p in
            Button("Keep Index Numbers") { editor.edit("Replace Palette") { $0.replacePalette(with: p, mode: .keepIndices) } }
            Button("Match Closest Colors") { editor.edit("Replace Palette") { $0.replacePalette(with: p, mode: .matchColors) } }
            Button("Cancel", role: .cancel) {}
        } message: { p in
            Text(p.count < editor.sprite.palette.count
                 ? "It has \(p.count) colors instead of \(editor.sprite.palette.count), so some artwork colors will merge."
                 : "Keep index numbers for a palette swap, or match colors to preserve how the art looks.")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PaletteExport.importTypes) { result in
            do { replacement = try PaletteLibrary.load(from: result.get()) } catch { self.error = error.localizedDescription }
        }
        .fileExporter(isPresented: Binding { exporting != nil } set: { if !$0 { exporting = nil } },
                      document: exporting, contentType: exporting?.type ?? .plainText,
                      defaultFilename: exporting?.filename) { result in
            if case .failure(let e) = result { error = e.localizedDescription }
        }
        .alert("Save Palette to Library", isPresented: Binding { savingName != nil } set: { if !$0 { savingName = nil } }) {
            TextField("Name", text: Binding { savingName ?? "" } set: { savingName = $0 })
            Button("Save") { saveToLibrary() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved palettes are offered when you create a new sprite. Saving with an existing name replaces it.")
        }
        .alert("Palette Error", isPresented: Binding { error != nil } set: { if !$0 { error = nil } }) {} message: { Text(error ?? "") }
    }

    private func saveToLibrary() {
        let name = (savingName ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        do {
            var p = editor.sprite.palette
            p.name = name
            try library.save(p)
            editor.edit("Rename Palette") { $0.palette.name = name }
            editor.say("Saved “\(name)” to the library")
        } catch { self.error = error.localizedDescription }
    }

    private var menu: some View {
        Menu {
            Menu("Replace With") {
                ForEach(library.all, id: \.self) { p in Button(p.name) { replacement = p } }
            }
            Button("Load From File…") { isImporting = true }
            Divider()
            Button("Save to Library…") { savingName = editor.sprite.palette.name }
            if !library.saved.isEmpty {
                Menu("Remove From Library") {
                    ForEach(library.saved, id: \.self) { p in
                        Button(p.name) {
                            do { try library.remove(p) } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            Divider()
            Button("Export as GPL…") { exporting = .gpl(editor.sprite.palette) }
            Button("Export as Hex…") { exporting = .hex(editor.sprite.palette) }
            Divider()
            Toggle("Index 0 Is Transparent", isOn: Binding { editor.sprite.isIndexZeroTransparent } set: { on in
                editor.edit("Index 0 Transparency") { $0.isIndexZeroTransparent = on }
            })
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Palette actions")
    }
}

struct CurrentColors: View {
    @Bindable var editor: Editor

    private var foreground: Binding<Color> {
        Binding { editor.sprite.palette.color(at: editor.foreground)?.color ?? .clear } set: { editor.setColor(RGB($0), at: editor.foreground) }
    }

    var body: some View {
        HStack(spacing: 8) {
            ColorPicker("Edit selected color", selection: foreground, supportsOpacity: false)
                .labelsHidden()
                .help("Edit color \(editor.foreground) everywhere it's used")
            VStack(alignment: .leading, spacing: 0) {
                Text("Color \(editor.foreground)").font(.callout)
                Text(editor.sprite.palette.color(at: editor.foreground)?.hex ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            Button { editor.swapColors() } label: {
                SwatchFill(editor: editor, index: editor.background)
                    .frame(width: 22, height: 22)
                    .clipShape(.rect(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.separator) }
            }
            .buttonStyle(.plain)
            .help("Right-click color (\(editor.background == 0 ? "erase" : "\(editor.background)")). Click or press X to swap.")
            .accessibilityLabel("Swap with secondary color")
        }
    }
}

struct SwatchFill: View {
    let editor: Editor
    let index: Int

    var body: some View {
        if index == 0 && editor.sprite.isIndexZeroTransparent {
            // The conventional "no colour" slash.
            GeometryReader { g in
                Color.white
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height))
                    p.addLine(to: CGPoint(x: g.size.width, y: 0))
                }
                .stroke(.red, lineWidth: 2)
            }
        } else {
            editor.sprite.palette.color(at: index)?.color ?? .clear
        }
    }
}

struct Swatch: View {
    let editor: Editor
    let index: Int

    private var hex: String { editor.sprite.palette.color(at: index)?.hex ?? "" }

    var body: some View {
        let isForeground = editor.foreground == index
        SwatchFill(editor: editor, index: index)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isForeground ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isForeground ? 3 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if editor.background == index && index != 0 {
                    Circle().fill(.white).stroke(.black, lineWidth: 1).frame(width: 7, height: 7).padding(2)
                }
            }
            .contentShape(.rect)
            .onTapGesture {
                if NSEvent.modifierFlags.contains(.option) { editor.background = index } else { editor.foreground = index }
            }
            .draggable("\(index)")
            .dropDestination(for: String.self) { items, _ in
                guard let from = items.first.flatMap({ Int($0) }), from > 0, from < editor.sprite.palette.count, index > 0 else { return false }
                editor.moveColor(from: from, to: index)
                return true
            }
            .contextMenu {
                Button("Use as Right-Click Color") { editor.background = index }
                if index > 0 {
                    Divider()
                    Button("Remove Color", role: .destructive) { editor.removeColor(at: index) }
                        .disabled(editor.sprite.palette.count <= 2)
                }
            }
            .help("\(index): \(hex)")
            .accessibilityLabel(index == 0 ? "Color 0, transparent" : "Color \(index), \(hex)")
            .accessibilityAddTraits(isForeground ? [.isButton, .isSelected] : .isButton)
    }
}

/// A palette as a text file, for `fileExporter`.
struct PaletteExport: FileDocument {
    static let importTypes: [UTType] = [.immijSprite, .immijClassic, .json, .plainText, .png, .gif]
        + ["gpl", "pal", "hex"].compactMap { UTType(filenameExtension: $0) }
    static let readableContentTypes: [UTType] = [.plainText]
    static var writableContentTypes: [UTType] { ["gpl", "hex"].compactMap { UTType(filenameExtension: $0) } }

    let text: String
    let type: UTType
    let filename: String

    static func gpl(_ p: Palette) -> Self { .init(text: PaletteText.gpl(p), type: UTType(filenameExtension: "gpl") ?? .plainText, filename: p.name + ".gpl") }
    static func hex(_ p: Palette) -> Self { .init(text: PaletteText.hexList(p), type: UTType(filenameExtension: "hex") ?? .plainText, filename: p.name + ".hex") }

    init(text: String, type: UTType, filename: String) { self.text = text; self.type = type; self.filename = filename }
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
