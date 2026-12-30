import SwiftUI
import CoreImage

struct ProWorkspace: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    let project: Project
    @State private var layers: [LocalMask]
    @State private var active: UUID?
    @State private var past = [[LocalMask]]()
    @State private var future = [[LocalMask]]()
    @State private var field = MaskDial.exposure
    @State private var touch = MaskTouch.place
    @State private var diameter = 9.0
    @State private var reveal = false
    @State private var compare = false
    @State private var result: MaskPreview?
    @State private var before: CGImage?
    @State private var rendered: MaskViewState?
    @State private var failed = false
    @State private var replace = false
    @State private var shaping = false

    init(project: Project) {
        self.project = project
        let list = project.edit.masks ?? []
        _layers = State(initialValue: list)
        _active = State(initialValue: list.last?.id)
        _touch = State(initialValue: Self.tool(list.last?.kind))
    }

    private static func tool(_ kind: MaskKind?) -> MaskTouch {
        kind == .subject || kind == .background || kind == .brush ? .paint : .place
    }
    private var index: Int? { layers.firstIndex { $0.id == active } }
    private var layer: LocalMask? { index.map { layers[$0] } }
    private var state: MaskViewState { MaskViewState(layers: layers, overlay: reveal ? active : nil) }
    private var old: [LocalMask] { project.edit.masks ?? [] }
    private var changed: Bool { layers != old }
    private var size: CGSize { studio.source?.extent.size ?? .zero }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    if let frame = compare ? before : result?.image {
                        ProCanvas(image: frame, layer: compare ? nil : layer, touch: touch, diameter: diameter,
                                  crop: project.edit.crop, originalSize: size, finish: draw)
                            .allowsHitTesting(!compare && layer != nil)
                    }
                    if failed {
                        Text("Preview unavailable. Undo the last change or cancel.").padding().background(Palette.tile)
                    } else if rendered != state {
                        ProgressView().padding(12).background(.black.opacity(0.6), in: Circle()).allowsHitTesting(false)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 8)
                actionBar
                if let layer {
                    VStack(spacing: 0) {
                        layerStrip
                        hint(layer)
                        if shaping { shapeTools(layer) }
                        else { adjustments(layer) }
                    }.background(Palette.surface)
                } else { startTools.background(Palette.surface) }
            }
            .foregroundStyle(Palette.ink).background(Palette.base)
            .navigationTitle("Pro masks").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard studio.current?.id == project.id else { dismiss(); return }
                        studio.change { $0.masks = layers.isEmpty ? nil : layers }
                        dismiss()
                    }.disabled(!changed || failed || rendered != state || compare)
                        .accessibilityIdentifier("pro-apply")
                }
            }
        }.tint(Palette.gold).preferredColorScheme(.dark)
            .interactiveDismissDisabled(changed)
            .task(id: state) { await refresh(state) }
            .onChange(of: studio.current?.id) { _, id in if id != project.id { dismiss() } }
            .confirmationDialog("Replace these masks with Canopy?", isPresented: $replace, titleVisibility: .visible) {
                Button("Replace masks") { canopy() }
            }
    }

    private var startTools: some View {
        VStack(spacing: 9) {
            Button { canopy() } label: {
                HStack(spacing: 11) {
                    Image(systemName: "sun.haze.fill").font(.title2)
                    VStack(alignment: .leading) {
                        Text("Canopy").font(.headline)
                        Text("Warm light, deep greens, detailed eyes").font(.caption).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }.padding(13).foregroundStyle(Palette.base).background(Palette.gold, in: RoundedRectangle(cornerRadius: 16))
            }.accessibilityIdentifier("pro-canopy")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 6) {
                ForEach(MaskKind.allCases, id: \.self) { kind in
                    Button { add(kind) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: kind.symbol).font(.title3)
                            Text(kind.rawValue).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity, minHeight: 55).background(Palette.tile, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityIdentifier("new-" + kind.rawValue)
                }
            }
        }.padding(13)
    }

    private var actionBar: some View {
        HStack(spacing: 0) {
            IconButton("Undo mask change", "arrow.uturn.backward") {
                if let previous = past.popLast() { future.append(layers); restore(previous) }
            }.disabled(past.isEmpty).opacity(past.isEmpty ? 0.3 : 1).accessibilityIdentifier("pro-undo")
            IconButton("Redo mask change", "arrow.uturn.forward") {
                if let next = future.popLast() { past.append(layers); restore(next) }
            }.disabled(future.isEmpty).opacity(future.isEmpty ? 0.3 : 1)
            Spacer(minLength: 0)
            Button(compare ? "Show edit" : "Before") { compare.toggle() }
                .font(.subheadline.weight(.medium)).frame(minHeight: 44).disabled(before == nil)
                .accessibilityIdentifier("pro-before")
            Spacer(minLength: 0)
            IconButton("Show mask", "circle.lefthalf.filled", selected: reveal) {
                compare = false
                reveal.toggle()
            }.disabled(layer == nil).accessibilityIdentifier("pro-overlay")
            Menu {
                ForEach(MaskKind.allCases, id: \.self) { kind in
                    Button(kind.rawValue, systemImage: kind.symbol) { add(kind) }.disabled(layers.count >= 8)
                }
                Divider()
                Button("Canopy", systemImage: "sun.haze") {
                    if layers.isEmpty { canopy() } else { replace = true }
                }
            } label: {
                Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44)
            }.accessibilityLabel("Add mask").accessibilityIdentifier("pro-add")
        }.padding(.horizontal, 8)
    }

    private var layerStrip: some View {
        HStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(layers) { item in
                            let selected = active == item.id
                            Button { choose(item) } label: {
                                Label(item.title, systemImage: item.visible ? item.kind.symbol : "eye.slash")
                                    .font(.subheadline.weight(.medium)).padding(.horizontal, 12)
                                    .frame(minHeight: 34).foregroundStyle(selected ? Palette.base : Palette.ink)
                                    .background(selected ? Palette.gold : Palette.tile, in: Capsule()).frame(minHeight: 44)
                            }.buttonStyle(.plain).id(item.id)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("layer-" + item.title)
                        }
                    }.padding(.leading, 10)
                }.onChange(of: active, initial: true) { _, id in if let id { reader.scrollTo(id, anchor: .center) } }
            }
            Menu {
                Button(layer?.visible == false ? "Show layer" : "Hide layer", systemImage: "eye") { change { $0.visible.toggle() } }
                Button("Invert selection", systemImage: "circle.righthalf.filled") { change { $0.inverted.toggle() }; reveal = true }
                if layer?.kind == .eyes {
                    Button("Detect eyes again") { change { $0.spots = [] }; reveal = true }
                }
                Button("Clear brush marks") { change { $0.strokes = [] } }.disabled(layer?.strokes.isEmpty != false)
                Button("Duplicate layer", systemImage: "plus.square.on.square") {
                    guard var copy = layer else { return }
                    savePoint()
                    copy.id = UUID()
                    copy.title = String(copy.kind.rawValue + " " + String(layers.count + 1))
                    layers.append(copy)
                    choose(copy)
                }.disabled(layers.count >= 8)
                Button("Delete layer", role: .destructive) {
                    guard let index else { return }
                    savePoint()
                    layers.remove(at: index)
                    restore(layers)
                }
            } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel("Layer options").accessibilityIdentifier("layer-options")
        }
    }

    private func hint(_ mask: LocalMask) -> some View {
        HStack(spacing: 5) {
            Text(instruction(mask)).font(.caption).foregroundStyle(Palette.muted)
                .lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(shaping ? "Adjust" : "Refine") {
                shaping.toggle()
                compare = false
                reveal = shaping
            }.font(.subheadline.bold()).frame(minWidth: 60, minHeight: 44).accessibilityIdentifier("pro-refine")
        }.padding(.horizontal, 14)
    }

    private func instruction(_ mask: LocalMask) -> String {
        if !mask.visible { return "Layer hidden. Use ••• to show it." }
        if touch == .erase { return "Paint over an area to remove it." }
        switch mask.kind {
        case .subject, .background:
            if result?.method == .unavailable { return "No subject found. Paint your selection." }
            if result?.method == .attention { return "Soft selection. Brush to add or refine." }
            return "Smart selection. Brush to add detail."
        case .eyes:
            if !mask.spots.isEmpty { return "Manual eyes. Tap to add or remove." }
            return (result?.eyes ?? 0) > 0 ? "Eyes detected. Tap to place manually." : "Tap each eye to light it."
        case .linear: return touch == .place ? "Drag from full effect to zero." : "Paint to extend the gradient."
        case .radial: return touch == .place ? "Drag from the center to the edge." : "Paint to extend the glow."
        case .brush: return "Paint directly on the photo."
        }
    }

    private func adjustments(_ mask: LocalMask) -> some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(MaskDial.allCases, id: \.self) { dial in
                        Button { field = dial; reveal = false; compare = false } label: {
                            VStack(spacing: 3) {
                                Text(dial.rawValue).font(.caption.weight(.medium))
                                Text(String(Int(mask.values[dial] ?? 0))).font(.caption.monospacedDigit())
                            }.frame(minWidth: 48, minHeight: 44)
                                .foregroundStyle(field == dial ? Palette.gold : Palette.muted)
                        }.accessibilityIdentifier("mask-" + dial.rawValue)
                    }
                }.padding(.horizontal, 14)
            }
            slider(field.rawValue, Binding(get: { mask.values[field] ?? 0 }, set: { value in
                guard let index else { return }
                layers[index].values[field] = value
                compare = false
                reveal = false
            }), -100...100)
        }.padding(.bottom, 5)
    }

    private func shapeTools(_ mask: LocalMask) -> some View {
        VStack(spacing: 0) {
            Picker("Refinement", selection: $touch) {
                if mask.kind == .linear || mask.kind == .radial || mask.kind == .eyes {
                    Text("Place").tag(MaskTouch.place)
                }
                Text("Add").tag(MaskTouch.paint)
                Text("Erase").tag(MaskTouch.erase)
            }.pickerStyle(.segmented).padding(.horizontal, 12)
            if touch != .place { slider("Brush size", $diameter, 1...45, history: false) }
            else if mask.kind == .eyes { slider("Eye size", value(\.radius), 0.5...8, step: 0.25) }
            slider("Feather", value(\.feather), 0...100)
            slider("Amount", value(\.amount), 0...100)
        }
    }

    private func value(_ key: WritableKeyPath<LocalMask, Double>) -> Binding<Double> {
        Binding(get: { layer?[keyPath: key] ?? 0 }, set: { v in
            guard let index else { return }
            layers[index][keyPath: key] = v
        })
    }

    private func slider(_ name: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>,
                        step: Double = 1, history: Bool = true) -> some View {
        HStack {
            Text(name).font(.caption).frame(width: 80, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            Slider(value: binding, in: range, step: step) { began in if began && history { savePoint() } }
                .accessibilityLabel(name).accessibilityIdentifier("local-" + name)
            Text(String(format: step == 1 ? "%.0f" : "%.2f", binding.wrappedValue))
                .font(.caption.monospacedDigit()).frame(width: 38)
        }.frame(minHeight: 44).padding(.horizontal, 13)
    }
}

extension ProWorkspace {
    private func savePoint() {
        past.append(layers)
        if past.count > 35 { past.removeFirst() }
        future.removeAll()
        compare = false
    }
    private func restore(_ snapshot: [LocalMask]) {
        layers = snapshot
        if let selected = layer ?? snapshot.last { choose(selected) }
        else { active = nil; shaping = false; compare = false; reveal = false }
    }
    private func change(_ block: (inout LocalMask) -> Void) {
        guard let index else { return }
        savePoint()
        block(&layers[index])
    }
    private func choose(_ item: LocalMask) {
        active = item.id
        touch = Self.tool(item.kind)
        shaping = false
        compare = false
        reveal = false
        field = .exposure
    }
    private func source(_ point: CGPoint) -> CGPoint {
        project.edit.crop.sourcePoint(for: point, input: size)
    }
    private func add(_ kind: MaskKind) {
        guard layers.count < 8 else { return }
        savePoint()
        let start = source(CGPoint(x: 0.5, y: kind == .linear ? 0.1 : 0.5))
        let end = source(CGPoint(x: kind == .linear ? 0.5 : 0.81, y: 0.55))
        var item = LocalMask(kind, start: start, end: end)
        let count = layers.filter { $0.kind == kind }.count
        if count > 0 { item.title = "\(kind.rawValue) \(count + 1)" }
        layers.append(item)
        choose(item)
        reveal = true
    }
    private func canopy() {
        savePoint()
        let list = LocalMask.canopy(crop: project.edit.crop, size: size)
        layers = list
        if let item = list.first(where: { $0.kind == .subject }) { choose(item) }
    }
    private func draw(_ path: [CGPoint]) {
        guard let layer, layer.visible, let first = path.first, let last = path.last else { return }
        let a = source(first), b = source(last)
        if touch == .place && layer.kind == .eyes {
            change { item in
                if let match = item.spots.firstIndex(where: { hypot($0.x-b.x, $0.y-b.y) < 0.018 }) {
                    item.spots.remove(at: match)
                } else if item.spots.count < 24 { item.spots.append(b) }
            }
        } else if touch == .place {
            change { item in
                if hypot(first.x-last.x, first.y-last.y) < 0.015 {
                    item.end.x += b.x-item.start.x
                    item.end.y += b.y-item.start.y
                    item.start = b
                } else {
                    item.start = a
                    item.end = b
                }
            }
        } else {
            let area = project.edit.crop.outputSize(for: size)
            let ratio = min(area.width, area.height) / max(1, min(size.width, size.height))
            let mark = MaskStroke(path: path.map(source), diameter: diameter * ratio / 100, erase: touch == .erase)
            change { $0.strokes.append(mark) }
        }
    }
    private func refresh(_ snapshot: MaskViewState) async {
        guard let source = studio.source, studio.current?.id == project.id else { failed = true; return }
        failed = false
        do {
            if before == nil {
                let frame = try await PreviewEngine.shared.maskPreview(source, project: project,
                    state: MaskViewState(layers: [], overlay: nil))
                try Task.checkCancellation()
                before = frame.image
                result = frame
            }
            try await Task.sleep(for: .milliseconds(70))
            let output = try await PreviewEngine.shared.maskPreview(source, project: project, state: snapshot)
            try Task.checkCancellation()
            result = output
            rendered = snapshot
        } catch { if !Task.isCancelled { failed = true } }
    }
}
