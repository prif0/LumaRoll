import SwiftUI

extension Design {
    static func template(_ layout: Layout, keeping value: String) -> Design {
        var d = Design(layout: layout, text: value)
        switch layout {
        case .negative, .film, .cinema, .contact:
            d.mat = .charcoal
        case .instant, .gallery:
            d.y = 0.91
            d.face = .italic
            d.ink = .charcoal
            d.shadow = false
        case .cover:
            d.y = 0.12
            d.size = 13
            d.face = .serif
            if d.text.isEmpty { d.text = "JOURNAL" }
        case .subtitles:
            d.face = .bold
            d.size = 4.6
            d.ink = .butter
            if d.text.isEmpty { d.text = "Somewhere in time" }
        case .date:
            d.mat = .butter
        case .polaroids:
            d.mat = .olive
        case .arch:
            d.mat = .poppy
        case .circle:
            d.mat = .blue
        default: break
        }
        return d
    }
}

struct DesignPanel: View {
    @EnvironmentObject var studio: Studio
    @Binding var editText: Bool
    @Binding var customize: Bool
    @State private var templates = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { templates = true } label: {
                    Label("Templates", systemImage: "rectangle.grid.2x2")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }.accessibilityIdentifier("templates")
                Spacer()
                Button("Reset design") { studio.change { $0.design = Design() } }
                    .font(.caption).foregroundStyle(Palette.muted).frame(minHeight: 44)
            }.frame(height: 44).padding(.horizontal, 17)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 13) {
                    ForEach(Layout.allCases) { layout in
                        let template = Design.template(layout, keeping: "")
                        Swatch(title: layout.rawValue, style: Edit(design: template), small: true,
                               selected: studio.edit.design.layout == layout) {
                            studio.change {
                                let old = $0.design
                                let isDefault = old.text == Design.template(old.layout, keeping: "").text ||
                                    old.series?.setting.captions.contains(old.text) == true
                                var d = Design.template(layout, keeping: isDefault ? "" : old.text)
                                if layout.canCombine {
                                    d.extraID = old.extraID
                                    d.thirdID = old.thirdID
                                    d.fourthID = old.fourthID
                                }
                                $0.design = d
                            }
                        }.accessibilityIdentifier("template-\(layout.rawValue)")
                    }
                }.padding(.horizontal, 16)
            }
            HStack {
                Button { editText = true } label: {
                    Label(studio.edit.design.text.isEmpty ? "Add text" : "Edit text", systemImage: "textformat")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.accessibilityIdentifier("add-text")
                Divider().frame(height: 21)
                Button { customize = true } label: {
                    Label(studio.edit.design.layout.canCombine ? "Photos & mat" : "Frame color", systemImage: "paintpalette")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled([Layout.plain, .subtitles].contains(studio.edit.design.layout))
                .accessibilityIdentifier("customize")
            }.font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }.dynamicTypeSize(...DynamicTypeSize.xLarge)
            .sheet(isPresented: $templates) { TemplatePicker() }
    }
}

struct Inks: View {
    @Binding var ink: Ink
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Ink.allCases) { color in
                    Button { ink = color } label: {
                        Circle().fill(Color(uiColor: color.color)).frame(width: 34, height: 34)
                            .overlay {
                                Circle().stroke(Palette.muted.opacity(0.5), lineWidth: 1)
                                if ink == color {
                                    Image(systemName: "checkmark").font(.body.bold())
                                        .foregroundStyle(Color(uiColor: color.foreground))
                                }
                            }
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(color.rawValue.capitalized)
                        .accessibilityAddTraits(ink == color ? .isSelected : [])
                }
            }.padding(.horizontal, 14)
        }
    }
}

struct CaptionView: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State var design: Design
    @State private var image: CGImage?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let preview = image ?? studio.preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .accessibilityLabel("Text preview")
                        .onTapGesture { typing = false }
                }
                ScrollView {
                    VStack(spacing: 6) {
                        TextField("Write a caption", text: $design.text, axis: .vertical)
                            .lineLimit(1...4).textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("caption")
                            .focused($typing).padding(.horizontal, 18).padding(.top, 14)
                            .onChange(of: design.text) { _, text in
                                if text.count > 240 { design.text = String(text.prefix(240)) }
                            }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 20) {
                                ForEach(Lettering.allCases) { face in
                                    Button { design.face = face } label: {
                                        Text(face.rawValue).font(Font(face.font(19)))
                                            .foregroundStyle(design.face == face ? Palette.gold : Palette.ink)
                                            .frame(minWidth: 44, minHeight: 44)
                                    }.accessibilityAddTraits(design.face == face ? .isSelected : [])
                                }
                            }.padding(.horizontal, 18)
                        }
                        Inks(ink: $design.ink)
                        control("Size", $design.size, 2...22, 0.5)
                        control("Horizontal", $design.x, 0...1, 0.01)
                        control("Vertical", $design.y, 0...1, 0.01)
                        Toggle("Shadow", isOn: $design.shadow).padding(.horizontal, 20).frame(minHeight: 44)
                        if !studio.edit.design.text.isEmpty {
                            Button("Remove text", role: .destructive) {
                                studio.change { $0.design.text = "" }
                                dismiss()
                            }.frame(minHeight: 44)
                        }
                    }
                }.frame(maxHeight: typing ? 170 : 365).scrollDismissesKeyboard(.interactively)
            }
            .background(Palette.base).navigationTitle("Text").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { studio.change { $0.design = design }; dismiss() }
                        .accessibilityIdentifier("caption-done")
                }
            }
            .task(id: design) {
                guard let source = studio.source, var item = studio.current else { return }
                item.edit.design = design
                do {
                    try await Task.sleep(for: .milliseconds(60))
                    let rendered = try await PreviewEngine.shared.preview(source, project: item, store: studio.store,
                                                                          projects: studio.projects, time: studio.playhead)
                    if !Task.isCancelled { image = rendered }
                } catch { if !Task.isCancelled { studio.error = error.localizedDescription } }
            }
        }
    }

    private func control(_ name: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) :
            AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Text(name).font(.subheadline)
                .frame(width: textSize.isAccessibilitySize ? nil : 98, alignment: .leading)
            Slider(value: binding, in: range, step: step) { Text(name) }.frame(minHeight: 44)
        }.padding(.horizontal, 20)
    }
}

struct DesignOptions: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Frame color").font(.headline).padding(.horizontal, 18)
                    Inks(ink: Binding(get: { studio.edit.design.mat }, set: { next in studio.change { $0.design.mat = next } }))
                    if studio.edit.design.layout.canCombine {
                        companion("Second photo", \.extraID)
                        if [.triptych, .contact].contains(studio.edit.design.layout) {
                            companion("Third photo", \.thirdID)
                        }
                        if studio.edit.design.layout == .contact {
                            companion("Fourth photo", \.fourthID)
                        }
                    }
                }.padding(.top, 12)
            }.navigationTitle("Customize").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
    private func companion(_ label: String, _ field: WritableKeyPath<Design, UUID?>) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(.headline).padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    Button("Detail") { studio.change { $0.design[keyPath: field] = nil } }
                        .frame(width: 70, height: 78).background(Palette.tile)
                    ForEach(studio.library.projects.filter { !$0.isVideo && $0.id != studio.current?.id }) { item in
                        Button { studio.change { $0.design[keyPath: field] = item.id } } label: {
                            ProjectTile(item: item).frame(width: 70, height: 78).clipped()
                                .overlay { if studio.edit.design[keyPath: field] == item.id { Rectangle().stroke(Palette.gold, lineWidth: 3) } }
                        }.buttonStyle(.plain).accessibilityLabel("Use \(item.name)")
                    }
                }.padding(.horizontal, 18)
            }
            if studio.library.projects.filter({ !$0.isVideo && $0.id != studio.current?.id }).isEmpty {
                Text("Import another photo into this roll to replace the detail crop.")
                    .font(.caption).foregroundStyle(Palette.muted).padding(.horizontal, 18)
            }
        }
    }
}

struct MotionPanel: View {
    @EnvironmentObject var studio: Studio
    @Binding var showClips: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Clip").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(studio.edit.motion.seconds(for: studio.duration), specifier: "%.1f") s")
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(Palette.muted)
            }.padding(.horizontal, 18).frame(height: 38)
            HStack(spacing: 6) {
                ToolIcon(label: "Trim", icon: "scissors") { showClips = true }
                Menu {
                    ForEach([0.25, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0], id: \.self) { speed in
                        Button("\(String(format: "%g", speed))×") { studio.change { $0.motion.speed = speed } }
                            .accessibilityIdentifier("speed-\(String(format: "%g", speed))")
                    }
                } label: { menuIcon("speedometer", "\(String(format: "%g", studio.edit.motion.speed))×") }
                    .accessibilityLabel("Playback speed").accessibilityIdentifier("speed")
                Menu {
                    Button("Original") { studio.change { $0.motion.fps = 0 } }
                    ForEach([4, 8, 12, 16, 24, 30], id: \.self) { fps in
                        Button("\(fps) fps") { studio.change { $0.motion.fps = fps } }
                    }
                } label: { menuIcon("film", studio.edit.motion.fps == 0 ? "Stop motion" : "\(studio.edit.motion.fps) fps") }
                    .accessibilityLabel("Stop motion frame rate")
                ToolIcon(label: studio.edit.motion.muted ? "Unmute" : "Mute",
                         icon: studio.edit.motion.muted ? "speaker.slash" : "speaker.wave.2",
                         selected: studio.edit.motion.muted) { studio.change { $0.motion.muted.toggle() } }
            }.frame(maxHeight: .infinity)
            HStack {
                Text(clock(studio.playhead)).font(.caption.monospacedDigit())
                Slider(value: Binding(get: { studio.playhead }, set: { studio.seek($0) }),
                       in: 0...max(studio.duration, 0.01)) { Text("Scrub clip") }
                Text(clock(studio.duration)).font(.caption.monospacedDigit())
            }.padding(.horizontal, 18).frame(height: 46)
        }.dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func menuIcon(_ icon: String, _ label: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 21)).frame(width: 46, height: 46)
                .foregroundStyle(Palette.ink).background(Palette.tile, in: Circle())
            Text(label).font(.caption2.weight(.medium)).foregroundStyle(Palette.muted)
        }.frame(minWidth: 68, minHeight: 74)
    }
}

struct TrimView: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    private var minSpan: Double { min(1, 0.25 / max(0.25, studio.duration)) }
    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if let image = studio.preview {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Rail(title: "Start", value: Binding(get: { studio.edit.motion.start }, set: { next in
                    studio.change { $0.motion.start = min(next, max(0, $0.motion.end - minSpan)) }
                }), range: 0...1, step: 0.001, display: clock(studio.edit.motion.start * studio.duration))
                Rail(title: "End", value: Binding(get: { studio.edit.motion.end }, set: { next in
                    studio.change { $0.motion.end = max(next, min(1, $0.motion.start + minSpan)) }
                }), range: 0...1, step: 0.001, baseline: 1, display: clock(studio.edit.motion.end * studio.duration))
                Text("\(studio.edit.motion.seconds(for: studio.duration), specifier: "%.2f") seconds after speed changes")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }.padding(.vertical, 16).navigationTitle("Trim clip").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { studio.seek(studio.edit.motion.start * studio.duration); dismiss() }
                    }
                }
        }
    }
}
