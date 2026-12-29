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

    init(items: [Project]) { self.items = items }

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
    @State private var selected: Set<UUID>
    @State private var plan: BatchPlan
    @State private var before = false
    @State private var copies: SmartCopies?
    @State private var task: Task<Void, Never>?
    @State private var progress = ""
    @State private var saving = false
    @State private var failed: String?
    @State private var photosSaved = false
    @State private var initialEdit: Edit?
    private let completed: () -> Void

    init(initial: AutoTone, source: BatchSource = .smart, selection: Set<UUID> = [],
         completed: @escaping () -> Void = {}) {
        _plan = State(initialValue: BatchPlan(source: source, tone: initial))
        _selected = State(initialValue: selection)
        self.completed = completed
    }
    private var photos: [Project] { studio.library.projects.filter { !$0.isVideo } }
    private var ids: Set<UUID> { Set(photos.map(\.id)) }

    private var sourcePicker: some View {
        Menu {
            if let copied = studio.clipboard {
                Button("Copied edits", systemImage: "doc.on.clipboard") { plan.source = .copied(copied) }
            }
            if let initialEdit {
                Button("This photo’s edits", systemImage: "doc.on.doc") { plan.source = .current(initialEdit) }
            }
            Button("Smart Auto", systemImage: "wand.and.stars") { plan.source = .smart }
            if let list = studio.library.profiles, !list.isEmpty {
                Section("Profiles") {
                    ForEach(list) { value in
                        Button(value.name, systemImage: value.scope.symbol) { plan.source = .profile(value) }
                    }
                }
            }
            if !studio.library.recipes.isEmpty {
                Menu("Saved looks") {
                    ForEach(studio.library.recipes) { recipe in
                        Button(recipe.name) { plan.source = .look(recipe.name, recipe.style) }
                    }
                }
            }
        } label: {
            HStack {
                Text("Use").foregroundStyle(Palette.muted)
                Text(plan.source.title).font(.headline).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.subheadline)
            }.padding(.horizontal, 14).frame(minHeight: 48)
                .modifier(ControlGlass())
        }.accessibilityIdentifier("batch-source")
    }

    @ViewBuilder private var options: some View {
        if plan.source == .smart {
            SmartOptions(tone: $plan.tone, prefix: "batch-")
            SmartStrength(tone: $plan.tone, identifier: "batch-strength")
            Toggle("Recover low light", isOn: Binding(get: { plan.tone.lowLight == true },
                set: { plan.tone.lowLight = $0 ? true : nil })).frame(minHeight: 44)
        } else if plan.source.adjustable {
            Menu {
                Picker("Include", selection: $plan.scope) {
                    ForEach(EditScope.allCases) { scope in
                        Label(scope.rawValue, systemImage: scope.symbol).tag(scope)
                    }
                }
            } label: {
                HStack {
                    Text("Include").foregroundStyle(Palette.muted)
                    Spacer()
                    Text(plan.scope.rawValue)
                    Image(systemName: "chevron.down").font(.caption)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityIdentifier("batch-scope")
            if plan.scope == .full { fullWarning }
        } else if case .profile(let profile) = plan.source {
            if profile.scope == .full { fullWarning }
            else { Text(profile.scope.rawValue).font(.subheadline).foregroundStyle(Palette.muted) }
        }
    }

    private var fullWarning: some View {
        Text("Entire edit includes brush strokes, captions and layout.")
            .font(.footnote).foregroundStyle(Palette.muted)
    }

    private func tile(_ photo: Project) -> some View {
        let checked = selected.contains(photo.id)
        let preview = checked && !before ? plan.preview(photo) : photo
        return Button {
            if checked { selected.remove(photo.id) } else { selected.insert(photo.id) }
        } label: {
            ProjectTile(item: preview, exportPreview: true, livePreview: true)
                .aspectRatio(1, contentMode: .fit)
                .overlay { if checked { Rectangle().strokeBorder(Palette.gold, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(checked ? Palette.gold : Color.white)
                        .background(.black.opacity(0.7), in: Circle()).padding(7)
                }
        }.buttonStyle(.plain).accessibilityLabel(photo.sample ? "Sample · Amalfi" : photo.name)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .accessibilityValue(checked && !before ? "Proposed edit" : "Current photo")
    }

    private var selectionBar: some View {
        HStack {
            Button(!selected.isEmpty && selected == ids ? "Deselect all" : "Select all") {
                selected = selected == ids ? [] : ids
            }.disabled(photos.isEmpty).frame(minHeight: 44).accessibilityIdentifier("smart-all")
            Spacer()
            Button(before ? "Show edits" : "Show before") { before.toggle() }
                .frame(minHeight: 44).disabled(selected.isEmpty).accessibilityIdentifier("batch-before")
            Spacer()
            ImportButton(photosOnly: true)
        }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text(selected.isEmpty ? "Select photos or tap + to import." :
                 "Done updates projects and saves copies to Photos.")
                .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Menu {
                    Button("Apply to projects only") { finish(plan, ids: selected, saved: false) }
                    Button("Export copies") {
                        copies = SmartCopies(items: plan.snapshots(photos, selected: selected))
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle").frame(minWidth: 94, minHeight: 44)
                }.accessibilityIdentifier("batch-more")
                Button(action: run) {
                    Text("Done (\(selected.count))").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Palette.base).background(Palette.gold, in: Capsule())
                }.accessibilityIdentifier("smart-apply")
            }.disabled(before || selected.isEmpty || studio.importMessage != nil || studio.loading)
                .opacity(before || selected.isEmpty ? 0.5 : 1)
        }.padding(.top, 8)
    }

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 6) {
                    sourcePicker
                    options
                    selectionBar
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: photos.count == 1 ? 260 : 130), spacing: 5)], spacing: 5) {
                        ForEach(photos) { photo in tile(photo) }
                    }
                }
            }
            footer
        }
        .padding(.horizontal, 16).padding(.bottom, 8).background(Palette.base)
        .disabled(task != nil || photosSaved)
        .overlay {
            if task != nil {
                ZStack {
                    Palette.base.opacity(0.92).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                        Text(progress).font(.headline)
                        if !saving {
                            Button("Cancel", role: .cancel) { task?.cancel() }.frame(minHeight: 44)
                        }
                    }
                }.accessibilityAddTraits(.isModal)
            } else if photosSaved {
                VStack(spacing: 12) {
                    Text("Copies saved to Photos").font(.headline)
                    Text("Project changes couldn’t be saved. Free up space and retry without saving duplicate copies.")
                    Button("Retry project changes") { finish(plan, ids: selected, saved: true) }.frame(minHeight: 44)
                }.multilineTextAlignment(.center).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.base)
            }
        }
    }

    var body: some View {
        NavigationStack {
            content.navigationTitle("Batch Edit").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(photosSaved ? "Close" : "Cancel") { dismiss() }.disabled(task != nil)
                    }
                }
        }.lineLimit(nil).tint(Palette.gold).preferredColorScheme(.dark)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .interactiveDismissDisabled(task != nil || studio.importMessage != nil)
        .sheet(item: $copies) { snapshot in
            ExportView(items: snapshot.items, all: studio.projects, store: studio.store)
        }
        .alert("Batch couldn’t be saved", isPresented: Binding(get: { failed != nil },
            set: { if !$0 { failed = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failed ?? "") }
        .onAppear { if initialEdit == nil { initialEdit = studio.current?.edit } }
        .onChange(of: selected) { _, _ in before = false }
        .onChange(of: plan) { _, _ in before = false }
        .onChange(of: ids) { old, new in selected.formIntersection(new); selected.formUnion(new.subtracting(old)) }
    }

    private func finish(_ operation: BatchPlan, ids: Set<UUID>, saved: Bool) {
        guard studio.batchChange(ids, operation.apply) else {
            photosSaved = saved
            return
        }
        if saved { studio.flash("Saved \(ids.count) to Photos · projects updated") }
        completed()
        dismiss()
    }

    private func run() {
        let targets = selected.intersection(ids)
        guard task == nil, !targets.isEmpty, !photosSaved else { return }
        let operation = plan
        let items = operation.snapshots(photos, selected: targets)
        let all = studio.projects
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        progress = "Checking Photos access"
        task = Task { @MainActor in
            defer {
                try? FileManager.default.removeItem(at: folder)
                saving = false
                task = nil
            }
            do {
                try await MediaStore.authorizeSaving()
                let files = try await studio.store.renderBatch(items, all: all, folder: folder) { index in
                    progress = "Rendering \(index) of \(items.count)"
                }
                try Task.checkCancellation()
                saving = true
                progress = "Saving to Photos"
                try await MediaStore.addToPhotos(files)
                finish(operation, ids: targets, saved: true)
            } catch {
                if !Task.isCancelled { failed = error.localizedDescription }
            }
        }
    }
}
