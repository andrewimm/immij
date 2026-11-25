import ImmijCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct ImmijApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: { SpriteDocument() }) { file in
            // Reverting swaps the document object, so tie the editor's identity to it.
            ContentView(document: file.document, name: file.fileURL?.deletingPathExtension().lastPathComponent)
                .id(ObjectIdentifier(file.document))
        }
        .defaultSize(width: 1200, height: 800)
        .windowToolbarStyle(.unified)
        .commands { EditorCommands() }
    }
}

extension FocusedValues {
    @Entry var editor: Editor?
    @Entry var showExport: Binding<Bool>?
    @Entry var showCanvasSize: Binding<Bool>?
    @Entry var importTracing: Binding<Bool>?
    @Entry var askTileSize: Binding<Bool>?
    @Entry var convertToTiles: Binding<Bool>?
}

struct EditorCommands: Commands {
    @FocusedValue(\.editor) private var editor
    @FocusedValue(\.showExport) private var showExport
    @FocusedValue(\.showCanvasSize) private var showCanvasSize
    @FocusedValue(\.importTracing) private var importTracing
    @FocusedValue(\.askTileSize) private var askTileSize
    @FocusedValue(\.convertToTiles) private var convertToTiles
    @Environment(\.newDocument) private var newDocument

    var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .importExport) {
            Button("New From Image…", action: importImage)
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Export…") { showExport?.wrappedValue = true }
                .keyboardShortcut("e")
                .disabled(showExport == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button("Paste as Tracing") { editor?.pasteTracing() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(editor == nil)
            Button("Deselect") { editor?.deselect() }
                .keyboardShortcut("d")
                .disabled(editor?.selection == nil)
        }
        CommandGroup(before: .toolbar) {
            Button("Zoom In") { editor?.activeCanvas?.zoomIn() }.keyboardShortcut("+")
            Button("Zoom Out") { editor?.activeCanvas?.zoomOut() }.keyboardShortcut("-")
            Button("Actual Size") { editor?.activeCanvas?.zoomActual() }.keyboardShortcut("1")
            Button("Zoom to Fit") { editor?.activeCanvas?.zoomToFit() }.keyboardShortcut("0")
            Divider()
            toggle("Show Grids", \.showsGrids).keyboardShortcut("'")
            Menu("Stage") {
                toggle(editor?.isTileLayer == true ? "Tile Grid" : "Guide Grid", \.showsStageGrid)
                    .keyboardShortcut("'", modifiers: [.command, .shift])
                toggle("Pixel Grid", \.showsStagePixels)
            }
            Menu("Tile Pane") {
                toggle("Tile Grid", \.showsPaneGrid).keyboardShortcut("'", modifiers: [.command, .option])
                toggle("Pixel Grid", \.showsPanePixels)
            }
            .disabled(editor?.isTileLayer != true)
            Divider()
            toggle("Onion Skin", \.showsOnionSkin).keyboardShortcut("o", modifiers: [.command, .option])
            toggle("Timeline", \.showsTimeline).keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
        }
        CommandMenu("Sprite") {
            Group {
                Button("Canvas Size…") { showCanvasSize?.wrappedValue = true }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Divider()
                Button("Flip Horizontal") { editor?.flip(horizontally: true) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Flip Vertical") { editor?.flip(horizontally: false) }
                    .keyboardShortcut("j", modifiers: [.command, .shift])
            }
            .disabled(editor == nil)
        }
        CommandMenu("Tracing") {
            Button("Import Image…") { importTracing?.wrappedValue = true }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(importTracing == nil)
            Divider()
            Group {
                Button(editor?.sprite.tracing?.isVisible == false ? "Show" : "Hide") { editor?.toggleTracing() }
                Button(editor?.sprite.tracing?.isAbove == true ? "Move Behind Art" : "Move in Front of Art") {
                    editor?.editTracing("Tracing Order") { $0.isAbove.toggle() }
                }
                Button("Fit to Canvas") { if let e = editor { e.editTracing("Fit Tracing") { $0.fit(e.sprite.size) } } }
                Button("Fill Canvas") { if let e = editor { e.editTracing("Fill Tracing") { $0.fill(e.sprite.size) } } }
                Divider()
                Button("Remove") { editor?.removeTracing() }
            }
            .disabled(editor?.sprite.tracing == nil)
        }
        CommandMenu("Layer") {
            Group {
                Button("Add Layer") { editor?.addLayer() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Add Tile Layer…") {
                    if let e = editor, let set = e.sprite.tileset { e.addTileLayer(tileSize: set.tileSize) } else { askTileSize?.wrappedValue = true }
                }
                Button("Convert to Tiles…") { convertToTiles?.wrappedValue = true }.disabled(editor?.isTileLayer != false)
                Button("Convert to Pixels") { editor?.rasterizeLayer() }.disabled(editor?.isTileLayer != true)
                Button("Duplicate Layer") { editor?.duplicateLayer() }.keyboardShortcut("j")
                Button("Merge Down") { editor?.mergeDown() }.disabled(editor?.canMergeDown != true)
                Divider()
                Button("Delete Layer") { editor?.deleteLayer() }.disabled((editor?.sprite.layers.count ?? 0) < 2)
            }
            .disabled(editor == nil)
        }
        CommandMenu("Tile") {
            Group {
                Button("Add Tile") { editor?.addTile() }
                Button("Duplicate Tile") { editor?.duplicateTile() }
                Button("Remove Tile") { if let e = editor { e.removeTile(e.tileIndex) } }
                Divider()
                Button("Make Selected Cells Unique") { editor?.makeUnique() }.disabled(editor?.canMakeUnique != true)
                toggle("Draw on Stage", \.drawsOnStage)
            }
            .disabled(editor?.isTileLayer != true)
        }
        CommandMenu("Frame") {
            Group {
                Button("Add Frame") { editor?.addFrame(duplicating: false) }.keyboardShortcut("f", modifiers: [.command, .option])
                Button("Duplicate Frame") { editor?.addFrame(duplicating: true) }.keyboardShortcut("d", modifiers: [.command, .option])
                Button("Delete Frame") { editor?.deleteFrame() }.disabled((editor?.sprite.frames.count ?? 0) < 2)
                Divider()
                Button(editor?.isPlaying == true ? "Stop" : "Play") { editor?.togglePlayback() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
            }
            .disabled(editor == nil)
        }
    }

    private func toggle(_ title: String, _ path: ReferenceWritableKeyPath<Editor, Bool>) -> some View {
        Toggle(title, isOn: Binding { editor?[keyPath: path] ?? false } set: { editor?[keyPath: path] = $0 })
            .disabled(editor == nil)
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .gif, .tiff, .bmp]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let sprite = try ImageImport.sprite(from: Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
            newDocument { SpriteDocument(sprite: sprite) }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
