import SwiftUI

extension Edit {
    func smartEdit(_ choice: AutoTone) -> Edit {
        var copy = self
        var tone = autoTone ?? AutoTone()
        tone.light = choice.light
        tone.character = choice.character
        tone.lowLight = choice.lowLight
        tone.landscape = true
        tone.amount = nil
        if tone.manual == nil { tone.manual = AutoTone.Manual() }
        copy.autoTone = tone
        return copy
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
        }.padding(.horizontal, 14).padding(.vertical, 12).background(Palette.surface)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

struct SmartBatch: View {
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var tone: AutoTone

    init(initial: AutoTone) { _tone = State(initialValue: initial) }
    private var photos: [Project] { studio.library.projects.filter { !$0.isVideo } }
    private var ids: Set<UUID> { Set(photos.map(\.id)) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                SmartOptions(tone: $tone, prefix: "batch-")
                Toggle("Recover low light", isOn: Binding(get: { tone.lowLight == true },
                    set: { tone.lowLight = $0 ? true : nil })).frame(minHeight: 44)
                HStack {
                    Button(selected == ids ? "Deselect all" : "Select all") {
                        selected = selected == ids ? [] : ids
                    }.disabled(photos.isEmpty).frame(minHeight: 44).accessibilityIdentifier("smart-all")
                    Spacer()
                    Text("\(selected.count) selected").foregroundStyle(Palette.muted)
                    ImportButton()
                }.font(.subheadline)
                ScrollView {
                    if photos.isEmpty { Text("Tap + to import photos into this roll.").padding() }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 5)], spacing: 5) {
                        ForEach(photos) { photo in
                            let checked = selected.contains(photo.id)
                            Button {
                                if checked { selected.remove(photo.id) } else { selected.insert(photo.id) }
                            } label: {
                                ProjectTile(item: photo)
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay { if checked { Rectangle().strokeBorder(Palette.gold, lineWidth: 3) } }
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(checked ? Palette.gold : Color.white)
                                            .background(.black.opacity(0.7), in: Circle()).padding(7)
                                    }
                            }.buttonStyle(.plain).accessibilityLabel(photo.name)
                            .accessibilityAddTraits(checked ? .isSelected : [])
                        }
                    }
                }
                Text("Each photo gets its own correction. Find previous edits in Versions.")
                    .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                Button {
                    let targets = selected.intersection(ids)
                    guard !targets.isEmpty else { return }
                    studio.batchChange(targets) { $0.smartEdit(tone) }
                    if studio.error == nil { dismiss() }
                } label: {
                    Text("Apply to \(selected.count) \(selected.count == 1 ? "photo" : "photos")")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).foregroundStyle(Palette.base)
                    .disabled(selected.isEmpty || studio.importMessage != nil || studio.loading)
                    .accessibilityIdentifier("smart-apply")
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .background(Palette.base).navigationTitle("Batch Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.tint(Palette.gold).preferredColorScheme(.dark)
        .onChange(of: ids) { old, new in selected.formIntersection(new); selected.formUnion(new.subtracting(old)) }
    }
}
