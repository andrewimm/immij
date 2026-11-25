import AppKit
import ImmijCore
import SwiftUI
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case png = "PNG (indexed)"
    case rgbaPNG = "PNG (RGBA)"
    case tiff = "TIFF"
    case gif = "Animated GIF"
    case apng = "Animated PNG"
    case sequence = "PNG Sequence"
    case sheet = "Spritesheet + JSON"

    var id: Self { self }

    /// Formats that write several files ask for a folder, which is also what the sandbox requires.
    var isFolder: Bool { self == .sequence || self == .sheet }

    var type: UTType {
        switch self {
        case .tiff: .tiff
        case .gif: .gif
        default: .png
        }
    }

    var summary: String {
        switch self {
        case .png: "Current frame. Keeps the palette and index numbers."
        case .rgbaPNG: "Current frame in full color, for tools that don't read indexed PNGs."
        case .tiff: "Current frame in full color, LZW compressed."
        case .gif: "All frames, looping. Frame times round to 10 ms."
        case .apng: "All frames, looping, with exact frame times."
        case .sequence: "One indexed PNG per frame."
        case .sheet: "All frames in one indexed PNG, plus Aseprite-style JSON with positions and durations."
        }
    }
}

/// Produces export files as data. Pure, so it can be tested without panels.
struct ExportJob {
    var sprite: Sprite
    var format: ExportFormat
    var frame: Int
    var scale: Int
    var sheet: SpriteSheet.Options

    var outputSize: PixelSize {
        let base = format == .sheet
            ? SpriteSheet.sheetSize(frame: sprite.size, count: sprite.frames.count, options: sheet)
            : sprite.size
        return PixelSize(base.width * scale, base.height * scale)
    }

    func files(name: String) throws -> [(name: String, data: Data)] {
        guard outputSize.isValid else { throw CocoaError(.featureUnsupported) }
        let palette = sprite.palette, transparent = sprite.isIndexZeroTransparent
        func bitmap(_ i: Int) -> IndexedBitmap { sprite.flattened(frame: i).scaled(by: scale) }
        func trueColor(_ f: TrueColorFormat) throws -> Data {
            guard let d = f.encode(bitmap(frame).cgImage(palette: palette, transparent: transparent)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return d
        }
        func frames() -> [(bitmap: IndexedBitmap, durationMS: Int)] {
            sprite.frames.enumerated().map { (bitmap($0), $1.durationMS) }
        }
        switch format {
        case .png: return [(name + ".png", PNG.encode(bitmap(frame), palette: palette, transparent: transparent))]
        case .rgbaPNG: return [(name + ".png", try trueColor(.png))]
        case .tiff: return [(name + ".tiff", try trueColor(.tiff))]
        case .gif: return [(name + ".gif", GIF.encode(frames(), palette: palette, transparent: transparent))]
        case .apng: return [(name + ".png", PNG.encodeAnimated(frames(), palette: palette, transparent: transparent))]
        case .sequence:
            let digits = max(2, String(sprite.frames.count).count)
            return sprite.frames.indices.map { i in
                let n = String(i + 1)
                let padded = String(repeating: "0", count: digits - n.count) + n
                return ("\(name)_\(padded).png", PNG.encode(bitmap(i), palette: palette, transparent: transparent))
            }
        case .sheet:
            guard let s = SpriteSheet(sprite, options: sheet) else { throw CocoaError(.featureUnsupported) }
            return [
                (name + ".png", PNG.encode(s.image.scaled(by: scale), palette: palette, transparent: transparent)),
                (name + ".json", try s.json(sprite: sprite, name: name, imageName: name + ".png", scale: scale)),
            ]
        }
    }
}

struct ExportSheet: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format = ExportFormat.png
    @AppStorage("exportScale") private var scale = 1
    @AppStorage("sheetLayout") private var layout = SpriteSheet.Layout.horizontal
    @AppStorage("sheetColumns") private var columns = 4
    @AppStorage("sheetSpacing") private var spacing = 0
    @AppStorage("sheetMargin") private var margin = 0
    @State private var name: String
    @State private var error: String?

    init(editor: Editor, name: String) {
        self.editor = editor
        _name = State(initialValue: name)
    }

    private var job: ExportJob {
        ExportJob(sprite: editor.sprite, format: format, frame: editor.frameIndex, scale: scale,
                  sheet: .init(layout: layout, columns: columns, spacing: spacing, margin: margin))
    }

    private var cleanName: String {
        let n = name.trimmingCharacters(in: .whitespaces).replacing("/", with: "-").replacing(":", with: "-")
        return n.isEmpty || n.hasPrefix(".") ? "sprite" : n
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Format", selection: $format) {
                        ForEach(ExportFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Text(format.summary).font(.callout).foregroundStyle(.secondary)
                    TextField("Name", text: $name)
                    Picker("Scale", selection: $scale) {
                        ForEach([1, 2, 3, 4, 5, 6, 8, 10, 16], id: \.self) { Text("\($0)×").tag($0) }
                    }
                }
                if format == .sheet {
                    Section("Spritesheet") {
                        Picker("Layout", selection: $layout) {
                            ForEach(SpriteSheet.Layout.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if layout == .grid { Stepper("Columns: \(columns)", value: $columns, in: 1...64) }
                        Stepper("Spacing: \(spacing) px", value: $spacing, in: 0...32)
                        Stepper("Margin: \(margin) px", value: $margin, in: 0...32)
                    }
                }
                LabeledContent("Output") {
                    let s = job.outputSize
                    Text(verbatim: s.isValid ? "\(s.width) × \(s.height) px" : "\(s.width) × \(s.height) px is too large")
                        .foregroundStyle(s.isValid ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(format.isFolder ? "Choose Folder…" : "Export…", action: export)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!job.outputSize.isValid)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
    }

    private func export() {
        do {
            let files = try job.files(name: cleanName)
            if format.isFolder {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.prompt = "Export"
                panel.message = files.count == 1 ? "Exports \(files[0].name)" : "Exports \(files.count) files, starting with \(files[0].name)"
                guard panel.runModal() == .OK, let folder = panel.url else { return }
                let existing = files.filter { FileManager.default.fileExists(atPath: folder.appending(path: $0.name).path) }
                if !existing.isEmpty, !confirmReplace(existing.map(\.name)) { return }
                for f in files { try f.data.write(to: folder.appending(path: f.name), options: .atomic) }
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [format.type]
                panel.nameFieldStringValue = files[0].name
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try files[0].data.write(to: url, options: .atomic)
            }
            editor.say("Exported \(files.count == 1 ? files[0].name : "\(files.count) files")")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func confirmReplace(_ names: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = names.count == 1 ? "“\(names[0])” already exists. Replace it?" : "\(names.count) files already exist. Replace them?"
        alert.informativeText = names.prefix(5).joined(separator: "\n")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}
