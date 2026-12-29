import SwiftUI

struct ProjectTile: View {
    @EnvironmentObject var studio: Studio
    let item: Project
    var exportPreview = false
    var livePreview = false
    @State private var bitmap: CGImage?
    @State private var failed = false
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Palette.tile
                if let bitmap {
                    Image(decorative: bitmap, scale: 1).resizable()
                        .aspectRatio(contentMode: exportPreview ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else if failed {
                    Image(systemName: "exclamationmark.triangle")
                } else { ProgressView() }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            .overlay(alignment: .bottomLeading) {
                if !exportPreview && (item.isVideo || item.sample) {
                    Group {
                        if item.isVideo { Image(systemName: "play.fill") } else { Text("Sample") }
                    }.font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4)).padding(6)
                }
            }
        }.task(id: item) {
            do {
                if livePreview && bitmap != nil { try await Task.sleep(for: .milliseconds(85)) }
                let result = try await PreviewEngine.shared.thumbnail(item, store: studio.store, projects: item.edit.design.layout.canCombine ? studio.projects : [])
                if !Task.isCancelled { bitmap = result; failed = false }
            } catch { if !Task.isCancelled { bitmap = nil; failed = true } }
        }
    }
}

struct RollView: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var plan = false
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var confirmDelete = false
    @State private var createRoll = false
    @State private var renaming = false
    @State private var confirmEmptyRoll = false
    @State private var rollName = ""
    @State private var batch = false
    @State private var pasteKind: Bool?
    @State private var editingBatch = false
    private var items: [Project] { studio.library.projects }
    private var batchItems: [Project] { items.filter { selected.contains($0.id) } }
    private var title: String { studio.library.rolls[studio.library.rollIndex].name }

    var body: some View {
        NavigationStack {
            rollContent
                .background(Palette.base)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("roll-done")
                    }
                    ToolbarItem(placement: .principal) { rollsMenu }
                    ToolbarItem(placement: .topBarTrailing) { ImportButton() }
                }
                .navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $editingBatch) {
                    SmartBatch(initial: studio.edit.autoTone ?? AutoTone(),
                               source: studio.clipboard.map(BatchSource.copied) ?? .smart,
                               selection: selected) {
                        selected.removeAll()
                        selecting = false
                    }.modifier(StudioMessages())
                }
                .sheet(isPresented: $batch) {
                    ExportView(items: batchItems, all: studio.projects, store: studio.store)
                }
                .alert(renaming ? "Rename roll" : "New roll", isPresented: $createRoll) {
                    rollNameActions
                }
                .confirmationDialog("Remove the empty roll “\(title)”?", isPresented: $confirmEmptyRoll,
                                    titleVisibility: .visible) {
                    Button("Remove roll", role: .destructive) { studio.removeEmptyRoll() }
                }
                .confirmationDialog("Remove \(selected.count) from this roll?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Remove projects", role: .destructive) {
                        studio.delete(selected)
                        selected.removeAll()
                        selecting = false
                    }
                } message: {
                    Text("This deletes their local copies and edits, including links from collages. Originals in Photos are untouched.")
                }
                .confirmationDialog("Apply copied edits to \(selected.count) items?",
                                     isPresented: Binding(get: { pasteKind != nil }, set: { if !$0 { pasteKind = nil } }),
                                     titleVisibility: .visible) {
                    Button("Apply edits") {
                        studio.paste(selected, exact: pasteKind == true)
                        selected.removeAll()
                        selecting = false
                    }
                } message: { Text("Prior edits stay in Versions. Entire edit includes brush strokes and captions. Each video keeps its timing and audio settings.") }
        }
    }

    private var rollContent: some View {
        VStack(spacing: 0) {
            controls
            if items.isEmpty {
                emptyRoll
            } else {
                projectsGrid
                if selecting { batchActions }
                else if plan {
                    Text("Drag to arrange the feed. Your Photos library stays unchanged.")
                        .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                        .padding(.horizontal, 22).padding(.vertical, 15)
                }
            }
        }
    }

    private var projectsGrid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, project in
                    gridCell(project, index: index)
                }
            }.padding(.horizontal, 3)
        }
    }

    @ViewBuilder private func gridCell(_ project: Project, index: Int) -> some View {
        if plan && !selecting {
            tile(project, index: index)
                .draggable(project.id.uuidString)
                .dropDestination(for: String.self) { values, _ in drop(values, on: project.id) }
                .accessibilityAction(named: "Move earlier") { move(index, -1) }
                .accessibilityAction(named: "Move later") { move(index, 1) }
        } else {
            tile(project, index: index)
        }
    }

    private func drop(_ values: [String], on target: UUID) -> Bool {
        guard let value = values.first, let sourceID = UUID(uuidString: value),
              items.contains(where: { $0.id == sourceID }) else { return false }
        studio.reorganize(sourceID, target)
        return true
    }

    @ViewBuilder private var emptyRoll: some View {
        Spacer()
        ContentUnavailableView {
            Label("Empty roll", systemImage: "square.grid.3x3")
        } description: { Text("Choose photos and videos for this roll.") }
        actions: {
            ImportButton(extended: true)
            Button("Use sample") { studio.addSample() }.frame(minHeight: 44)
        }
        Spacer()
    }

    private var rollsMenu: some View {
        Menu {
            ForEach(studio.library.rolls) { roll in
                Button { selected.removeAll(); selecting = false; studio.pickRoll(roll.id) } label: {
                    if roll.id == studio.library.rolls[studio.library.rollIndex].id {
                        Label(roll.name, systemImage: "checkmark")
                    } else { Text(roll.name) }
                }
            }
            Divider()
            Button("New roll", systemImage: "plus") {
                renaming = false; rollName = ""; createRoll = true
            }
            Button("Rename roll", systemImage: "pencil") {
                renaming = true; rollName = title; createRoll = true
            }
            if items.isEmpty && studio.library.rolls.count > 1 {
                Button("Remove empty roll", systemImage: "trash", role: .destructive) {
                    confirmEmptyRoll = true
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.headline).foregroundStyle(Palette.ink).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
        }.accessibilityLabel("Switch roll").accessibilityIdentifier("roll-menu")
    }

    @ViewBuilder private var rollNameActions: some View {
        TextField("Roll name", text: $rollName)
        Button("Cancel", role: .cancel) { rollName = "" }
        Button(renaming ? "Save" : "Create") {
            if renaming { studio.renameRoll(rollName) } else { studio.addRoll(rollName) }
            selecting = false
            selected.removeAll()
            rollName = ""
        }.disabled(rollName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    private func move(_ index: Int, _ distance: Int) {
        guard items.indices.contains(index), items.indices.contains(index + distance) else { return }
        studio.reorganize(items[index].id, items[index + distance].id)
    }
    private var controls: some View {
        HStack(spacing: 13) {
            if selecting {
                Button(selected.count == items.count ? "Deselect all" : "Select all") {
                    selected = selected.count == items.count ? [] : Set(items.map(\.id))
                }.frame(minHeight: 44)
                Spacer()
                Text("\(selected.count) selected").font(.caption).foregroundStyle(Palette.muted)
            } else {
                TabText("Library", !plan) { plan = false }.accessibilityIdentifier("library-mode")
                TabText("Feed planner", plan) { plan = true }.accessibilityIdentifier("plan-mode")
            }
            Spacer()
            Button(selecting ? "Cancel" : "Select") {
                selecting.toggle()
                selected.removeAll()
            }.frame(minHeight: 44).disabled(items.isEmpty).accessibilityIdentifier("select-items")
        }.font(.subheadline).padding(.horizontal, 15).padding(.bottom, 6)
    }

    private func tile(_ item: Project, index: Int) -> some View {
        let active = selected.contains(item.id)
        return Button {
            if selecting {
                if active { selected.remove(item.id) } else { selected.insert(item.id) }
            } else { studio.pick(item) }
        } label: {
            ProjectTile(item: item)
                .aspectRatio(plan ? 0.8 : 1, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                            .font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(active ? Palette.base : .white, Palette.gold)
                            .background(Color.black.opacity(0.38), in: Circle()).padding(7)
                    }
                }
                .overlay {
                    if (selecting && active) || (!plan && !selecting && item.id == studio.current?.id) {
                        Rectangle().strokeBorder(Palette.gold, lineWidth: 2.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.sample ? "Sample" : (item.isVideo ? "Video" : "Photo")) \(index + 1)")
        .accessibilityIdentifier("project-\(index)")
        .accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu {
            Button("Copy edits", systemImage: "doc.on.doc") {
                studio.clipboard = item.edit
                studio.flash("Edits copied")
            }
            if plan {
                Button("Move earlier", systemImage: "arrow.left") { move(index, -1) }.disabled(index == 0)
                Button("Move later", systemImage: "arrow.right") { move(index, 1) }.disabled(index + 1 >= items.count)
            }
        }
    }

    private var batchActions: some View {
        HStack(spacing: 12) {
            Menu {
                if selected.count == 1 {
                    Button("Copy edits", systemImage: "doc.on.doc") {
                        studio.clipboard = batchItems.first?.edit
                        studio.flash("Edits copied")
                    }
                }
                Button("Auto balance") { applyAuto(false) }
                Button("Recover low light") { applyAuto(true) }
                if studio.clipboard != nil {
                    Button("Paste color and effects") { pasteKind = false }
                    Button("Paste entire edit") { pasteKind = true }
                }
                if !studio.library.recipes.isEmpty {
                    Menu("Saved looks") {
                        ForEach(studio.library.recipes) { recipe in
                            Button(recipe.name) {
                                studio.batchChange(selected) { $0.applyingStyle(recipe.style) }
                                selected.removeAll()
                                selecting = false
                            }
                        }
                    }
                }
                Button("Remove selected", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
            }.accessibilityLabel("Selection options").accessibilityIdentifier("batch-auto")
            Button("Export") { batch = true }.frame(minHeight: 44).accessibilityIdentifier("batch-export")
            Spacer()
            Button { editingBatch = true } label: {
                Text("Batch Edit").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(Palette.base).background(Palette.gold, in: Capsule())
            }.accessibilityIdentifier("roll-batch").disabled(batchItems.contains { $0.isVideo })
                .opacity(batchItems.contains { $0.isVideo } ? 0.45 : 1)
        }.disabled(selected.isEmpty).padding(.horizontal, 17).padding(.vertical, 6)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .overlay(alignment: .top) {
                if batchItems.contains(where: { $0.isVideo }) {
                    Text("Batch Edit is for photos. Use ••• for clips.")
                        .font(.caption).padding(5).background(Palette.base).offset(y: -26)
                }
            }
    }

    private func applyAuto(_ lowLight: Bool) {
        studio.batchAuto(selected, lowLight: lowLight)
        selected.removeAll()
        selecting = false
    }
}

struct ExportView: View {
    private struct SharePayload: Identifiable {
        let id = UUID()
        let files: [URL]
    }
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var studio: Studio
    let items: [Project]
    let all: [Project]
    let store: MediaStore
    @State private var format = PhotoFormat.jpeg
    @State private var photoSize = PhotoSize.full
    @State private var ai: Bool
    @State private var mode = DetailMode.natural
    @State private var intensity = DetailMode.natural.defaultStrength
    @State private var tileProgress = 0.0

    init(items: [Project], all: [Project], store: MediaStore, ai: Bool = false) {
        self.items = items
        self.all = all
        self.store = store
        _ai = State(initialValue: ai)
    }
    @State private var task: Task<Void, Never>?
    @State private var progress = ""
    @State private var failure: String?
    @State private var files: [URL] = []
    @State private var share: SharePayload?
    @State private var folder: URL?
    @State private var saving = false
    private var hasImages: Bool { items.contains { !$0.isVideo } }
    private var hasVideos: Bool { items.contains { $0.isVideo } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 21) {
                    if let first = items.first {
                        ProjectTile(item: first, exportPreview: true).frame(width: 146, height: 156)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(alignment: .bottomTrailing) {
                                if items.count > 1 {
                                    Text("×\(items.count)").font(.caption.bold())
                                        .padding(5).background(.black.opacity(0.72), in: Capsule()).padding(6)
                                }
                            }
                    }
                    if hasImages {
                        Picker("Photo format", selection: $format) {
                            ForEach(PhotoFormat.allCases) { kind in Text(kind.rawValue).tag(kind) }
                        }.pickerStyle(.segmented).disabled(task != nil)
                    }
                    if hasImages {
                        VStack(alignment: .leading, spacing: 9) {
                            Toggle(isOn: $ai) {
                                Label("AI Upscale 2×", systemImage: "sparkles")
                                    .font(.headline)
                            }.tint(Palette.gold).accessibilityIdentifier("ai-toggle")
                            if ai {
                                Picker("AI model", selection: $mode) {
                                    ForEach(DetailMode.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                                }.pickerStyle(.segmented)
                                    .onChange(of: mode) { _, item in intensity = item.defaultStrength }
                                HStack {
                                    Text("Subtle")
                                    Slider(value: $intensity, in: 0.2...1, step: 0.05)
                                        .accessibilityLabel("AI detail").accessibilityIdentifier("ai-detail")
                                    Text("Crisp")
                                }.font(.caption)
                                Text(mode == .natural
                                    ? "Keep fine textures in photos and screenshots. Runs on this iPhone."
                                    : "Clean up compressed photos with Real-ESRGAN. Runs on this iPhone.")
                                    .font(.footnote).foregroundStyle(Palette.muted)
                                Text("Fine details and text may change. Up to 12.5 MP input, 4096 px per side.")
                                    .font(.footnote).foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }.disabled(task != nil)
                    }
                    VStack(spacing: 5) {
                        if hasImages && !ai {
                            Menu {
                                Picker("Longest photo edge", selection: $photoSize) {
                                    ForEach(PhotoSize.allCases, id: \.self) { size in Text(size.rawValue).tag(size) }
                                }
                            } label: {
                                Label("\(photoSize.rawValue) · \(format == .jpeg ? "98% JPEG" : "Lossless PNG")",
                                      systemImage: "arrow.up.left.and.arrow.down.right")
                                    .foregroundStyle(Palette.gold).frame(minHeight: 44)
                            }.accessibilityIdentifier("photo-size").disabled(task != nil)
                        }
                        if hasVideos { Text("MP4 video · Up to 4K") }
                        Text("No watermark. Originals stay unchanged.")
                    }.font(.footnote).foregroundStyle(Palette.muted)
                    if let failure {
                        Text(failure).font(.callout).foregroundStyle(Palette.gold).multilineTextAlignment(.center)
                    }
                    if task == nil {
                        Button { run(saveToPhotos: true) } label: {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 51)
                                .foregroundStyle(Palette.base).background(Palette.gold, in: Capsule())
                        }.accessibilityIdentifier("save-photos")
                        Button { run(saveToPhotos: false) } label: {
                            Label("Share or save to Files", systemImage: "square.and.arrow.up")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 45)
                        }.accessibilityIdentifier("share-files")
                    } else {
                        if ai && tileProgress > 0 { ProgressView(value: tileProgress) }
                        else { ProgressView().padding(.top, 5) }
                        Text(progress).font(.subheadline)
                        Button("Cancel export", role: .cancel) { task?.cancel() }.disabled(saving).frame(minHeight: 44)
                    }
                }.padding(.horizontal, 26).padding(.vertical, 16)
            }
            .background(Palette.base.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
            .navigationTitle(items.count > 1 ? "Export \(items.count) items" : "Export")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(task != nil).accessibilityIdentifier("close-export")
                }
            }
        }
        .presentationDetents(ai ? [.large] : [.fraction(0.76), .large])
        .interactiveDismissDisabled(task != nil)
        .sheet(item: $share, onDismiss: cleanup) { payload in ShareFiles(files: payload.files) }
        .onDisappear { if share == nil { cleanup() } }
    }

    private func cleanup() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
        files = []
    }

    private func run(saveToPhotos: Bool) {
        guard task == nil else { return }
        cleanup()
        failure = nil
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        folder = destination
        task = Task { @MainActor in
            defer { task = nil; saving = false }
            do {
                if saveToPhotos {
                    progress = "Checking Photos access"
                    try await MediaStore.authorizeSaving()
                }
                for (index, project) in items.enumerated() {
                    try Task.checkCancellation()
                    tileProgress = 0
                    let action = ai && !project.isVideo ? "Upscaling" : "Rendering"
                    progress = "\(action) \(index + 1) of \(items.count)"
                    let result = try await store.export(project, all: all, to: destination, format: format,
                                                        index: index + 1, photoSize: photoSize,
                                                        detail: ai ? intensity : nil, mode: mode) { value in
                        Task { @MainActor in tileProgress = value }
                    }
                    files.append(result)
                }
                try Task.checkCancellation()
                if saveToPhotos {
                    saving = true
                    progress = "Saving to Photos"
                    try await MediaStore.addToPhotos(files)
                    cleanup()
                    dismiss()
                    studio.flash("Saved to Photos")
                } else { share = SharePayload(files: files) }
            } catch {
                cleanup()
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}
