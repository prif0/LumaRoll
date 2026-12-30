import SwiftUI
import AVFoundation
import PhotosUI
import Observation

@main
struct LumaRollApp: App {
    @StateObject private var studio: Studio
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-isolated-library") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            _studio = StateObject(wrappedValue: Studio(store: MediaStore(root: root)))
            return
        }
        #endif
        _studio = StateObject(wrappedValue: Studio())
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-share-sheet-test") {
                ShareSheetFixture().environmentObject(studio)
            } else {
                editor
            }
            #else
            editor
            #endif
        }
    }

    private var editor: some View {
            Editor()
                .environmentObject(studio)
                .preferredColorScheme(.dark)
                .tint(Palette.gold)
                .onAppear { studio.load(); studio.checkSharedPhotos() }
                .onReceive(NotificationCenter.default.publisher(for: PhotoInbox.changed)) { _ in studio.checkSharedPhotos() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    studio.checkSharedPhotos()
                }
                .onOpenURL { url in studio.receivePhoto(url) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { studio.checkSharedPhotos() } else {
                        studio.pausePlayback()
                        studio.save()
                    }
                }
    }
}

#if DEBUG
private struct ShareSheetFixture: View {
    @EnvironmentObject private var studio: Studio
    @State private var folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let copying = ProcessInfo.processInfo.arguments.contains("-paste-test")
    private let importing = ProcessInfo.processInfo.arguments.contains("-import-test")
    @State private var saved = false
    @State private var providers: [NSItemProvider] = (0..<2).compactMap { _ in
        guard let file = Bundle.main.url(forResource: "Amalfi", withExtension: "png") else { return nil }
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: "public.png", fileOptions: [], visibility: .all) { send in
            send(file, false, nil)
            return nil
        }
        return provider
    }
    @State private var crops = [
        EditProfile(name: "Square", scope: .crop, source: Edit(crop: Crop(aspect: .square))),
        EditProfile(name: "Framed", scope: .crop, source: Edit(crop: Crop(content: CGRect(x: 0, y: 0.24, width: 1, height: 0.52))))
    ]
    var body: some View {
        if saved && (importing || copying) {
            Editor().preferredColorScheme(.dark).tint(Palette.gold)
                .onAppear {
                    studio.load()
                    if copying { studio.transfer = PhotoTransfer.pending() }
                    else { studio.checkDeliveries(in: folder) }
                }
        } else if saved { Text("Batch saved").accessibilityIdentifier("share-finished") }
        else {
            PhotoShareSheet(providers: providers, profiles: crops, inbox: importing ? folder : nil) { success in
                if importing {
                    var next = studio.library
                    next.profiles = crops
                    studio.commit(next)
                }
                saved = success
            }
        }
    }
}
#endif

enum WorkspaceTheme: String, CaseIterable {
    case classic = "Original dark", black = "Deep black", charcoal = "Light charcoal"

    var base: Color {
        switch self {
        case .classic: return Color(red: 0.065, green: 0.062, blue: 0.059)
        case .black: return .black
        case .charcoal: return Color(red: 0.155, green: 0.16, blue: 0.17)
        }
    }
    var surface: Color {
        switch self {
        case .classic: return Color(red: 0.112, green: 0.106, blue: 0.099)
        case .black: return Color(white: 0.052)
        case .charcoal: return Color(red: 0.212, green: 0.217, blue: 0.23)
        }
    }
    var tile: Color {
        switch self {
        case .classic: return Color(red: 0.18, green: 0.17, blue: 0.16)
        case .black: return Color(white: 0.123)
        case .charcoal: return Color(red: 0.275, green: 0.28, blue: 0.298)
        }
    }
    var muted: Color {
        self == .charcoal ? Color(white: 0.854) : Color(red: 0.748, green: 0.726, blue: 0.69)
    }
}

@Observable final class AppearanceSettings {
    static let shared = AppearanceSettings()
    var theme: WorkspaceTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "workspaceTheme") }
    }
    init() {
        theme = WorkspaceTheme(rawValue: UserDefaults.standard.string(forKey: "workspaceTheme") ?? "") ?? .classic
    }
}

enum Palette {
    static var base: Color { AppearanceSettings.shared.theme.base }
    static var surface: Color { AppearanceSettings.shared.theme.surface }
    static var tile: Color { AppearanceSettings.shared.theme.tile }
    static var muted: Color { AppearanceSettings.shared.theme.muted }
    static let gold = Color(red: 1.0, green: 0.845, blue: 0.48)
    static let ink = Color(red: 0.995, green: 0.975, blue: 0.923)
}

struct ControlGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(Palette.tile, in: Capsule())
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.thinMaterial, in: Capsule())
        }
    }
}

struct IconButton: View {
    let title: String
    let icon: String
    var selected = false
    var action: () -> Void
    init(_ title: String, _ icon: String, selected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.selected = selected
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium))
                .foregroundStyle(selected ? Palette.gold : Palette.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

struct ImportButton: View {
    @EnvironmentObject var studio: Studio
    @State private var selection: [PhotosPickerItem] = []
    var extended = false
    var photosOnly = false
    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: 50, selectionBehavior: .ordered,
                     matching: photosOnly ? .images : .any(of: [.images, .videos]), preferredItemEncoding: .current) {
            if extended {
                Label("Import from Photos", systemImage: "plus")
                    .font(.headline).foregroundStyle(Palette.base)
                    .padding(.horizontal, 22).frame(minHeight: 48).background(Palette.gold, in: Capsule())
            } else {
                Image(systemName: "plus").font(.system(size: 22, weight: .regular)).foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
        }
        .accessibilityLabel(photosOnly ? "Add photos to this batch" : "Import photos or videos")
        .accessibilityIdentifier("import")
        .disabled(studio.locked || studio.importMessage != nil)
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            studio.beginImport(items, keepRollOpen: photosOnly)
            selection = []
        }
    }
}

struct StudioMessages: ViewModifier {
    @EnvironmentObject var studio: Studio
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let notice = studio.notice {
                    Text(notice).font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.black).padding(.horizontal, 20).padding(.vertical, 12)
                        .background(Palette.gold, in: Capsule()).padding(.top, 60)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if let label = studio.importMessage {
                    ZStack {
                        Color.black.opacity(0.68).ignoresSafeArea()
                        VStack(spacing: 14) {
                            ProgressView()
                            Text(label).font(.headline)
                            Button("Cancel", role: .cancel) { studio.cancelImport() }.frame(minHeight: 44)
                        }
                    }.accessibilityAddTraits(.isModal)
                }
            }
            .alert("LumaRoll", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
                Button("OK", role: .cancel) { studio.error = nil }
            } message: { Text(studio.error ?? "") }
    }
}

struct Editor: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var panel: Panel = .looks
    @State private var showingOriginal = false
    @State private var reset = false
    @State private var savingLook = false
    @State private var lookTitle = ""
    @State private var showText = false
    @State private var showDesign = false
    @State private var showClips = false
    @State private var review: ReviewPage?
    @State private var painting = false
    @State private var pro: Project?
    @State private var shareHelp = false
    @State private var smart = false
    @State private var smartBatch = false
    @State private var sidebar = false
    @State private var sharedSelection = Set<UUID>()
    @State private var upscale = false
    @State private var profiles = false
    @State private var batchSource: BatchSource = .smart

    var body: some View {
        GeometryReader { geometry in
            let short = geometry.size.height < 675
            VStack(spacing: 0) {
                header
                if studio.transfer != nil && studio.receivedIDs.isEmpty {
                    TransferBar()
                }
                if studio.current != nil {
                    PreviewCanvas(panel: panel, showingOriginal: $showingOriginal)
                        .padding(.horizontal, short ? 8 : 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    actions
                    if smart {
                        SmartPanel {
                            studio.pausePlayback()
                            sharedSelection = []
                            batchSource = studio.clipboard.map(BatchSource.copied) ?? .smart
                            smartBatch = true
                        }
                            .disabled(!studio.editable)
                    } else {
                        VStack(spacing: 0) {
                            switch panel {
                            case .looks: LooksPanel(saving: $savingLook, short: short)
                            case .adjust: DialsPanel(effects: false, short: short)
                            case .texture: DialsPanel(effects: true, short: short)
                            case .color: ColorPanel()
                            case .crop: CropPanel()
                            case .design: DesignPanel(editText: $showText, customize: $showDesign)
                            case .pro: EmptyView()
                            case .motion: MotionPanel(showClips: $showClips)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: short ? 182 : (type.isAccessibilitySize ? 226 : 195))
                        .background(Palette.surface)
                        .disabled(!studio.editable)
                        Divider().overlay(Color.white.opacity(0.10))
                        panelStrip
                    }
                } else {
                    empty
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.base.ignoresSafeArea())
        .accessibilityHidden(sidebar || !studio.receivedIDs.isEmpty)
        .allowsHitTesting(!sidebar && studio.receivedIDs.isEmpty)
        .overlay { workspaceOverlay }
        .onChange(of: studio.receivedIDs) { _, ids in if !ids.isEmpty { closeDrawer() } }
        .onChange(of: panel) { _, _ in studio.picker = nil }
        .onChange(of: studio.picker) { _, tool in if tool != nil { showingOriginal = false } }
        .onChange(of: showingOriginal) { _, value in if value { studio.picker = nil } }
        .onChange(of: studio.current?.id) { _, _ in
            showingOriginal = false
            panel = .looks
        }
        .onChange(of: studio.edit) { _, _ in showingOriginal = false }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) {
            studio.playbackEnded($0, failed: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) {
            studio.playbackEnded($0, failed: true)
        }
        .sheet(isPresented: $shareHelp) { ShareHelp().environmentObject(studio) }
        .sheet(isPresented: $studio.showRoll) {
            RollView().modifier(StudioMessages())
        }
        .sheet(isPresented: $smartBatch) { [batchSource, sharedSelection] in
            SmartBatch(initial: studio.edit.autoTone ?? AutoTone(), source: batchSource, selection: sharedSelection).modifier(StudioMessages())
        }
        .sheet(isPresented: $profiles) {
            ProfileShelf(scope: .full).modifier(StudioMessages())
        }
        .sheet(isPresented: $studio.showExport, onDismiss: { upscale = false }) { [upscale] in
            ExportView(items: studio.exportList, all: studio.projects, store: studio.store, ai: upscale)
        }
        .sheet(isPresented: $showText) { CaptionView(design: studio.edit.design) }
        .sheet(isPresented: $showDesign) { DesignOptions() }
        .sheet(isPresented: $showClips) { TrimView() }
        .fullScreenCover(item: $pro) { item in
            ProWorkspace(project: item)
        }
        .fullScreenCover(isPresented: $painting) {
            BrushWorkspace(existing: studio.edit.strokes ?? [])
        }
        .sheet(item: $review) { page in
            if page == .compare { SplitReview() }
            else if page == .detail { DetailReview() }
            else if page == .saved { SavedLooks().modifier(StudioMessages()) }
            else if page == .match { MatchPhoto() }
            else { VersionList().modifier(StudioMessages()) }
        }
        .alert("Save look", isPresented: $savingLook) {
            TextField("Look name", text: $lookTitle)
            Button("Cancel", role: .cancel) { lookTitle = "" }
            Button("Save") { studio.addRecipe(lookTitle); lookTitle = "" }
                .disabled(lookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { Text("Save color, adjustments and effects for other projects.") }
        .confirmationDialog("Reset all edits?", isPresented: $reset, titleVisibility: .visible) {
            Button("Reset edits", role: .destructive) { studio.set(Edit()) }
        } message: { Text("Your original is safe. You can undo this change.") }
        .modifier(StudioMessages())
    }

    private func closeDrawer() {
        withAnimation(reducedMotion ? nil : .easeOut(duration: 0.2)) { sidebar = false }
    }

    private func navigate(_ item: WorkspaceDrawer.Destination) {
        closeDrawer()
        switch item {
        case .editor: changeMode(false)
        case .smart: changeMode(true)
        case .batch:
            sharedSelection = []
            batchSource = studio.clipboard.map(BatchSource.copied) ?? (smart ? .smart : .current(studio.edit))
            smartBatch = true
        case .profiles: profiles = true
        case .design: changeMode(false); panel = .design
        case .share: shareHelp = true
        case .upscale:
            if let project = studio.current { upscale = true; studio.export([project]) }
        }
    }

    private var workspaceMenu: some View {
        IconButton("Workspace menu", "line.3.horizontal") {
            studio.pausePlayback()
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.22)) { sidebar = true }
        }.modifier(ControlGlass()).accessibilityIdentifier("workspace-menu")
    }

    @ViewBuilder private var workspaceOverlay: some View {
        if sidebar {
            Color.black.opacity(0.52).ignoresSafeArea().onTapGesture { closeDrawer() }
                .accessibilityHidden(true).transition(.opacity)
            GeometryReader { bounds in
                WorkspaceDrawer(smart: smart, editable: studio.editable, photo: !studio.hasVideo,
                                close: closeDrawer, open: navigate)
                    .frame(width: min(352, bounds.size.width * 0.86), height: bounds.size.height)
            }.transition(reducedMotion ? .opacity : .move(edge: .leading))
        } else if !studio.receivedIDs.isEmpty {
            ReceivedMenu { action in
                let ids = studio.receivedIDs
                studio.receivedIDs = []
                switch action {
                case .pro:
                    changeMode(false)
                    pro = studio.current
                case .edit: changeMode(false)
                case .smart: changeMode(true)
                case .batch(let source):
                    sharedSelection = ids
                    batchSource = source
                    smartBatch = true
                case .upscale:
                    let photos = studio.library.projects.filter { ids.contains($0.id) }
                    if !photos.isEmpty { upscale = true; studio.export(photos) }
                case .close: break
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            workspaceMenu
            IconButton("Project library", "square.grid.2x2") {
                studio.pausePlayback()
                studio.showRoll = true
            }.accessibilityIdentifier("library").keyboardShortcut("l")
            ImportButton()
            Spacer(minLength: 2)
            Text(smart ? "Smart" : "LumaRoll").font(.system(.title2, design: .serif, weight: .semibold).italic())
                .tracking(-0.65).lineLimit(1).minimumScaleFactor(0.68)
                .foregroundStyle(smart ? Palette.gold : Palette.ink).frame(minHeight: 44)
            Spacer(minLength: 4)
            Button {
                if let project = studio.current { studio.export([project]) }
            } label: {
                HStack(spacing: 5) {
                    Text("Export").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold))
                }
                .padding(.horizontal, 10).frame(height: 44)
                .foregroundStyle(Palette.base)
                .background(Palette.gold, in: Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("export").keyboardShortcut("e")
            .disabled(!studio.editable)
        }.padding(.leading, 6).padding(.trailing, 10)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(height: 55)
    }

    private func changeMode(_ enabled: Bool) {
        studio.picker = nil
        showingOriginal = false
        panel = .looks
        smart = enabled
    }

    private var actions: some View {
        HStack(spacing: 0) {
            IconButton("Undo", "arrow.uturn.backward") { studio.undo() }
                .disabled(!studio.history.canUndo).opacity(studio.history.canUndo ? 1 : 0.34)
                .keyboardShortcut("z").accessibilityIdentifier("undo")
            IconButton("Redo", "arrow.uturn.forward") { studio.redo() }
                .disabled(!studio.history.canRedo).opacity(studio.history.canRedo ? 1 : 0.34)
                .keyboardShortcut("z", modifiers: [.command, .shift]).accessibilityIdentifier("redo")
            Spacer(minLength: 2)
            if studio.hasVideo {
                Text("\(clock(studio.playhead)) / \(clock(studio.duration))")
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("playback-time")
            } else {
                Text(studio.current?.sample == true ? "AMALFI   /   SAMPLE" : "PHOTO   /   \(studio.current?.name ?? "")")
                    .font(.system(.caption2, design: .monospaced, weight: .medium))
                    .tracking(1.25).foregroundStyle(Palette.muted).lineLimit(1).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 2)
            IconButton(showingOriginal ? "Show edited" : "Show original", "rectangle.split.2x1", selected: showingOriginal) {
                studio.pausePlayback()
                showingOriginal.toggle()
            }.accessibilityIdentifier("compare")
            Menu {
                if !studio.hasVideo {
                    Button("Brush", systemImage: "paintbrush.pointed") {
                        studio.picker = nil
                        painting = true
                    }
                }
                Button("Split view", systemImage: "rectangle.split.2x1") {
                    studio.pausePlayback()
                    review = .compare
                }
                Button("Versions", systemImage: "clock.arrow.circlepath") {
                    studio.pausePlayback()
                    review = .versions
                }
                Button("Inspect detail", systemImage: "magnifyingglass") {
                    studio.pausePlayback()
                    review = .detail
                }
                Divider()
                Button("Save look", systemImage: "bookmark") { savingLook = true }
                Button("My looks", systemImage: "books.vertical") {
                    studio.pausePlayback()
                    review = .saved
                }
                Button("Match photo", systemImage: "photo.on.rectangle") {
                    studio.pausePlayback()
                    review = .match
                }
                Button("Copy edits", systemImage: "doc.on.doc") { studio.clipboard = studio.edit; studio.flash("Edits copied") }
                if let copy = studio.clipboard {
                    Button("Paste color and effects", systemImage: "paintbrush") { studio.set(studio.edit.applyingStyle(copy)) }
                    Button("Paste all visual edits", systemImage: "doc.on.clipboard") {
                        if let id = studio.current?.id { studio.paste([id], exact: true) }
                    }
                }
                Divider()
                Button("Reset edits", systemImage: "arrow.counterclockwise", role: .destructive) { reset = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("More edits").accessibilityIdentifier("more")
        }
        .padding(.horizontal, 8).frame(height: 48)
        .disabled(!studio.editable)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var panelStrip: some View {
        let choices = Panel.allCases.filter { $0 != .design && ($0 != .motion || studio.hasVideo) && ($0 != .pro || !studio.hasVideo) }
        return GeometryReader { g in
            let slot = max(48, (g.size.width - 10) / CGFloat(choices.count))
            ScrollViewReader { scroller in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(choices) { tool in
                            let selected = panel == tool
                            Button {
                                showingOriginal = false
                                if tool == .pro {
                                    studio.picker = nil
                                    pro = studio.current
                                    return
                                }
                                withAnimation(reducedMotion ? nil : .easeOut(duration: 0.18)) {
                                    panel = tool
                                    scroller.scrollTo(tool, anchor: .center)
                                }
                            } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: tool.icon).font(.system(size: 20, weight: selected ? .semibold : .regular))
                                        .frame(height: 23)
                                    Text(tool.rawValue).font(.caption2.weight(selected ? .bold : .medium))
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(selected || tool == .pro ? Palette.gold : Palette.muted)
                                .frame(width: slot, height: 60)
                                .overlay(alignment: .top) {
                                    if selected { Capsule().fill(Palette.gold).frame(width: 20, height: 2) }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("tool-\(tool.rawValue)")
                            .id(tool)
                        }
                    }.padding(.horizontal, 5)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height: 62)
        .background(Palette.surface.ignoresSafeArea(edges: .bottom))
    }

    private var empty: some View {
        VStack(spacing: 24) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 50)).foregroundStyle(Palette.gold)
            Text("Start a new edit").font(.system(.largeTitle, design: .serif))
            ImportButton(extended: true)
            Button("Photos & Shortcuts") { shareHelp = true }.foregroundStyle(Palette.gold)
            Button("Try the sample photo") { studio.addSample() }.frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func clock(_ seconds: Double) -> String {
    let time = max(0, Int(seconds.isFinite ? seconds : 0))
    return String(format: "%d:%02d", time / 60, time % 60)
}

struct PreviewCanvas: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let panel: Panel
    @Binding var showingOriginal: Bool
    @GestureState private var pressing = false
    @State private var anchor: Crop?
    private var compare: Bool { showingOriginal || pressing }

    var body: some View {
        GeometryReader { metrics in
            ZStack {
                if let player = studio.player {
                    PlayerSurface(player: player)
                } else if let image = compare ? studio.original : studio.preview {
                    Image(decorative: image, scale: 1)
                        .resizable().scaledToFit()
                        .overlay {
                            if studio.showGraduation && !compare {
                                GraduationGuide(edit: studio.controls)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(compare ? "Original preview" : "Edited preview")
                        .accessibilityIdentifier("canvas")
                        .accessibilityElement(children: .ignore)
                        .contentShape(CanvasHitArea(hasPlayer: studio.hasVideo), eoFill: true)
                        .gesture(compareGesture, including: panel != .crop ? .all : .none)
                        .gesture(moveGesture(metrics.size), including: panel == .crop ? .all : .none)
                        .simultaneousGesture(zoomGesture, including: panel == .crop ? .all : .none)
                } else if studio.loading {
                    ProgressView()
                } else {
                    Button("Retry loading") { studio.load() }.buttonStyle(.bordered)
                }
                if let tool = studio.picker, let image = studio.preview, studio.player == nil, !compare {
                    PointPickerLayer(tool: tool, image: image, size: metrics.size)
                }
                if compare {
                    Text("Original").font(.caption.weight(.semibold))
                        .padding(.vertical, 7).padding(.horizontal, 13).background(.black.opacity(0.8), in: Capsule())
                        .padding(12).frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
                        .accessibilityIdentifier("original-badge")
                }
                if studio.hasVideo && !showingOriginal {
                    VStack {
                        Spacer()
                        HStack {
                            Button { studio.togglePlayback() } label: {
                                ZStack {
                                    Circle().fill(Color.clear)
                                    if studio.preparing { ProgressView() }
                                    else {
                                        Image(systemName: studio.player == nil ? "play.fill" : "pause.fill")
                                            .font(.system(size: 17, weight: .semibold))
                                    }
                                }
                                .frame(width: 46, height: 46)
                                .foregroundStyle(.white)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .modifier(PlaybackMaterial(opaque: opaque))
                            .accessibilityLabel(studio.preparing ? "Cancel playback" :
                                (studio.player == nil ? "Play clip" : "Pause clip"))
                            .accessibilityIdentifier("play")
                            .disabled(!studio.editable)
                            .keyboardShortcut(.space, modifiers: [])
                            Spacer()
                        }.padding(12)
                    }.zIndex(2)
                }
            }.frame(width: metrics.size.width, height: metrics.size.height).clipped()
        }
    }
    private var compareGesture: some Gesture {
        DragGesture(minimumDistance: 0).updating($pressing) { _, state, _ in state = true }
    }
    private func moveGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3).onChanged { value in
            if anchor == nil { anchor = studio.edit.crop; studio.startChange() }
            guard let anchor else { return }
            let dx = value.translation.width / max(1, size.width) * 2.6
            let dy = value.translation.height / max(1, size.height) * 2.6
            studio.change {
                $0.crop.x = max(-1, min(1, anchor.x - dx))
                $0.crop.y = max(-1, min(1, anchor.y - dy))
            }
        }.onEnded { _ in anchor = nil; studio.finishChange() }
    }
    private var zoomGesture: some Gesture {
        MagnificationGesture().onChanged { value in
            if anchor == nil { anchor = studio.edit.crop; studio.startChange() }
            guard let anchor else { return }
            studio.change { $0.crop.zoom = min(5, max(1, anchor.zoom * value)) }
        }.onEnded { _ in anchor = nil; studio.finishChange() }
    }
}

// The transport owns its entire 46-point button plus the outer padding.
// An even-odd hit shape keeps both comparison and cropping away from it.
private struct CanvasHitArea: Shape {
    let hasPlayer: Bool
    func path(in rect: CGRect) -> Path {
        var area = Path(rect)
        if hasPlayer {
            area.addRect(CGRect(x: rect.minX, y: rect.maxY - 70, width: 70, height: 70))
        }
        return area
    }
}

private struct PlaybackMaterial: ViewModifier {
    let opaque: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !opaque {
            content.glassEffect(.regular.tint(.black.opacity(0.35)).interactive(), in: Circle())
        } else {
            content.background(.black.opacity(opaque ? 1 : 0.65), in: Circle())
        }
    }
}
