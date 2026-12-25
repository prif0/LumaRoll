import SwiftUI
import CoreImage

struct BrushWorkspace: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BrushDraft
    @State private var tool = PaintTool.brighten
    @State private var diameter = 15.0
    @State private var strength = 55.0
    @State private var erasing = 100.0
    @State private var before: CGImage?
    @State private var result: CGImage?
    @State private var rendered: [PaintStroke]?
    @State private var comparing = false
    @State private var failed = false

    init(existing: [PaintStroke]) {
        _draft = State(initialValue: BrushDraft(existing))
    }

    private var changed: Bool { draft.strokes != (studio.edit.strokes ?? []) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                ZStack {
                    if let image = comparing ? before : result {
                        PaintCanvas(bitmap: image, diameter: diameter, erase: tool == .erase) { path in
                            guard let source = studio.source else { return }
                            draft.append(PaintStroke(tool: tool, strength: tool == .erase ? erasing : strength,
                                sizePercent: diameter, path: path, crop: studio.edit.crop, sourceSize: source.extent.size))
                        }.allowsHitTesting(!comparing)
                    }
                    if failed {
                        Text("Couldn’t preview this edit. Undo or cancel to try again.")
                            .padding().background(Palette.surface)
                    } else if rendered != draft.strokes {
                        ProgressView().padding(12).background(.black.opacity(0.7), in: Circle()).allowsHitTesting(false)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                history
                tools
                VStack(spacing: 0) {
                    slider("Size", $diameter, 2...45)
                    slider("Strength", tool == .erase ? $erasing : $strength, 1...100)
                }.padding(.horizontal)
            }
            .foregroundStyle(Palette.ink).background(Palette.base)
            .navigationTitle("Brush").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        let strokes = draft.strokes
                        studio.change { $0.strokes = strokes.isEmpty ? nil : strokes }
                        dismiss()
                    }.disabled(!changed || rendered != draft.strokes || comparing || failed)
                        .accessibilityIdentifier("brush-apply")
                }
            }
        }
        .tint(Palette.gold).preferredColorScheme(.dark)
        .interactiveDismissDisabled(changed)
        .task(id: draft.strokes) { await refresh(draft.strokes) }
    }

    private var history: some View {
        HStack(spacing: 6) {
            IconButton("Undo stroke", "arrow.uturn.backward") { draft.undo() }
                .disabled(!draft.canUndo).opacity(draft.canUndo ? 1 : 0.4).accessibilityIdentifier("brush-undo")
            IconButton("Redo stroke", "arrow.uturn.forward") { draft.redo() }
                .disabled(!draft.canRedo).opacity(draft.canRedo ? 1 : 0.4).accessibilityIdentifier("brush-redo")
            Spacer()
            Button(comparing ? "Show edits" : "Show before") { comparing.toggle() }
                .font(.subheadline).frame(minHeight: 44).accessibilityIdentifier("brush-before")
                .disabled(draft.strokes.isEmpty)
            Spacer()
            IconButton("Clear strokes", "trash") { draft.clear() }
                .disabled(draft.strokes.isEmpty).opacity(draft.strokes.isEmpty ? 0.4 : 1)
                .accessibilityIdentifier("brush-clear")
        }.padding(.horizontal, 10)
    }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(PaintTool.allCases, id: \.self) { item in
                Button { tool = item; comparing = false } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.symbol).font(.system(size: 19))
                        Text(item.rawValue).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    }.foregroundStyle(item == tool ? Palette.gold : Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 55).contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityAddTraits(item == tool ? .isSelected : [])
                .accessibilityIdentifier("brush-" + item.rawValue.lowercased())
            }
        }.background(Palette.surface)
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(name).font(.subheadline).frame(width: 72, alignment: .leading).minimumScaleFactor(0.7)
            Slider(value: value, in: range, step: 1).accessibilityLabel(name)
                .accessibilityValue("\(Int(value.wrappedValue)) percent")
            Text("\(Int(value.wrappedValue))%").font(.caption.monospacedDigit()).frame(width: 44)
        }.frame(minHeight: 44)
    }

    private func refresh(_ strokes: [PaintStroke]) async {
        comparing = false
        failed = false
        guard var item = studio.current, let source = studio.source else { failed = true; return }
        item.edit.design = Design()
        do {
            if before == nil {
                item.edit.strokes = nil
                let image = try await PreviewEngine.shared.preview(source, project: item, store: studio.store, projects: [], time: 0)
                try Task.checkCancellation()
                before = image
            }
            if strokes.isEmpty {
                result = before
            } else {
                item.edit.strokes = strokes
                let image = try await PreviewEngine.shared.preview(source, project: item, store: studio.store, projects: [], time: 0)
                try Task.checkCancellation()
                result = image
            }
            rendered = strokes
        } catch { if !Task.isCancelled { failed = true } }
    }
}

private struct PaintCanvas: View {
    let bitmap: CGImage
    let diameter: Double
    let erase: Bool
    let finish: ([CGPoint]) -> Void
    @State private var path = [CGPoint]()

    var body: some View {
        GeometryReader { proxy in
            let width = CGFloat(bitmap.width), height = CGFloat(bitmap.height)
            let scale = min(proxy.size.width / width, proxy.size.height / height)
            let size = CGSize(width: width * scale, height: height * scale)
            Image(decorative: bitmap, scale: 1).resizable()
                .frame(width: size.width, height: size.height)
                .overlay { guide }.clipped().contentShape(Rectangle())
                .gesture(drag(in: size))
                .accessibilityElement(children: .ignore).accessibilityLabel("Brush canvas")
                .accessibilityHint("Draw on the photo or double tap to paint the center.")
                .accessibilityAction { finish([CGPoint(x: 0.5, y: 0.5)]) }
                .accessibilityIdentifier("brush-canvas")
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private var guide: some View {
        Canvas { context, size in
            guard let last = path.last else { return }
            let d = min(size.width, size.height) * diameter / 100
            let circle = Path(ellipseIn: CGRect(x: last.x - d/2, y: last.y - d/2, width: d, height: d))
            let color = (erase ? Color.white : Palette.gold).opacity(0.4)
            if path.count == 1 {
                context.fill(circle, with: .color(color))
            } else {
                var line = Path()
                line.addLines(path)
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: d, lineCap: .round, lineJoin: .round))
            }
            context.stroke(circle, with: .color(.black.opacity(0.6)), lineWidth: 3)
            context.stroke(circle, with: .color(.white), lineWidth: 1.5)
        }.allowsHitTesting(false)
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            if let p = path.last, hypot(p.x - value.location.x, p.y - value.location.y) < 1 { return }
            path.append(value.location)
        }.onEnded { value in
            defer { path = [] }
            guard size.width > 0, size.height > 0 else { return }
            if path.last != value.location { path.append(value.location) }
            finish(path.map { CGPoint(x: min(1, max(0, $0.x / size.width)), y: min(1, max(0, 1 - $0.y / size.height))) })
        }
    }
}
