import SwiftUI

struct ProfileShelf: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var scope: EditScope
    @State private var name = ""
    @State private var removing: EditProfile?
    @State private var renaming: EditProfile?
    @State private var replacement = ""
    @State private var frameEditor = false
    @State private var batch: EditProfile?
    @State private var showingSave = false

    init(scope: EditScope) { _scope = State(initialValue: scope) }

    private var roll: Roll { studio.library.rolls[studio.library.rollIndex] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { frameEditor = true } label: {
                        Label("Set screenshot edges", systemImage: "crop")
                    }.accessibilityIdentifier("screenshot-edges")
                    Button { name = ""; showingSave = true } label: {
                        Label("Save current settings", systemImage: "plus")
                    }.accessibilityIdentifier("save-profile")
                } footer: {
                    Text("Save a crop for Framed. Tap ••• beside it to crop new photos in this roll automatically.")
                        .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                }
                Section("My profiles") {
                    if (studio.library.profiles ?? []).isEmpty {
                        Text("Saved profiles appear here and in Batch Edit.").foregroundStyle(Palette.muted)
                    }
                    ForEach(studio.library.profiles ?? []) { value in row(value) }
                }
                if let active = studio.library.photoProfile {
                    Section("New photos in \(roll.name)") {
                        Button("Stop applying \(active.name)") { studio.setPhotoProfile(nil) }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Palette.base)
            .navigationTitle("Edit profiles").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $frameEditor) {
                ScreenshotEdges(crop: studio.edit.crop) { crop in
                    studio.change { $0.crop = crop }
                    scope = .crop
                }
            }
            .sheet(isPresented: $showingSave) { saveSheet }
            .sheet(item: $batch) { value in
                SmartBatch(initial: AutoTone(), source: .profile(value)).modifier(StudioMessages())
            }
            .alert("Rename profile", isPresented: Binding(get: { renaming != nil },
                set: { if !$0 { renaming = nil } })) {
                TextField("Profile name", text: $replacement)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if var value = renaming {
                        value.name = String(replacement.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
                        studio.saveProfile(value)
                    }
                }.disabled(replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog("Delete this profile?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { item in
                Button("Delete \(item.name)", role: .destructive) { studio.removeProfile(item.id) }
            } message: { _ in Text("Existing edits will stay in your rolls.") }
        }.lineLimit(nil).tint(Palette.gold)
    }

    private func row(_ value: EditProfile) -> some View {
        let active = roll.photoProfileID == value.id
        return HStack {
            Button {
                studio.set(value.apply(to: studio.edit))
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: value.scope.symbol).frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(value.name).font(.headline).foregroundStyle(Palette.ink)
                        Text(value.scope.rawValue).font(.subheadline).foregroundStyle(Palette.muted)
                        if active { Text("On import · \(roll.name)").font(.caption) }
                    }
                }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityHint("Apply to this project")
            Menu {
                Button("Batch Edit", systemImage: "square.stack") { batch = value }
                Button(active ? "Stop applying on import" : "Use for new photos in \(roll.name)",
                       systemImage: "photo.badge.plus") { studio.setPhotoProfile(active ? nil : value.id) }
                if value.scope == .crop || value.edit.crop != Crop() {
                    Button("Copy crop for Photos", systemImage: "doc.on.doc") {
                        if let code = try? ShareProfiles.code(value) {
                            UIPasteboard.general.setItems([["public.utf8-plain-text": code]],
                                options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 300)])
                            studio.flash("Crop copied for 5 minutes")
                        }
                    }
                }
                Button("Rename", systemImage: "pencil") { renaming = value; replacement = value.name }
                Button("Delete", systemImage: "trash", role: .destructive) { removing = value }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
            }.accessibilityLabel("Options for \(value.name)").accessibilityIdentifier("profile-options")
        }
    }

    private var saveSheet: some View {
        NavigationStack {
            Form {
                TextField("Profile name", text: $name).accessibilityIdentifier("profile-name")
                Section {
                    Picker("Include", selection: $scope) {
                        ForEach(EditScope.allCases) { item in
                            Label(item.rawValue, systemImage: item.symbol).tag(item)
                        }
                    }.pickerStyle(.inline)
                } footer: {
                    Text(scope == .full ? "Includes brush strokes, lighting, captions and layout. Each clip keeps its timing and audio." :
                        "Crop includes the screenshot edges, zoom, position and rotation.")
                }
            }.navigationTitle("Save profile").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showingSave = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let item = EditProfile(name: name, scope: scope, source: studio.edit)
                        if studio.saveProfile(item) { showingSave = false }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("confirm-profile")
                }
            }
        }
    }
}

// The interface uses distances from the four edges of the upright screenshot.
// Core Image stores the bottom-left corner of the surviving area.
struct ScreenshotInsets: Equatable {
    enum Side: String, CaseIterable { case top = "Top", bottom = "Bottom", left = "Left", right = "Right" }
    private var values: [Side: CGFloat]
    init(_ box: CGRect?) {
        let r = box ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        values = [.top: 1 - r.maxY, .bottom: r.minY, .left: r.minX, .right: 1 - r.maxX]
    }
    var rect: CGRect? {
        guard values.values.contains(where: { $0 > 0.000001 }) else { return nil }
        return CGRect(x: self[.left], y: self[.bottom],
                      width: 1 - self[.left] - self[.right], height: 1 - self[.top] - self[.bottom])
    }
    func limit(_ side: Side) -> CGFloat {
        let opposite: Side
        switch side {
        case .top: opposite = .bottom
        case .bottom: opposite = .top
        case .left: opposite = .right
        case .right: opposite = .left
        }
        return max(0, 0.95 - self[opposite])
    }
    subscript(side: Side) -> CGFloat {
        get { values[side] ?? 0 }
        set { values[side] = min(limit(side), max(0, newValue)) }
    }
}

private struct ScreenshotEdges: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var edges: ScreenshotInsets
    @State private var side: ScreenshotInsets.Side = .top
    @State private var scanning = false
    @State private var hint = "Drag any edge or use the slider."
    let apply: (Crop) -> Void

    init(crop: Crop, apply: @escaping (Crop) -> Void) {
        _edges = State(initialValue: ScreenshotInsets(crop.content))
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if let image = studio.original {
                    GeometryReader { proxy in
                        let scale = min(proxy.size.width / CGFloat(image.width), proxy.size.height / CGFloat(image.height))
                        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                        canvas(image, size).position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    }.padding(18)
                }
                Text(hint).font(.footnote).foregroundStyle(Palette.muted)
                Picker("Edge", selection: $side) {
                    ForEach(ScreenshotInsets.Side.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Slider(value: Binding(get: { Double(edges[side]) }, set: { edges[side] = CGFloat($0) }),
                           in: 0...max(0.00001, Double(edges.limit(side))), step: 0.0005)
                        .accessibilityLabel(side.rawValue + " inset").accessibilityIdentifier("edge-slider")
                    Text(String(format: "%.2f%%", Double(edges[side]) * 100)).font(.footnote.monospacedDigit())
                }.frame(minHeight: 44)
                HStack {
                    Button("Reset") { edges = ScreenshotInsets(nil); hint = "Drag any edge or use the slider." }
                    Spacer()
                    Button(scanning ? "Scanning…" : "Detect black bars") { detect() }
                }.frame(minHeight: 44)
            }.padding(.horizontal, 18).padding(.bottom, 8).disabled(scanning)
            .background(Palette.base)
            .navigationTitle("Screenshot edges").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use crop") {
                        apply(Crop(content: edges.rect))
                        dismiss()
                    }.disabled(scanning || studio.original == nil).accessibilityIdentifier("use-edges")
                }
            }
        }
    }

    private func canvas(_ image: CGImage, _ size: CGSize) -> some View {
        let w = size.width, h = size.height
        let x = edges[.left] * w, y = edges[.top] * h
        let box = CGRect(x: x, y: y, width: (1 - edges[.right]) * w - x, height: (1 - edges[.bottom]) * h - y)
        return ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1).resizable()
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRect(box) }
                .fill(.black.opacity(0.64), style: FillStyle(eoFill: true))
            Rectangle().strokeBorder(Palette.gold, lineWidth: 2)
                .frame(width: box.width, height: box.height).offset(x: x, y: y)
            ForEach(ScreenshotInsets.Side.allCases, id: \.self) { edge in
                let horizontal = edge == .top || edge == .bottom
                Capsule().fill(edge == side ? Palette.gold : Color.white)
                    .frame(width: horizontal ? 34 : 5, height: horizontal ? 5 : 34)
                    .frame(width: horizontal ? max(44, box.width - 36) : 44,
                           height: horizontal ? 44 : max(44, box.height - 36))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("edges")).onChanged { drag in
                        side = edge
                        switch edge {
                        case .top: edges[edge] = drag.location.y / h
                        case .bottom: edges[edge] = 1 - drag.location.y / h
                        case .left: edges[edge] = drag.location.x / w
                        case .right: edges[edge] = 1 - drag.location.x / w
                        }
                    })
                    .position(x: horizontal ? box.midX : (edge == .left ? box.minX : box.maxX),
                              y: !horizontal ? box.midY : (edge == .top ? box.minY : box.maxY))
                    .accessibilityHidden(true)
            }
        }.frame(width: w, height: h).coordinateSpace(name: "edges")
    }

    private func detect() {
        guard let item = studio.current else { return }
        scanning = true
        Task {
            defer { scanning = false }
            do {
                if let rect = try await studio.store.detectBars(item, second: studio.playhead) {
                    edges = ScreenshotInsets(rect)
                    hint = "Black bars removed. Fine-tune the edges."
                } else { hint = "No solid black bars found. Drag the edges." }
            } catch { hint = error.localizedDescription }
        }
    }
}
