import ImmijCore
import SwiftUI

struct TracingPanel: View {
    let editor: Editor
    @Binding var isImporting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tracing").font(.headline)
                Spacer()
                if let t = editor.sprite.tracing {
                    Button(t.isVisible ? "Hide Tracing" : "Show Tracing", systemImage: t.isVisible ? "eye" : "eye.slash") { editor.toggleTracing() }
                        .help("Show or hide the tracing (T)")
                    menu
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)

            if let t = editor.sprite.tracing {
                controls(t)
            } else {
                Button("Import Image…") { isImporting = true }
                Text("Or drop an image on the canvas.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var menu: some View {
        Menu {
            Button("Fit to Canvas") { editor.editTracing("Fit Tracing") { $0.fit(editor.sprite.size) } }
            Button("Fill Canvas") { editor.editTracing("Fill Tracing") { $0.fill(editor.sprite.size) } }
            Button("Center") { editor.editTracing("Center Tracing") { $0.center(in: editor.sprite.size) } }
            Divider()
            Button("Replace…") { isImporting = true }
            Button("Remove", role: .destructive) { editor.removeTracing() }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Tracing actions")
    }

    /// A binding to one property of the tracing, with quick successive changes as one undo step.
    private func bind<V>(_ path: WritableKeyPath<Tracing, V>, _ fallback: V, _ name: String) -> Binding<V> {
        Binding { editor.sprite.tracing?[keyPath: path] ?? fallback } set: { v in
            editor.editTracing(name, coalesce: name) { $0[keyPath: path] = v }
        }
    }

    @ViewBuilder private func controls(_ t: Tracing) -> some View {
        Text(verbatim: "\(t.name) · \(t.image.width) × \(t.image.height)")
            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        HStack {
            Text("Opacity")
            Slider(value: bind(\.opacity, 0.5, "Tracing Opacity"), in: 0...1)
                .accessibilityLabel("Tracing opacity")
            Text(verbatim: "\(Int((t.opacity * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
        }
        Picker("Position", selection: bind(\.isAbove, false, "Tracing Order")) {
            Text("Behind Art").tag(false)
            Text("In Front").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        Toggle("Adjust on canvas", isOn: Binding { editor.tool == .tracing } set: { editor.tool = $0 ? .tracing : .pencil })
            .help("Drag to move, drag a corner to scale (R)")
        HStack {
            Text("Source px per pixel")
            Spacer()
            field(bind(\.sourcePixelsPerPixel, 1, "Scale Tracing"))
        }
        .help("How many of the picture's pixels one sprite pixel covers. Match it to the picture's own grid to line up AI pixel art.")
        HStack {
            Text("X")
            field(bind(\.x, 0, "Move Tracing"))
            Spacer()
            Text("Y")
            field(bind(\.y, 0, "Move Tracing"))
        }
    }

    private func field(_ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number.precision(.fractionLength(0...3)).grouping(.never))
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 72)
    }
}
