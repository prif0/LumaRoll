import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation

actor PreviewEngine {
    static let shared = PreviewEngine()
    private let sources: NSCache<NSURL, CIImage> = {
        let cache = NSCache<NSURL, CIImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 40
        return cache
    }()
    func preview(_ source: CIImage, project: Project, store: MediaStore, projects: [Project], time: Double,
                 interactive: Bool = false) throws -> CGImage {
        try Task.checkCancellation()
        let extras = try store.companions(for: project, in: projects, side: interactive ? 720 : 1280)
        let longest = max(source.extent.width, source.extent.height)
        let input: CIImage
        if interactive && longest > 768 {
            let s = 768 / longest
            input = source.sized(CGSize(width: round(source.extent.width * s), height: round(source.extent.height * s)))
        } else {
            input = source
        }
        let plan = RenderPlan(edit: project.edit, input: input.extent.size, date: project.created,
                              companions: extras, meter: project.meter, maskID: project.id)
        try Task.checkCancellation()
        return try Images.bitmap(plan.render(input, time: time))
    }
    func swatch(_ source: CIImage, edit: Edit, meter: PhotoMeter?) throws -> CGImage {
        try Task.checkCancellation()
        let tile = source.fill(CGRect(x: 0, y: 0, width: 148, height: 174))
        let plan = RenderPlan(edit: edit, input: tile.extent.size, meter: meter)
        return try Images.bitmap(plan.render(tile))
    }
    func thumbnail(_ project: Project, store: MediaStore, projects: [Project]) async throws -> CGImage {
        try Task.checkCancellation()
        guard !project.isVideo else { return try await store.thumbnail(project, all: projects) }
        // Source files are immutable. Reuse their decoded pixels across profile
        // changes and Before/After, without caching a stale rendered edit.
        let url = (try store.url(project)) as NSURL
        let input: CIImage
        if let hit = sources.object(forKey: url) {
            input = hit
        } else {
            input = try Images.load(url as URL, maxSide: 430)
            sources.setObject(input, forKey: url, cost: Int(input.extent.width * input.extent.height) * 4)
        }
        try Task.checkCancellation()
        return try await store.thumbnail(project, all: projects, decoded: input)
    }
    func bitmap(_ input: CIImage) throws -> CGImage { try Images.bitmap(input) }
}

@MainActor
final class Studio: ObservableObject {
    @Published private(set) var library: Library
    @Published private(set) var history = Timeline()
    @Published private(set) var source: CIImage?
    @Published private(set) var original: CGImage?
    @Published private(set) var preview: CGImage?
    @Published private(set) var player: AVPlayer?
    @Published private(set) var preparing = false
    @Published private(set) var loading = false
    @Published private(set) var duration = 0.0
    @Published private(set) var playhead = 0.0
    @Published private(set) var importMessage: String?
    @Published private(set) var locked = false
    @Published var error: String?
    @Published var notice: String?
    @Published var clipboard: Edit?
    @Published var picker: ImagePickerTool?
    @Published var selectedChannel = Channel.red
    @Published var showGraduation = false
    @Published var showRoll = false
    @Published var exportList: [Project] = []
    @Published var showExport = false
    let store: MediaStore
    private var startEdit: Edit?
    private var sourceTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var renderVersion: UInt64 = 0
    private var saveTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var playTask: Task<Void, Never>?
    private var importTask: Task<Void, Never>?
    private var observer: Any?
    private var dirty = false
    private var incoming: [(PickedMedia,URL?,UUID?)] = []
    @Published var transfer: Int?
    @Published var receivedIDs = Set<UUID>()
    private var deliveries = [URL]()
    private var draining = false
    private var staging = Set<URL>()

    init(store: MediaStore = MediaStore()) {
        self.store = store
        do {
            library = try store.read()
            syncShareProfiles()
        } catch {
            library = Library()
            locked = true
            self.error = StudioError.invalidLibrary.localizedDescription
        }
    }

    private func syncShareProfiles() {
        guard store.root == MediaStore().root, let group = ShareProfiles.group else { return }
        do { try ShareProfiles.write(library.profiles ?? [], to: group) }
        catch {
            try? FileManager.default.removeItem(at: group.appendingPathComponent("ShareProfiles.json"))
            notice = "Profile sync unavailable. Use Copy crop for Photos."
        }
    }

    var current: Project? { library.current }
    var edit: Edit { current?.edit ?? Edit() }
    var controls: Edit { edit.resolved(using: current?.meter) }
    var hasVideo: Bool { current?.isVideo == true }
    var projects: [Project] { library.allProjects }
    var editable: Bool { !locked && current != nil && !loading && source != nil }

    func load() {
        picker = nil
        selectedChannel = .red
        stopPlayback()
        sourceTask?.cancel()
        renderTask?.cancel()
        renderTask = nil
        source = nil
        original = nil
        preview = nil
        duration = 0
        playhead = 0
        history = Timeline()
        startEdit = nil
        loading = false
        guard let project = current else { return }
        loading = true
        sourceTask = Task {
            do {
                let seconds = project.isVideo ? try await MovieInfo.read(store.url(project)).seconds : 0
                let position = seconds * project.edit.motion.start
                let frame = try await store.still(project, side: 1536, second: position)
                let meter = try await store.meter(for: project)
                let bitmap = try await PreviewEngine.shared.bitmap(frame)
                try Task.checkCancellation()
                guard current?.id == project.id,
                      let index = library.projects.firstIndex(where: { $0.id == project.id }) else { return }
                library.projects[index].meter = meter
                duration = seconds
                playhead = position
                source = frame
                original = bitmap
                preview = bitmap
                loading = false
                render()
            } catch {
                if !Task.isCancelled { loading = false; self.error = error.localizedDescription }
            }
        }
    }

    func render() {
        // Complete the in-flight frame while coalescing newer slider values. Cancelling
        // every frame during fast gestures would starve the preview on slower phones.
        renderVersion &+= 1
        guard renderTask == nil else { return }
        renderTask = Task {
            defer { if !Task.isCancelled { renderTask = nil } }
            while !Task.isCancelled, let project = current, let source {
                let version = renderVersion
                do {
                    let result = try await PreviewEngine.shared.preview(source, project: project, store: store,
                                                                       projects: projects, time: playhead,
                                                                       interactive: startEdit != nil)
                    try Task.checkCancellation()
                    if current?.id == project.id { preview = result }
                } catch {
                    if !Task.isCancelled && version == renderVersion { self.error = error.localizedDescription }
                }
                if version == renderVersion { return }
            }
        }
    }

    func seek(_ seconds: Double) {
        guard let project = current, project.isVideo, duration > 0 else { return }
        stopPlayback()
        let start = edit.motion.start * duration
        let end = min(edit.motion.end * duration, max(0, duration - 0.05))
        playhead = max(start, min(seconds, end))
        let point = playhead
        sourceTask?.cancel()
        sourceTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(55))
                let frame = try await store.still(project, side: 1536, second: point)
                let bitmap = try await PreviewEngine.shared.bitmap(frame)
                try Task.checkCancellation()
                source = frame
                original = bitmap
                render()
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func togglePlayback() {
        picker = nil
        if player != nil || preparing {
            pausePlayback()
            return
        }
        guard let item = current, item.isVideo else { return }
        preparing = true
        let all = projects, store = self.store
        playTask = Task {
            do {
                let extras = try store.companions(for: item, in: all, side: 1280)
                let movie = try await Movie.build(url: store.url(item), project: item, companions: extras, preview: true)
                try Task.checkCancellation()
                let instance = AVPlayer(playerItem: movie.playerItem())
                let motion = item.edit.motion
                let offset = (playhead - duration * motion.start) / motion.speed
                if offset > 0 && offset < movie.duration.seconds - 0.1 {
                    await instance.seek(to: CMTime(seconds: offset, preferredTimescale: 600),
                                        toleranceBefore: .zero, toleranceAfter: .zero)
                }
                try Task.checkCancellation()
                observer = instance.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10),
                                                             queue: .main) { [weak self] point in
                    Task { @MainActor [weak self] in
                        guard let self, self.player != nil, point.seconds.isFinite else { return }
                        self.playhead = self.duration * motion.start + point.seconds * motion.speed
                    }
                }
                player = instance
                preparing = false
                instance.play()
            } catch {
                if !Task.isCancelled { preparing = false; self.error = error.localizedDescription }
            }
        }
    }

    func pausePlayback() {
        let wasPlaying = player != nil
        let position = playhead
        stopPlayback()
        if wasPlaying { seek(position) }
    }

    private func stopPlayback() {
        playTask?.cancel()
        preparing = false
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player?.pause()
        player = nil
    }

    func playbackEnded(_ notification: Notification, failed: Bool) {
        guard let item = notification.object as? AVPlayerItem, item === player?.currentItem else { return }
        stopPlayback()
        seek(edit.motion.start * duration)
        if failed { error = item.error?.localizedDescription ?? StudioError.badMovie.localizedDescription }
    }

    func startChange() {
        if startEdit == nil { startEdit = edit }
    }
    func finishChange() {
        if let startEdit { history.record(startEdit, edit) }
        startEdit = nil
        render()
        save()
    }
    func set(_ next: Edit) {
        guard editable, next != edit else { return }
        if startEdit == nil { history.record(edit, next) }
        apply(next)
    }
    func change(_ mutate: (inout Edit) -> Void) {
        var e = edit
        mutate(&e)
        set(e)
    }
    private func apply(_ next: Edit) {
        guard let id = current?.id, let index = library.projects.firstIndex(where: { $0.id == id }) else { return }
        let wasPlaying = player != nil
        stopPlayback()
        let oldMotion = edit.motion
        library.projects[index].edit = next
        dirty = true
        if hasVideo && oldMotion.start != next.motion.start { seek(next.motion.start * duration) }
        else if hasVideo && oldMotion.end != next.motion.end { seek(max(0, next.motion.end * duration - 0.08)) }
        else if wasPlaying { seek(playhead) }
        else { render() }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            if !Task.isCancelled { save() }
        }
    }
    func undo() {
        let previous = edit
        let next = history.undo(previous)
        apply(next)
    }
    func redo() {
        let previous = edit
        let next = history.redo(previous)
        apply(next)
    }

    func save() {
        guard !locked, dirty else { return }
        do { try store.write(library); dirty = false }
        catch { self.error = "Couldn’t save this edit. \(error.localizedDescription)" }
    }

    @discardableResult
    func commit(_ next: Library) -> Bool {
        guard !locked else { return false }
        do {
            try store.write(next)
            let sync = next.profiles != library.profiles
            library = next
            if sync { syncShareProfiles() }
            dirty = false
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func favorite(_ name: String) -> Bool { library.favorites?.contains(name) == true }

    func toggleFavorite() {
        let name = edit.look
        guard Look.all.contains(where: { $0.name == name }) else { return }
        var next = library
        var favorites = next.favorites ?? []
        let removing = favorites.contains(name)
        if removing { favorites.remove(name) } else { favorites.insert(name) }
        next.favorites = favorites
        if commit(next) {
            flash(removing ? "Removed from Favorites" : "Added to Favorites")
        }
    }

    func pick(_ project: Project) {
        var next = library
        next.activeProject = project.id
        if commit(next) {
            showRoll = false
            load()
        }
    }
    func pickRoll(_ id: UUID) {
        var next = library
        next.activeRoll = id
        next.activeProject = next.projects.first?.id
        if commit(next) { load() }
    }
    func addRoll(_ name: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var next = library
        let roll = Roll(name: String(title.prefix(45)))
        next.rolls.append(roll)
        next.activeRoll = roll.id
        next.activeProject = nil
        if commit(next) { load() }
    }
    func renameRoll(_ name: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var next = library
        let i = next.rollIndex
        next.rolls[i].name = String(title.prefix(45))
        commit(next)
    }
    func removeEmptyRoll() {
        guard library.rolls.count > 1, library.projects.isEmpty else { return }
        var next = library
        let index = next.rollIndex
        next.rolls.remove(at: index)
        next.activeRoll = next.rolls[max(0, index - 1)].id
        next.activeProject = next.projects.first?.id
        if commit(next) { load() }
    }
    func reorganize(_ id: UUID, _ destination: UUID) {
        var next = library
        next.activeProject = current?.id
        next.reorder(id, before: destination)
        commit(next)
    }
    func delete(_ ids: Set<UUID>) {
        var next = library
        let previous = current?.id
        let removed = next.projects.filter { ids.contains($0.id) }
        next.projects.removeAll { ids.contains($0.id) }
        for i in next.rolls.indices {
            for j in next.rolls[i].projects.indices {
                var design = next.rolls[i].projects[j].edit.design
                if let id = design.extraID, ids.contains(id) { design.extraID = nil }
                if let id = design.thirdID, ids.contains(id) { design.thirdID = nil }
                if let id = design.fourthID, ids.contains(id) { design.fourthID = nil }
                next.rolls[i].projects[j].edit.design = design
            }
        }
        if let previous, ids.contains(previous) { next.activeProject = next.projects.first?.id }
        guard commit(next) else { return }
        for project in removed {
            do { try store.remove(project) }
            catch { self.error = "The project was removed but a local file could not be deleted." }
        }
        load()
    }

    func addSample() {
        var next = library
        let project = Project(file: "Amalfi.png")
        next.projects.insert(project, at: 0)
        next.activeProject = project.id
        if commit(next) { showRoll = false; load() }
    }
    func addRecipe(_ name: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var next = library
        next.recipes.append(Recipe(name: String(title.prefix(30)), style: Edit().applyingStyle(edit)))
        if commit(next) { flash("Saved to Looks") }
    }
    func removeRecipe(_ id: UUID) {
        var next = library
        next.recipes.removeAll { $0.id == id }
        if next.importRecipeID == id { next.importRecipeID = nil }
        commit(next)
    }
    func setImportRecipe(_ id: UUID?) {
        var next = library
        guard id == nil || next.recipes.contains(where: { $0.id == id }) else { return }
        next.importRecipeID = id
        commit(next)
    }
    func renameRecipe(_ id: UUID, _ name: String) {
        var next = library
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = next.recipes.firstIndex(where: { $0.id == id }) else { return }
        next.recipes[i].name = String(title.prefix(30))
        commit(next)
    }
    func acceptRecipe(_ code: String) -> Bool {
        guard let recipe = LookCode.decode(code) else { return false }
        var next = library
        next.recipes.insert(recipe, at: 0)
        return commit(next)
    }
    func saveVersion() {
        guard let project = current, let i = library.projects.firstIndex(where: { $0.id == project.id }) else { return }
        var next = library
        next.projects[i].bookmarkEdit()
        if commit(next) { flash("Saved in Versions") }
    }

    func removeVersion(_ version: UUID) {
        guard let id = current?.id, let i = library.projects.firstIndex(where: { $0.id == id }) else { return }
        var next = library
        next.projects[i].versions?.removeAll { $0.id == version }
        commit(next)
    }

    func batchAuto(_ ids: Set<UUID>, lowLight: Bool) {
        batchChange(ids) { edit in
            var adjusted = edit
            var tone = edit.autoTone ?? AutoTone()
            if tone.manual == nil { tone.manual = AutoTone.Manual() }
            tone.lowLight = lowLight ? true : nil
            adjusted.autoTone = tone
            return adjusted
        }
    }
    @discardableResult
    func batchChange(_ ids: Set<UUID>, _ change: (Edit) -> Edit) -> Bool {
        var next = library
        let old = edit
        // Mutate the roll array directly. Library.projects is a computed copy.
        let ri = next.rollIndex
        var changed = 0
        for i in next.rolls[ri].projects.indices where ids.contains(next.rolls[ri].projects[i].id) {
            let original = next.rolls[ri].projects[i].edit
            let updated = change(original)
            guard original != updated else { continue }
            next.rolls[ri].projects[i].bookmarkEdit()
            next.rolls[ri].projects[i].edit = updated
            changed += 1
        }
        guard changed > 0 else { flash("Already applied"); return true }
        guard commit(next) else { return false }
        if edit != old { history.record(old, edit); render() }
        flash("Applied · previous edits in Versions")
        return true
    }

    func paste(_ ids: Set<UUID>, exact: Bool = false) {
        guard let clipboard else { return }
        batchChange(ids) { (exact ? EditScope.full : .look).apply(clipboard, to: $0) }
    }

    func beginImport(_ items: [PhotosPickerItem], keepRollOpen: Bool = false) {
        guard !items.isEmpty, importMessage == nil, !locked else { return }
        let recipe = library.importRecipe
        let photoEdit = library.initialEdit(video: false)
        let photoProfile = library.photoProfile
        pausePlayback()
        importMessage = "Preparing import"
        importTask = Task {
            defer { drainIncoming() }
            var files = [Project]()
            var failures = [String]()
            for (index, item) in items.enumerated() {
                if Task.isCancelled { break }
                importMessage = "Importing \(index + 1) of \(items.count)"
                do {
                    guard let media = try await item.loadTransferable(type: PickedMedia.self)
                    else { throw StudioError.unreadable }
                    var project = try await store.importFile(media)
                    project.edit = project.isVideo ? (recipe?.style ?? Edit()) : photoEdit
                    files.append(project)
                } catch {
                    if !Task.isCancelled { failures.append(error.localizedDescription) }
                }
            }
            importMessage = nil
            if !files.isEmpty {
                var next = library
                next.projects.insert(contentsOf: files, at: 0)
                next.activeProject = files[0].id
                if commit(next) {
                    if !keepRollOpen { showRoll = false }
                    load()
                    if let photoProfile, files.contains(where: { !$0.isVideo }) { flash("Applied \(photoProfile.name)") }
                    else if let recipe { flash("Applied \(recipe.name)") }
                    else if files.count > 1 { flash("Imported \(files.count) items") }
                } else { for file in files { try? store.remove(file) } }
            }
            if let failure = failures.first { error = "\(failures.count) couldn’t import. \(failure)" }
        }
    }
    func cancelImport() { importTask?.cancel() }

    func autoCrop() async {
        guard let project = current, editable else { return }
        if edit.crop.content != nil {
            change { $0.crop.content = nil }
            flash("Original edges restored")
            return
        }
        do {
            let content = try await store.detectBars(project, second: playhead)
            guard !Task.isCancelled, current?.id == project.id, edit.crop == project.edit.crop else { return }
            guard let content else { flash("No solid black bars found"); return }
            change { $0.crop.content = content }
            flash("Black bars removed")
        } catch { self.error = error.localizedDescription }
    }

    func flash(_ message: String) {
        noticeTask?.cancel()
        notice = message
        UIAccessibility.post(notification: .announcement, argument: message)
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { notice = nil }
        }
    }

    func export(_ projects: [Project]) {
        guard !projects.isEmpty else { return }
        pausePlayback()
        save()
        exportList = projects
        showExport = true
    }
}

extension Studio {
    // MediaStore consumes its input. Always hand it a disposable copy.
    func receivePhoto(_ url: URL, pending: Bool = false) {
        guard !locked, url.isFileURL, !staging.contains(url) else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        staging.insert(url)
        let identifier = pending ? UUID(uuidString:url.deletingPathExtension().lastPathComponent) : nil
        Task {
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let media = try await Task.detached(priority:.userInitiated) { () throws -> PickedMedia in
                    let props = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                    guard props.isRegularFile == true, props.isSymbolicLink != true,
                          let size = props.fileSize, size > 0, size <= 160_000_000,
                          let type = UTType(filenameExtension:url.pathExtension), type.conforms(to:.image)
                    else { throw StudioError.unreadable }
                    return try PickedMedia.copy(url,movie:false)
                }.value
                if !pending { staging.remove(url) }
                incoming.append((media,pending ? url : nil,identifier))
                drainIncoming()
            } catch {
                staging.remove(url)
                self.error = "Couldn’t open this image. Try a JPEG, PNG or HEIC photo up to 160 MB."
            }
        }
    }

    func checkSharedPhotos() {
        guard !locked else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-isolated-library") { return }
        #endif
        transfer = PhotoTransfer.pending()
        checkDeliveries(in: store.root.appendingPathComponent("PasteInbox", isDirectory: true))
        checkDeliveries(in: PhotoInbox.local)
        if let group = PhotoInbox.folder { checkDeliveries(in: group) }
    }

    func checkDeliveries(in dir: URL) {
        guard !locked else { return }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)) ?? []
        for url in urls {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            if url.pathExtension == "batch" {
                if staging.insert(url).inserted { deliveries.append(url) }
            } else if projects.contains(where: { $0.id == id }) {
                try? FileManager.default.removeItem(at: url)
            } else { receivePhoto(url, pending: true) }
        }
        drainIncoming()
    }

    func dismissTransfer() {
        if let transfer { UserDefaults.standard.set(transfer, forKey: PhotoTransfer.lastHandled) }
        transfer = nil
    }

    func receivePaste(_ providers: [NSItemProvider]) {
        guard !providers.isEmpty, !locked, importMessage == nil else { return }
        let job = PhotoShareJob()
        let ticket = transfer
        importMessage = "Receiving shared photos"
        importTask = Task {
            defer { job.cleanUp(); importMessage = nil; drainIncoming() }
            do {
                let urls = try await PhotoTransfer.stage(providers, directory: job.directory)
                try Task.checkCancellation()
                let inbox = store.root.appendingPathComponent("PasteInbox", isDirectory: true)
                try await Task.detached(priority: .userInitiated) {
                    try PhotoDelivery.publish(urls, in: inbox)
                }.value
                if ticket == transfer { dismissTransfer() }
                checkDeliveries(in: inbox)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    private func importDelivery(_ folder: URL) async {
        defer { staging.remove(folder) }
        var imported = [Project]()
        var committed = false
        defer { if !committed { for p in imported { try? store.remove(p) } } }
        do {
            let files = try PhotoDelivery.read(folder)
            let known = Set(projects.map(\.id))
            let startEdit = library.initialEdit(video: false)
            for (i, pair) in files.enumerated() where !known.contains(pair.1) {
                try Task.checkCancellation()
                importMessage = "Importing \(i + 1) of \(files.count)"
                let file = pair.0
                let copy = try await Task.detached(priority: .userInitiated) {
                    try PickedMedia.copy(file, movie: false)
                }.value
                var project = try await store.importFile(copy)
                project.id = pair.1
                project.edit = startEdit
                imported.append(project)
            }
            try Task.checkCancellation()
            if let first = imported.first {
                var next = library
                next.projects.insert(contentsOf: imported, at: 0)
                next.activeProject = first.id
                guard commit(next) else { return }
                committed = true
                receivedIDs.formUnion(imported.map(\.id))
                showRoll = false
                load()
            }
            try? FileManager.default.removeItem(at: folder)
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: folder)
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func drainIncoming() {
        guard !draining, !locked, importMessage == nil, !incoming.isEmpty || !deliveries.isEmpty else { return }
        draining = true
        pausePlayback()
        importMessage = "Opening shared photo"
        importTask = Task {
            defer { importMessage = nil; draining = false; drainIncoming() }
            while !deliveries.isEmpty {
                let folder = deliveries.removeFirst()
                if Task.isCancelled { staging.remove(folder); continue }
                await importDelivery(folder)
            }
            while !incoming.isEmpty {
                let (file,source,id) = incoming.removeFirst()
                defer { if let source { staging.remove(source) } }
                if Task.isCancelled { try? FileManager.default.removeItem(at:file.url); continue }
                do {
                    var project = try await store.importFile(file)
                    if let id { project.id = id }
                    project.edit = library.initialEdit(video: false)
                    var next = library
                    next.projects.insert(project,at:0)
                    next.activeProject = project.id
                    if commit(next) {
                        if let source { try? FileManager.default.removeItem(at:source) }
                        showRoll = false
                        load()
                        receivedIDs.insert(project.id)
                    } else { try? store.remove(project) }
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
        }
    }
}
