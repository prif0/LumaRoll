import SwiftUI

extension Edit {
    func smartEdit(_ choice: AutoTone) -> Edit {
        var copy = self
        var tone = autoTone ?? AutoTone()
        tone.light = choice.light
        tone.character = choice.character
        tone.lowLight = choice.lowLight
        tone.landscape = true
        tone.amount = choice.amount
        if tone.manual == nil { tone.manual = AutoTone.Manual() }
        copy.autoTone = tone
        return copy
    }
}

extension Project {
    func smartPreview(_ tone: AutoTone) -> Project {
        var copy = self
        copy.edit = edit.smartEdit(tone)
        return copy
    }
}

struct SmartCopies: Identifiable {
    let id = UUID()
    let items: [Project]

    init(roll: [Project], selected: Set<UUID>, tone: AutoTone) {
        items = roll.filter { !$0.isVideo && selected.contains($0.id) }.map { $0.smartPreview(tone) }
    }
}

private struct SmartStrength: View {
    @Binding var tone: AutoTone
    let identifier: String
    var editing: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 10) {
            Text("Strength").font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
            Slider(value: Binding(get: { tone.amount ?? 100 },
                                  set: { tone.amount = $0 == 100 ? nil : $0 }),
                   in: 0...100, step: 5, onEditingChanged: editing)
                .accessibilityLabel("Smart strength")
                .accessibilityValue("\(Int(tone.amount ?? 100)) percent")
                .accessibilityIdentifier(identifier)
            Button { tone.amount = nil } label: {
                Text("\(Int(tone.amount ?? 100))%").font(.caption.monospacedDigit())
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
            }.accessibilityLabel("Reset Smart strength")
        }.frame(minHeight: 44)
    }
}

private struct SmartOptions: View {
    @Binding var tone: AutoTone
    var active = true
    var prefix = "smart-"

    var body: some View {
        VStack(spacing: 8) {
            row(AutoTone.Light.allCases, selection: $tone.light)
            row(AutoTone.Character.allCases, selection: $tone.character)
        }
    }

    private func row<T: RawRepresentable & Hashable>(_ values: [T], selection: Binding<T>) -> some View where T.RawValue == String {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { item in
                let selected = active && selection.wrappedValue == item
                Button { selection.wrappedValue = item } label: {
                    Text(item.rawValue).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Palette.base : Palette.ink)
                        .background(selected ? Palette.gold : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityIdentifier(prefix + item.rawValue.lowercased())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.background(Palette.tile, in: RoundedRectangle(cornerRadius: 9))
    }
}

struct SmartPanel: View {
    @EnvironmentObject private var studio: Studio
    let batch: () -> Void
    private var current: AutoTone? { studio.edit.autoTone }
    private var tone: Binding<AutoTone> {
        Binding(get: { current ?? AutoTone() }, set: { studio.set(studio.edit.smartEdit($0)) })
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    if current == nil { tone.wrappedValue = AutoTone() }
                    else { studio.change { $0.autoTone = nil } }
                } label: {
                    Label("Auto", systemImage: current == nil ? "wand.and.stars" : "checkmark")
                        .foregroundStyle(current == nil ? Palette.ink : Palette.gold)
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("smart-auto").accessibilityValue(current == nil ? "Off" : "On")
                Spacer(minLength: 0)
                Button("Low light") {
                    var next = tone.wrappedValue
                    next.lowLight = next.lowLight == true ? nil : true
                    tone.wrappedValue = next
                }.foregroundStyle(current?.lowLight == true ? Palette.gold : Palette.ink)
                    .accessibilityAddTraits(current?.lowLight == true ? .isSelected : [])
                    .frame(minHeight: 44).accessibilityIdentifier("smart-low")
                Spacer(minLength: 0)
                Button(action: batch) {
                    Label("Batch Edit", systemImage: "square.stack").frame(minHeight: 44)
                }.foregroundStyle(Palette.gold).accessibilityIdentifier("smart-batch")
            }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            SmartOptions(tone: tone, active: current != nil)
            if current != nil {
                SmartStrength(tone: tone, identifier: "smart-strength") { moving in
                    if moving { studio.startChange() } else { studio.finishChange() }
                }
            }
        }.padding(.horizontal, 14).padding(.vertical, 12).background(Palette.surface)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

struct SmartBatch: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var tone: AutoTone
    @State private var before = false
    @State private var copies: SmartCopies?

    init(initial: AutoTone) { _tone = State(initialValue: initial) }
    private var photos: [Project] { studio.library.projects.filter { !$0.isVideo } }
    private var ids: Set<UUID> { Set(photos.map(\.id)) }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("Apply changes your projects. Export a copy to keep them as they are.")
                .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button {
                    copies = SmartCopies(roll: photos, selected: selected, tone: tone)
                } label: {
                    Text("Export copies").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered).accessibilityIdentifier("smart-export")
                Button {
                    let targets = selected.intersection(ids)
                    guard !targets.isEmpty else { return }
                    studio.batchChange(targets) { $0.smartEdit(tone) }
                    if studio.error == nil { dismiss() }
                } label: {
                    Text("Apply (\(selected.count))").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).foregroundStyle(Palette.base)
                    .accessibilityIdentifier("smart-apply")
            }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .disabled(before || selected.isEmpty || studio.importMessage != nil || studio.loading)
        }
    }

    private func tile(_ photo: Project) -> some View {
        let checked = selected.contains(photo.id)
        let preview = checked && !before ? photo.smartPreview(tone) : photo
        return Button {
            if checked { selected.remove(photo.id) } else { selected.insert(photo.id) }
        } label: {
            ProjectTile(item: preview, livePreview: true)
                .aspectRatio(1, contentMode: .fit)
                .overlay { if checked { Rectangle().strokeBorder(Palette.gold, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(checked ? Palette.gold : Color.white)
                        .background(.black.opacity(0.7), in: Circle()).padding(7)
                }
        }.buttonStyle(.plain).accessibilityLabel(photo.name)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .accessibilityValue(checked && !before ? "Proposed edit" : "Current photo")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 4) {
                SmartOptions(tone: $tone, prefix: "batch-")
                SmartStrength(tone: $tone, identifier: "batch-strength")
                Toggle("Recover low light", isOn: Binding(get: { tone.lowLight == true },
                    set: { tone.lowLight = $0 ? true : nil })).frame(minHeight: 44)
                HStack {
                    Button(selected == ids ? "Deselect all" : "Select all") {
                        selected = selected == ids ? [] : ids
                    }.disabled(photos.isEmpty).frame(minHeight: 44).accessibilityIdentifier("smart-all")
                    Spacer()
                    Button(before ? "Show edits" : "Show before") { before.toggle() }
                        .frame(minHeight: 44).disabled(selected.isEmpty)
                        .accessibilityIdentifier("batch-before")
                    Spacer()
                    ImportButton(photosOnly: true)
                }.font(.subheadline)
                ScrollView {
                    if photos.isEmpty { Text("Tap + to import photos into this roll.").padding() }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 5)], spacing: 5) {
                        ForEach(photos) { photo in tile(photo) }
                    }
                }
                footer
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .background(Palette.base).navigationTitle("Batch Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.tint(Palette.gold).preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sheet(item: $copies) { snapshot in
            ExportView(items: snapshot.items, all: studio.projects, store: studio.store)
        }
        .onChange(of: selected) { _, _ in before = false }
        .onChange(of: tone) { _, _ in before = false }
        .onChange(of: ids) { old, new in selected.formIntersection(new); selected.formUnion(new.subtracting(old)) }
    }
}
