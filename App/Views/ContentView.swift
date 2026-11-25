import ImmijCore
import SwiftUI

struct ContentView: View {
    let name: String?
    @State private var editor: Editor
    @State private var showsInspector = true
    @State private var showsSetup = false
    @State private var showsCanvasSize = false
    @State private var showsExport = false
    @State private var importsTracing = false
    @Environment(\.undoManager) private var undoManager

    init(document: SpriteDocument, name: String?) {
        self.name = name
        _editor = State(initialValue: Editor(document: document))
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(editor: editor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 360)
        } detail: {
            EditorArea(editor: editor)
                .toolbar { toolbar }
                .inspector(isPresented: $showsInspector) {
                    InspectorView(editor: editor, isImportingTracing: $importsTracing)
                        .inspectorColumnWidth(min: 220, ideal: 250, max: 360)
                }
        }
        .frame(minWidth: 860, minHeight: 560)
        .focusedSceneValue(\.editor, editor)
        .focusedSceneValue(\.showExport, $showsExport)
        .focusedSceneValue(\.showCanvasSize, $showsCanvasSize)
        .focusedSceneValue(\.importTracing, $importsTracing)
        .fileImporter(isPresented: $importsTracing, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): editor.importTracing(from: url)
            case .failure(let error): editor.say(error.localizedDescription)
            }
        }
        .onAppear {
            editor.undoManager = undoManager
            if editor.document.takeSetupRequest() { showsSetup = true }
        }
        .onChange(of: undoManager) { editor.undoManager = undoManager }
        .onDisappear { editor.stopPlayback() }
        .sheet(isPresented: $showsSetup) { NewSpriteSheet(editor: editor) }
        .sheet(isPresented: $showsCanvasSize) { CanvasSizeSheet(editor: editor) }
        .sheet(isPresented: $showsExport) { ExportSheet(editor: editor, name: name ?? "sprite") }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Toggle("Pixel Grid", systemImage: "grid", isOn: $editor.showsPixelGrid)
                .help("Show the pixel grid when zoomed in")
            Toggle("Onion Skin", systemImage: "square.2.layers.3d", isOn: $editor.showsOnionSkin)
                .help("Show neighboring frames as ghosts")
                .disabled(editor.sprite.frames.count < 2)
            Toggle("Timeline", systemImage: "film.stack", isOn: $editor.showsTimeline)
                .help("Show or hide the timeline")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Export", systemImage: "square.and.arrow.up") { showsExport = true }
                .help("Export images, animations, or a spritesheet")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Toggle("Inspector", systemImage: "sidebar.trailing", isOn: $showsInspector)
                .help("Show or hide the inspector")
        }
    }
}

struct EditorArea: View {
    @Bindable var editor: Editor
    @State private var timelineHeight = 0.0
    @State private var toolsWidth = 0.0

    var body: some View {
        SpriteCanvas(editor: editor, insets: NSEdgeInsets(top: 0, left: toolsWidth, bottom: editor.showsTimeline ? timelineHeight : 0, right: 0))
            // Not under the sidebars: that would nearly double the drawable for art nobody can see.
            .ignoresSafeArea(edges: .vertical)
            .overlay(alignment: .leading) {
                ToolPalette(editor: editor)
                    .padding(12)
                    .onGeometryChange(for: Double.self) { $0.size.width } action: { toolsWidth = $0 }
            }
            .overlay(alignment: .bottomTrailing) {
                StatusBar(editor: editor).padding(12)
            }
            .overlay(alignment: .top) {
                if let notice = editor.notice {
                    Text(notice)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect()
                        .padding(12)
                        .transition(.opacity)
                }
            }
            .animation(.snappy, value: editor.notice)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if editor.showsTimeline {
                    FrameTimeline(editor: editor)
                        .padding([.horizontal, .bottom], 12)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { timelineHeight = $0 }
                }
            }
    }
}

struct ToolPalette: View {
    @Bindable var editor: Editor
    @Namespace private var namespace

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Tool.allCases) { tool in
                let isSelected = editor.tool == tool
                Button { editor.tool = tool } label: {
                    Image(systemName: tool.symbol)
                        .frame(width: 32, height: 30)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(.tint)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("\(tool.name) (\(String(tool.key).uppercased()))")
                .accessibilityLabel(tool.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(5)
        .glassEffect(in: .rect(cornerRadius: 14))
        .animation(.snappy(duration: 0.15), value: editor.tool)
    }
}

struct StatusBar: View {
    let editor: Editor
    @Environment(\.displayScale) private var displayScale

    private var position: String {
        editor.hover.map { "\($0.x), \($0.y)" } ?? "\(editor.sprite.size.width) × \(editor.sprite.size.height)"
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(position)
                .monospacedDigit()
                .frame(minWidth: 72, alignment: .trailing)
            Divider().frame(height: 14)
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { editor.canvas?.zoomOut() }
            Button { editor.canvas?.zoomToFit() } label: {
                Text(verbatim: "\(Int((editor.zoom / displayScale * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(minWidth: 48)
            }
            .help("Zoom to fit")
            Button("Zoom In", systemImage: "plus.magnifyingglass") { editor.canvas?.zoomIn() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.callout)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassEffect()
    }
}
