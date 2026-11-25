import ImmijCore
import SwiftUI

/// Linear frame strip with playback. Playback runs in the preview so the canvas stays editable.
struct FrameTimeline: View {
    @Bindable var editor: Editor

    private var duration: Binding<Int> {
        Binding { editor.sprite.frames[editor.frameIndex].durationMS } set: { editor.setDuration($0) }
    }

    private func controls(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 8 : 14) {
            Button("Previous Frame", systemImage: "backward.frame.fill") { editor.stepFrame(-1) }.help("Previous frame (,)")
            Button(editor.isPlaying ? "Pause" : "Play", systemImage: editor.isPlaying ? "pause.fill" : "play.fill") { editor.togglePlayback() }
                .help("Play in the preview (Return)")
            Button("Next Frame", systemImage: "forward.frame.fill") { editor.stepFrame(1) }.help("Next frame (.)")
            FrameCounter(editor: editor).fixedSize()
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                TextField("Duration", value: duration, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: isCompact ? 48 : 60)
                Text("ms").foregroundStyle(.secondary).fixedSize()
            }
            if !isCompact {
                Button("Apply to All") { editor.setDurationForAll(duration.wrappedValue) }
                    .labelStyle(.titleOnly)
                    .font(.callout)
                    .help("Use this duration for every frame")
            }
            Divider().frame(height: 16)
            Button("Add Frame", systemImage: "plus") { editor.addFrame(duplicating: false) }.help("Add a blank frame")
            Button("Duplicate Frame", systemImage: "plus.square.on.square") { editor.addFrame(duplicating: true) }.help("Duplicate this frame")
            Button("Delete Frame", systemImage: "trash") { editor.deleteFrame() }
                .help("Delete this frame")
                .disabled(editor.sprite.frames.count < 2)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    var body: some View {
        VStack(spacing: 8) {
            // Beside the inspector, SwiftUI turns any minimum width here into a much larger one
            // for the window's contents, which then spill out of it. So claim none.
            ViewThatFits(in: .horizontal) {
                controls(isCompact: false)
                controls(isCompact: true)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .clipped()

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(Array(editor.sprite.frames.enumerated()), id: \.element.id) { i, frame in
                            FrameCell(editor: editor, frame: frame, index: i).id(frame.id)
                        }
                    }
                    .padding(2)
                }
                .frame(height: 66)
                .onChange(of: editor.frameIndex) {
                    withAnimation { proxy.scrollTo(editor.sprite.frames[editor.frameIndex].id) }
                }
            }
        }
        .padding(12)
        .glassEffect(in: .rect(cornerRadius: 16))
    }
}

// Separate views so a playback tick redraws two labels, not the whole strip.

struct FrameCounter: View {
    let editor: Editor
    var body: some View {
        Text("\(editor.previewFrame + 1) of \(editor.sprite.frames.count)")
            .monospacedDigit().foregroundStyle(.secondary).font(.callout)
    }
}

struct FrameNumber: View {
    let editor: Editor
    let index: Int
    var body: some View {
        let isPlayhead = editor.isPlaying && editor.playbackFrame == index
        Text("\(index + 1)")
            .font(.caption2).monospacedDigit()
            .foregroundStyle(isPlayhead ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .fontWeight(isPlayhead ? .bold : .regular)
    }
}

struct FrameCell: View {
    let editor: Editor
    let frame: Frame
    let index: Int

    var body: some View {
        let isCurrent = editor.frameIndex == index
        VStack(spacing: 3) {
            Thumbnail(image: editor.frameThumbnail(frame.id))
                .frame(width: 44, height: 44)
                .overlay {
                    if isCurrent { RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 3) }
                }
            FrameNumber(editor: editor, index: index)
        }
        .contentShape(.rect)
        .onTapGesture { editor.selectFrame(index) }
        .draggable("frame:\(index)")
        .dropDestination(for: String.self) { items, _ in
            guard let item = items.first, item.hasPrefix("frame:"), let from = Int(item.dropFirst(6)),
                  editor.sprite.frames.indices.contains(from) else { return false }
            editor.moveFrame(from: from, to: index)
            return true
        }
        .contextMenu {
            Button("Move Left") { editor.moveFrame(from: index, to: index - 1) }.disabled(index == 0)
            Button("Move Right") { editor.moveFrame(from: index, to: index + 1) }.disabled(index == editor.sprite.frames.count - 1)
        }
        .accessibilityLabel("Frame \(index + 1), \(frame.durationMS) milliseconds")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }
}
