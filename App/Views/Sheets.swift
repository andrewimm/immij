import ImmijCore
import SwiftUI

struct PaletteStrip: View {
    let palette: Palette

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: min(max(palette.count - 1, 1), 24)), spacing: 0) {
            ForEach(1..<max(palette.count, 2), id: \.self) { i in
                (i < palette.count ? palette[i].color : .clear).frame(height: 14)
            }
        }
        .clipShape(.rect(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.separator) }
        .accessibilityHidden(true)
    }
}

struct NewSpriteSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var width = 32
    @State private var height = 32
    @State private var palette = Palette.standard
    @State private var loaded: [Palette] = []
    @State private var isImporting = false
    @State private var error: String?

    private let presets: [(String, Int, Int)] = [
        ("8", 8, 8), ("16", 16, 16), ("32", 32, 32), ("64", 64, 64), ("128", 128, 128), ("160 × 144", 160, 144),
    ]
    private var size: PixelSize { PixelSize(width, height) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("Canvas") {
                    LabeledContent("Presets") {
                        HStack(spacing: 4) {
                            ForEach(presets, id: \.0) { p in
                                Button(p.0) { width = p.1; height = p.2 }
                                    .buttonStyle(.bordered)
                                    .tint(width == p.1 && height == p.2 ? .accentColor : nil)
                            }
                        }
                    }
                    TextField("Width", value: $width, format: .number.grouping(.never))
                    TextField("Height", value: $height, format: .number.grouping(.never))
                }
                Section("Palette") {
                    Picker("Palette", selection: $palette) {
                        ForEach(PaletteLibrary.shared.all + loaded, id: \.self) { Text($0.name).tag($0) }
                    }
                    PaletteStrip(palette: palette)
                    Button("Load From File…") { isImporting = true }
                        .help("Reuse the palette from another sprite, an image, or a palette file")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                if !size.isValid { Text("Sizes run from 1 to \(PixelSize.maxDimension).").foregroundStyle(.secondary).font(.callout) }
                Spacer()
                Button("Use Defaults", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create") {
                    editor.configure(Sprite(size: size, palette: palette))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!size.isValid)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PaletteExport.importTypes) { result in
            do {
                let p = try PaletteLibrary.load(from: result.get())
                if !(PaletteLibrary.shared.all + loaded).contains(p) { loaded.append(p) }
                palette = p
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct CanvasSizeSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var width: Int
    @State private var height: Int
    @State private var anchorX = 0.0
    @State private var anchorY = 0.0

    init(editor: Editor) {
        self.editor = editor
        _width = State(initialValue: editor.sprite.size.width)
        _height = State(initialValue: editor.sprite.size.height)
    }

    private var size: PixelSize { PixelSize(width, height) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Width", value: $width, format: .number.grouping(.never))
                TextField("Height", value: $height, format: .number.grouping(.never))
                Picker("Horizontal anchor", selection: $anchorX) {
                    Text("Left").tag(0.0); Text("Center").tag(0.5); Text("Right").tag(1.0)
                }
                .pickerStyle(.segmented)
                Picker("Vertical anchor", selection: $anchorY) {
                    Text("Top").tag(0.0); Text("Center").tag(0.5); Text("Bottom").tag(1.0)
                }
                .pickerStyle(.segmented)
                if size.isValid, width < editor.sprite.size.width || height < editor.sprite.size.height {
                    Text("Artwork outside the new size will be cropped on every layer and frame.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Resize") {
                    editor.edit("Canvas Size") { $0.resizeCanvas(to: size, anchorX: anchorX, anchorY: anchorY) }
                    editor.canvas?.zoomToFit()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!size.isValid)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 400)
    }
}
