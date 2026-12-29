import SwiftUI

struct Rail: View {
    @EnvironmentObject var studio: Studio
    let title: String
    var value: Binding<Double>
    var range: ClosedRange<Double> = 0...100
    var step = 1.0
    var baseline = 0.0
    var display: String? = nil
    var identifier: String? = nil

    var body: some View {
        HStack(spacing: 9) {
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 73, alignment: .leading).foregroundStyle(Palette.ink)
            Slider(value: value, in: range, step: step) { Text(title) } onEditingChanged: { changing in
                if changing { studio.startChange() } else { studio.finishChange() }
            }
            .accessibilityIdentifier(identifier ?? "slider-\(title)")
            .accessibilityValue(display ?? String(Int(value.wrappedValue.rounded())))
            Button {
                value.wrappedValue = baseline
            } label: {
                Text(display ?? String(Int(value.wrappedValue.rounded())))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .font(.system(.caption, design: .monospaced, weight: .medium))
                    .foregroundStyle(value.wrappedValue == baseline ? Palette.muted : Palette.gold)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Reset \(title)")
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 17)
        .frame(height: 46)
    }
}

struct TabText: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    init(_ title: String, _ selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.gold : Palette.muted)
                .lineLimit(1).fixedSize().frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .bottom) {
                    if selected { Capsule().fill(Palette.gold).frame(width: 16, height: 2).offset(y: -4) }
                }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct ToolIcon: View {
    let label: String
    let icon: String
    var selected = false
    var changed = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .regular))
                    .frame(width: 46, height: 46)
                    .background(selected ? Palette.gold : Palette.tile, in: Circle())
                    .foregroundStyle(selected ? Palette.base : Palette.ink)
                    .overlay(alignment: .topTrailing) {
                        if changed {
                            Circle().fill(Palette.gold).frame(width: 8, height: 8)
                                .overlay(Circle().stroke(Palette.surface, lineWidth: 1.4))
                        }
                    }
                Text(label).font(.caption2.weight(.medium))
                    .foregroundStyle(selected ? Palette.gold : Palette.muted).fixedSize()
            }
            .frame(minWidth: 65, minHeight: 74)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(changed ? "Adjusted" : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

struct LooksPanel: View {
    @EnvironmentObject var studio: Studio
    @Binding var saving: Bool
    let short: Bool
    @State private var family = "All"
    @State private var autoOpen = false
    private var filters: [Look] {
        if family == "Picks" { return [.neutral] + LookPicks(studio.current?.meter).looks }
        return [.neutral] + Look.all.filter {
            family == "All" || $0.family == family || (family == "Favorites" && studio.favorite($0.name))
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            if autoOpen && studio.edit.autoTone != nil {
                AutoControls { autoOpen = false }
            } else {
                browser
            }
        }
        .onChange(of: studio.current?.id) { _, _ in autoOpen = false }
        .onChange(of: studio.edit.autoTone) { _, value in if value == nil { autoOpen = false } }
    }

    @ViewBuilder private var browser: some View {
            HStack(spacing: 0) {
                Button {
                    if studio.edit.autoTone?.manual == nil {
                        studio.change { edit in
                            var tone = edit.autoTone ?? AutoTone()
                            tone.manual = AutoTone.Manual()
                            edit.autoTone = tone
                        }
                    }
                    autoOpen = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: studio.edit.autoTone == nil ? "wand.and.stars" : "checkmark")
                        Text("Auto")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.gold).padding(.horizontal, 12)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("auto")
                .accessibilityValue(studio.edit.autoTone == nil ? "Off" : "On")
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                Divider().frame(height: 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 13) {
                        ForEach(Look.families, id: \.self) { name in
                            TabText(name, family == name) {
                                family = name
                                if name == "Picks" { studio.flash(LookPicks(studio.current?.meter).title) }
                            }
                                .accessibilityIdentifier("family-\(name)")
                        }
                    }.padding(.horizontal, 12)
                }
                IconButton("Save look", "bookmark") { saving = true }.accessibilityIdentifier("save-look")
                    .padding(.trailing, 4)
            }.frame(height: 44)
            if family == "Favorites" && filters.count == 1 {
                Text("Tap the heart beside Intensity to keep a look here.")
                    .font(.subheadline).multilineTextAlignment(.center).padding(.horizontal, 24)
                    .foregroundStyle(Palette.muted).frame(maxHeight: .infinity)
            } else if family == "Saved", studio.library.recipes.isEmpty {
                Button("Save your current look") { saving = true }
                    .font(.subheadline).frame(maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 11) {
                        if family == "Saved" {
                            ForEach(studio.library.recipes) { recipe in
                                Swatch(title: recipe.name, style: recipe.style, small: short,
                                       selected: Edit().applyingStyle(studio.edit) == recipe.style) {
                                    studio.set(studio.edit.applyingStyle(recipe.style))
                                }
                                .contextMenu {
                                    Button("Remove look", systemImage: "trash", role: .destructive) {
                                        studio.removeRecipe(recipe.id)
                                    }
                                }
                            }
                        } else {
                            ForEach(filters) { look in
                                Swatch(title: look.name, style: previewStyle(look), small: short,
                                       selected: studio.edit.look == look.name) {
                                    studio.change {
                                        $0.look = look.name
                                        $0.amount = intensity(for: look)
                                        if look == .neutral { $0.autoTone = nil }
                                    }
                                }.accessibilityIdentifier("look-\(look.name)")
                            }
                        }
                    }.padding(.horizontal, 17)
                }
                .id(family)
            }
            if studio.edit.look != "Original" {
                intensity
            } else {
                Text("Select a look to adjust its intensity").font(.caption)
                    .foregroundStyle(Palette.muted).frame(height: 46)
            }
    }

    private var intensity: some View {
        let favorite = studio.favorite(studio.edit.look)
        return HStack(spacing: 0) {
            Rail(title: "Intensity", value: Binding(get: { studio.edit.amount },
                 set: { new in studio.change { $0.amount = new } }), baseline: 100)
            if Look.all.contains(where: { $0.name == studio.edit.look }) {
                IconButton(favorite ? "Remove from Favorites" : "Add to Favorites",
                           favorite ? "heart.fill" : "heart", selected: favorite) {
                    studio.toggleFavorite()
                }.accessibilityIdentifier("favorite-look")
                    .accessibilityAddTraits(favorite ? .isSelected : []).padding(.trailing, 6)
            }
        }
    }

    private func intensity(for look: Look) -> Double {
        if family == "Picks", look != .neutral { return LookPicks(studio.current?.meter).amount(look) }
        return 100
    }

    private func previewStyle(_ look: Look) -> Edit {
        var preview = Edit().applyingStyle(studio.edit)
        preview.look = look.name
        preview.amount = intensity(for: look)
        if look == .neutral { preview.autoTone = nil }
        return preview
    }
}

private struct AutoControls: View {
    @EnvironmentObject var studio: Studio
    @State private var settingAmount = false
    let close: () -> Void
    private var tone: AutoTone { studio.edit.autoTone ?? AutoTone() }
    private var focusLabel: String {
        switch studio.current?.meter?.scene?.focus {
        case .face: return "Face"
        case .attention: return "Subject"
        default: return "Center"
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    settingAmount.toggle()
                } label: {
                    Label("Auto \(Int(tone.amount ?? 100))%", systemImage: "slider.horizontal.3")
                        .foregroundStyle(Palette.gold).frame(minHeight: 44)
                }.accessibilityIdentifier("auto-amount")
                    .accessibilityHint("Change the amount of automatic correction")
                Text(focusLabel + " · " + studio.edit.look)
                    .foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                Button("Done") { close(); studio.flash("Fine-tune in Adjust and HSL") }
                    .frame(minWidth: 52, minHeight: 44)
                    .accessibilityIdentifier("auto-done")
            }.font(.subheadline.weight(.semibold))
            if settingAmount {
                Rail(title: "Auto", value: Binding(get: { tone.amount ?? 100 }, set: { value in
                    studio.change { $0.autoTone?.amount = value == 100 ? nil : value }
                }), baseline: 100)
                Button("Light and contrast") { settingAmount = false }
                    .frame(minHeight: 42).font(.subheadline)
            } else {
                lightPickers
            }
            actions
        }.padding(.horizontal, 16).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    @ViewBuilder private var lightPickers: some View {
            Picker("Brightness", selection: Binding(get: { tone.light }, set: { light in
                studio.change { $0.autoTone?.light = light }
            })) {
                ForEach(AutoTone.Light.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).frame(minHeight: 44)
            Picker("Contrast and color", selection: Binding(get: { tone.character }, set: { character in
                studio.change { $0.autoTone?.character = character }
            })) {
                ForEach(AutoTone.Character.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).frame(minHeight: 44)
    }

    private var actions: some View {
            HStack {
                Button("Off") { studio.change { $0.autoTone = nil }; close() }
                    .accessibilityLabel("Turn off Auto").accessibilityIdentifier("auto-off")
                    .frame(minWidth: 44, minHeight: 44)
                Spacer()
                TabText("Low light", tone.lowLight == true) {
                    let active = tone.lowLight == true
                    studio.change { $0.autoTone?.lowLight = active ? nil : true }
                }
                .accessibilityIdentifier("auto-low")
                .accessibilityHint("Lifts underexposed areas and protects highlights")
                Spacer()
                Button("Reset") {
                    studio.change { edit in
                        let manual = edit.autoTone?.manual
                        edit.autoTone = AutoTone(manual: manual)
                    }
                }
                    .frame(minWidth: 44, minHeight: 44).disabled(tone == AutoTone())
            }.font(.subheadline)
    }
}

struct Swatch: View {
    @EnvironmentObject var studio: Studio
    let title: String
    let style: Edit
    let small: Bool
    let selected: Bool
    let action: () -> Void
    @State private var image: CGImage?
    var body: some View {
        let width: CGFloat = small ? 49 : 60
        let height: CGFloat = small ? 54 : 70
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Palette.tile
                    if let image = style == Edit() ? studio.original : self.image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
                    }
                }
                .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 6).stroke(Palette.gold, lineWidth: 2.2).padding(-3)
                    }
                }
                Text(title).font(.caption2.weight(selected ? .semibold : .regular)).lineLimit(1)
                    .minimumScaleFactor(0.75).frame(width: width + 4)
                    .foregroundStyle(selected ? Palette.gold : Palette.ink)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(title)
        .task(id: SwatchKey(source: studio.original.map { ObjectIdentifier($0) }, edit: style)) {
            guard style != Edit(), let source = studio.source else { return }
            if let result = try? await PreviewEngine.shared.swatch(source, edit: style, meter: studio.current?.meter),
               !Task.isCancelled { image = result }
        }
    }
    private struct SwatchKey: Equatable {
        let source: ObjectIdentifier?
        let edit: Edit
    }
}

struct DialsPanel: View {
    @EnvironmentObject var studio: Studio
    let effects: Bool
    let short: Bool
    @State private var dial: Dial
    @State private var regionField = "Light"
    private var regional: Bool { dial == .sky || dial == .foreground }
    init(effects: Bool, short: Bool) {
        self.effects = effects
        self.short = short
        _dial = State(initialValue: effects ? .grain : .exposure)
    }
    private var set: [Dial] { effects ? Dial.effects : Dial.adjustments }
    private var regionActions: some View {
        HStack(spacing: 12) {
            ForEach(["Light", "Split", "Feather"], id: \.self) { label in
                TabText(label, regionField == label) { regionField = label }
                    .accessibilityIdentifier("region-\(label)")
            }
            Spacer(minLength: 0)
            Button("Balance") {
                regionField = "Light"
                Task { await studio.balanceRegions() }
            }.frame(minHeight: 44).font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.gold).accessibilityIdentifier("region-balance")
                .accessibilityHint("Balance light across the upper and lower parts of the frame")
        }
    }

    @ViewBuilder private var adjustmentRail: some View {
        if regional && regionField == "Split" {
            Rail(title: "Split", value: Binding(get: { studio.controls.splitHeight ?? 50 }, set: { height in
                studio.change { $0.splitHeight = height }
            }), range: 10...90, baseline: 50)
        } else if regional && regionField == "Feather" {
            Rail(title: "Feather", value: Binding(get: { studio.controls.feather ?? 50 }, set: { softness in
                studio.change { $0.feather = softness }
            }), baseline: 50)
        } else {
            Rail(title: dial.title, value: Binding(get: { studio.controls[dial] },
                set: { new in studio.change { $0[dial] = new } }), range: dial.range)
                .id(dial)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if regional {
                regionActions.padding(.horizontal, 17).frame(height: 44)
            } else {
            HStack {
                if dial == .subject && studio.edit.design.layout == .plain {
                    TabText(studio.picker == .light ? "Cancel" : "Place light", studio.picker == .light) {
                        studio.choose(.light)
                    }.accessibilityIdentifier("place-light")
                    if studio.edit.lightPoint != nil {
                        Button("Recenter") {
                            studio.picker = nil
                            studio.change { $0.lightPoint = nil }
                        }.font(.caption).frame(minHeight: 44).accessibilityIdentifier("restore-focus")
                    }
                } else if effects {
                    EffectMenu(dial: $dial)
                } else {
                    QuickFixMenu { dial = $0 }
                }
                Spacer()
                Button("Reset group") {
                    studio.picker = nil
                    studio.change { edit in
                        if !effects {
                            edit.lightPoint = nil
                            edit.splitHeight = nil
                            edit.feather = nil
                        }
                        for tool in set { edit[tool] = 0 }
                    }
                }.font(.caption).foregroundStyle(Palette.muted).frame(minHeight: 44)
            }.frame(height: 44).padding(.horizontal, 17)
            }
            ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(set) { tool in
                        ToolIcon(label: tool.title, icon: tool.icon, selected: dial == tool,
                                 changed: studio.controls[tool] != 0) {
                            studio.picker = nil
                            regionField = "Light"
                            dial = tool
                        }
                            .id(tool)
                            .accessibilityIdentifier("dial-\(tool.rawValue)")
                    }
                }.padding(.horizontal, 12)
            }
            .onChange(of: dial) { _, selected in
                if effects { reader.scrollTo(selected, anchor: .center) }
            }
            }
            adjustmentRail
        }
        .onChange(of: regionField) { _, field in studio.showGraduation = regional && field != "Light" }
        .onDisappear { studio.showGraduation = false }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct GraduationGuide: View {
    let edit: Edit
    var body: some View {
        Canvas { context, size in
            let y = size.height * (edit.splitHeight ?? 50) / 100
            let radius = size.height * (0.015 + (edit.feather ?? 50) * 0.0045)
            for position in [y - radius, y, y + radius] where position > 0 && position < size.height {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: position))
                path.addLine(to: CGPoint(x: size.width, y: position))
                let dashes: [CGFloat] = position == y ? [] : [6,5]
                context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 3, dash: dashes))
                context.stroke(path, with: .color(position == y ? Palette.gold : .white), style: StrokeStyle(lineWidth: 1, dash: dashes))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ColorPanel: View {
    @EnvironmentObject var studio: Studio
    private var channel: Channel { studio.selectedChannel }
    @State private var field = "Hue"
    private var path: WritableKeyPath<HSL, Double> {
        if field == "Hue" { return \.hue }
        if field == "Saturation" { return \.saturation }
        return \.lightness
    }
    private var mixes: some View {
        HStack(spacing: 0) {
            IconButton(studio.picker == .color ? "Cancel color selection" : "Pick a color from the photo",
                       studio.picker == .color ? "xmark" : "eyedropper", selected: studio.picker == .color) {
                studio.choose(.color)
            }.accessibilityIdentifier("pick-color").padding(.leading, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(ColorMix.seasons + ColorMix.accents) { mix in
                        TabText(mix.name, mix.matches(studio.controls)) {
                            studio.picker = nil
                            studio.change { mix.apply(to: &$0) }
                            studio.selectedChannel = mix.focus
                            field = mix.single ? "Saturation" : "Hue"
                        }
                        .accessibilityIdentifier("mix-\(mix.name)")
                        .accessibilityHint(mix.single ? "Boost just this color" : "Replace the HSL mix")
                    }
                }.padding(.horizontal, 6)
            }
            IconButton("Reset all colors", "arrow.counterclockwise") {
                studio.picker = nil
                studio.change { edit in
                    edit.colorMix = nil
                    edit.isolate = nil
                    for c in Channel.allCases { edit[c] = HSL() }
                }
            }.accessibilityIdentifier("reset-mix")
        }.padding(.trailing, 4).frame(height: 44)
    }
    var body: some View {
        VStack(spacing: 0) {
            mixes
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Channel.allCases) { color in
                        Button { studio.picker = nil; studio.selectedChannel = color } label: {
                            Circle().fill(Color(hue: color.center / 360, saturation: 0.76, brightness: 0.96))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if channel == color {
                                        Circle().stroke(Palette.ink, lineWidth: 2).padding(-4)
                                    }
                                    if studio.controls[color] != HSL() {
                                        Circle().fill(.black.opacity(0.78)).frame(width: 7, height: 7)
                                    }
                                }.frame(width: 44, height: 44).contentShape(Circle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(color.rawValue.capitalized)
                            .accessibilityAddTraits(channel == color ? .isSelected : [])
                            .accessibilityIdentifier("channel-\(color.rawValue)")
                    }
                }.padding(.horizontal, 9)
            }
            HStack(spacing: 6) {
                colorOptions
                Spacer(minLength: 0)
                ForEach(["Hue", "Saturation", "Lightness", "Mix"], id: \.self) { label in
                    TabText(label, field == label) { field = label }.accessibilityIdentifier("hsl-\(label)")
                }
            }.padding(.horizontal, 10).dynamicTypeSize(...DynamicTypeSize.large)
            if field == "Mix" {
                Rail(title: "HSL mix", value: Binding(get: { studio.edit.colorMix ?? 100 }, set: { value in
                    studio.change { $0.colorMix = value == 100 ? nil : value }
                }), baseline: 100)
            } else {
                channelRail
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var colorOptions: some View {
        Menu {
            Button("Keep only \(channel.rawValue)", systemImage: "circle.lefthalf.filled") {
                studio.change { edit in
                    if edit.colorMix == 0 { edit.colorMix = nil }
                    edit.isolate = channel
                }
                field = "Mix"
            }
            if studio.edit.isolate != nil {
                Button("Restore all colors", systemImage: "circle.dotted") { studio.change { $0.isolate = nil } }
            }
            Button("Reset \(channel.rawValue)") { studio.change { $0[channel] = HSL() } }
        } label: {
            HStack(spacing: 3) {
                Text(channel.rawValue.capitalized)
                Image(systemName: "chevron.down").font(.caption2)
            }.font(.caption.weight(.semibold))
                .foregroundStyle(studio.edit.isolate == nil ? Palette.muted : Palette.gold)
                .frame(minWidth: 44, minHeight: 44).lineLimit(1).minimumScaleFactor(0.7)
        }.accessibilityIdentifier("color-options")
    }

    private var channelRail: some View {
            Rail(title: field, value: Binding(get: { studio.controls[channel][keyPath: path] },
                    set: { new in
                        var changed = studio.controls[channel]
                        changed[keyPath: path] = new
                        studio.change { $0[channel] = changed }
                    }), range: -100...100)
    }
}

struct CropPanel: View {
    @State private var profiles = false
    @EnvironmentObject var studio: Studio
    @State private var control = "Zoom"
    @State private var scanning = false
    @State private var leveling = false
    private var path: WritableKeyPath<Crop, Double> {
        switch control {
        case "Angle": return \.angle
        case "Horizontal": return \.x
        case "Vertical": return \.y
        default: return \.zoom
        }
    }
    private var limits: ClosedRange<Double> {
        switch control {
        case "Angle": return -25...25
        case "Zoom": return 1...5
        default: return -1...1
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                IconButton("Rotate clockwise", "rotate.right") { studio.change { $0.crop.turns = ($0.crop.turns + 1) % 4 } }
                    .accessibilityIdentifier("rotate")
                IconButton("Mirror", "arrow.left.and.right.righttriangle.left.righttriangle.right",
                           selected: studio.edit.crop.mirrored) { studio.change { $0.crop.mirrored.toggle() } }
                IconButton("Level horizon", "level", selected: studio.edit.crop.angle != 0) {
                    control = "Angle"
                    leveling = true
                    Task { await studio.level(); leveling = false }
                }.accessibilityIdentifier("level").disabled(leveling)
                Spacer()
                TabText(scanning ? "Scanning…" : (studio.edit.crop.content == nil ? "Auto Crop" : "Clear edges"), studio.edit.crop.content != nil) {
                    scanning = true
                    Task { await studio.autoCrop(); scanning = false }
                }
                .disabled(scanning)
                .accessibilityIdentifier("auto-crop")
                .accessibilityHint("Remove or restore solid black bars at the edges")
                Spacer()
                Button("Profiles") { studio.pausePlayback(); profiles = true }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.gold)
                    .frame(minHeight: 44).accessibilityIdentifier("crop-profiles")
                    .sheet(isPresented: $profiles) { ProfileShelf(scope: .crop).modifier(StudioMessages()) }
            }.lineLimit(1).minimumScaleFactor(0.75).padding(.leading, 6).padding(.trailing, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    IconButton("Reset crop", "arrow.counterclockwise") { studio.change { $0.crop = Crop() } }
                    ForEach(Aspect.allCases) { ratio in
                        let selected = studio.edit.crop.aspect == ratio
                        Button { studio.change { $0.crop.aspect = ratio } } label: {
                            Text(ratio.rawValue).font(.subheadline.weight(.medium))
                                .padding(.horizontal, 11).frame(minWidth: 48, minHeight: 34)
                                .foregroundStyle(selected ? Palette.base : Palette.ink)
                                .background(selected ? Palette.gold : Palette.tile, in: RoundedRectangle(cornerRadius: 7))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("crop-\(ratio.rawValue)")
                    }
                }.padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 17) {
                    ForEach(["Zoom", "Angle", "Horizontal", "Vertical"], id: \.self) { label in
                        TabText(label, control == label) { control = label }
                    }
                }.padding(.horizontal, 17)
            }
            Rail(title: control, value: Binding(get: { studio.edit.crop[keyPath: path] },
                set: { new in studio.change { $0.crop[keyPath: path] = new } }),
                 range: limits, step: control == "Angle" ? 0.1 : 0.01, baseline: control == "Zoom" ? 1 : 0,
                 display: String(format: "%.2f", studio.edit.crop[keyPath: path])).id(control)
        }.dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
