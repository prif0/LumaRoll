import SwiftUI
import UniformTypeIdentifiers

struct PhotoShareSheet: View {
    let providers: [NSItemProvider]
    @State private var profiles: [EditProfile]
    let inbox: URL?
    let finish: (Bool) -> Void
    @State private var job = PhotoShareJob()
    @State private var files: [URL] = []
    @State private var index = 0
    @State private var image: CGImage?
    @State private var selected: UUID?
    @State private var manual: [EditProfile]
    @State private var progress = ""
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?
    @State private var saving = false
    @State private var finished = false
    @State private var before = false
    @State private var started = false
    @State private var showSetup = false
    private static let localKey = "LumaRoll.manualCropCodes.1"
    private let gold = Color(red: 1, green: 0.845, blue: 0.48)
    private let ink = Color(red: 0.065, green: 0.062, blue: 0.059)
    private var choices: [EditProfile] { profiles + manual }
    private var current: EditProfile? { choices.first { $0.id == selected } }
    private var count: Int { providers.count }
    private var busy: Bool { task != nil }

    init(providers: [NSItemProvider], profiles: [EditProfile], inbox: URL?, finish: @escaping (Bool) -> Void) {
        self.providers = providers
        self.inbox = inbox
        self.finish = finish
        // A host layout refresh can supply reconstructed values with new IDs.
        // Keep the menu, selection and preview tied to a single snapshot.
        let local = (UserDefaults.standard.stringArray(forKey: Self.localKey) ?? [])
            .compactMap(ShareProfiles.decode)
            .filter { item in !profiles.contains { $0.name == item.name } }
        _profiles = State(initialValue: profiles)
        _manual = State(initialValue: local)
        _selected = State(initialValue: ShareProfiles.preferred(profiles + local))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if count == 0 {
                    ContentUnavailableView("Choose still photos", systemImage: "photo.stack",
                        description: Text(ShareIssue.selection.localizedDescription))
                } else if files.isEmpty {
                    Spacer()
                    if busy { ProgressView().controlSize(.large) }
                    else { Button("Try again") { prepare() } }
                    Spacer()
                } else {
                    preview
                    if !busy {
                        if files.count > 1 { pageBar }
                        if !choices.isEmpty { picker }
                        else {
                            Button("Add a crop profile") { showSetup = true }.frame(minHeight: 44)
                        }
                    }
                }
                if busy {
                    Text(progress).font(.headline).monospacedDigit()
                    ProgressView().padding(.bottom, 12)
                } else if !files.isEmpty {
                    Button(action: keepOriginals) {
                        Label(inbox == nil ? "Copy for LumaRoll" : "Import to LumaRoll", systemImage: "square.and.arrow.down")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(ink).background(gold, in: Capsule())
                    }.accessibilityIdentifier("share-import")
                    Text(inbox == nil ? "Then open LumaRoll → ☰ → Photos & Shortcuts → Paste."
                         : "Switch to LumaRoll after import to edit these originals.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !choices.isEmpty {
                        Button(action: save) {
                            Text("Done (\(count)) · Save copies to Photos").font(.subheadline.bold())
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(gold).background(.white.opacity(0.09), in: Capsule())
                        }.disabled(current == nil || before || finished || image == nil)
                            .opacity(current == nil || before || image == nil ? 0.4 : 1)
                            .accessibilityIdentifier("share-batch-done")
                    }
                }
            }.padding(.horizontal, 18).padding(.bottom, 12)
            .background(ink.ignoresSafeArea())
            .navigationTitle(count == 1 ? "LumaRoll" : "LumaRoll · \(count) photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if busy { task?.cancel(); progress = "Cancelling…" }
                        else { close(false) }
                    }.disabled(saving || finished)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Add a crop profile", systemImage: "crop") { showSetup = true }
                        if !manual.isEmpty {
                            Button("Remove pasted crops", role: .destructive) {
                                UserDefaults.standard.removeObject(forKey: Self.localKey)
                                manual = []
                                selected = ShareProfiles.preferred(profiles)
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More options").disabled(busy)
                }
            }
        }
        .tint(gold).preferredColorScheme(.dark)
        .interactiveDismissDisabled(busy)
        .sheet(isPresented: $showSetup) { setup.padding(24).presentationDetents([.medium, .large]) }
        .alert("LumaRoll", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorText ?? "") }
        .onAppear {
            guard !started else { return }
            started = true
            if count > 0 { prepare() }
        }
        .onDisappear { if !saving && !showSetup { task?.cancel() } }
    }

    private var setup: some View {
        VStack(spacing: 10) {
            Text("Bring in your crop").font(.headline)
            Text("Open LumaRoll once to sync. Or go to Edit profiles → ••• → Copy crop for Photos, then paste here.")
                .font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            PasteButton(payloadType: String.self) { values in
                showSetup = false
                guard let value = values.first, let crop = ShareProfiles.decode(value) else {
                    errorText = ShareIssue.invalidProfile.localizedDescription
                    return
                }
                if let synced = profiles.first(where: { $0.name == crop.name && $0.edit.crop == crop.edit.crop && $0.scope == .crop }) {
                    selected = synced.id
                    return
                }
                manual.removeAll { $0.name == crop.name }
                manual.insert(crop, at: 0)
                let codes = manual.compactMap { try? ShareProfiles.code($0) }
                UserDefaults.standard.set(codes, forKey: Self.localKey)
                selected = crop.id
            }.tint(gold).foregroundStyle(ink)
        }
    }

    private var picker: some View {
        Menu {
            ForEach(choices) { profile in
                Button {
                    before = false
                    selected = profile.id
                } label: {
                    let name = manual.contains(where: { $0.id == profile.id }) ? "\(profile.name) · Pasted crop" : profile.name
                    Label(name, systemImage: profile.id == selected ? "checkmark" : profile.scope.symbol)
                }
            }
        } label: {
            HStack {
                Text("Profile").foregroundStyle(.secondary)
                Spacer()
                Text(current?.name ?? "Choose").font(.headline).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
            }.padding(.horizontal, 16).frame(minHeight: 50)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
        }.accessibilityIdentifier("share-profile-" + (current?.name ?? "choose")).accessibilityLabel("Profile").accessibilityValue(Text(current?.name ?? "Choose"))
    }

    private var preview: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Preview \(index + 1) of \(count)")
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            if !busy && current != nil {
                Button(before ? "Show edit" : "Before") { before.toggle() }
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(.black.opacity(0.75), in: Capsule()).padding(8)
            }
        }
        .task(id: "\(index)-\(files.count)-\(selected?.uuidString ?? "")-\(before)") {
            guard files.indices.contains(index) else { return }
            image = nil
            do {
                let frame = try await job.preview(files[index], profile: before ? nil : current)
                if !Task.isCancelled { image = frame }
            } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
        }
    }

    private var pageBar: some View {
        HStack {
            Button { index -= 1 } label: { Image(systemName: "chevron.left").frame(width: 52, height: 44) }
                .disabled(index == 0).accessibilityLabel("Previous photo")
            Spacer()
            Text("\(index + 1) of \(count)").monospacedDigit().font(.subheadline)
            Spacer()
            Button { index += 1 } label: { Image(systemName: "chevron.right").frame(width: 52, height: 44) }
                .disabled(index + 1 >= count).accessibilityLabel("Next photo")
        }
    }

    private func close(_ success: Bool) {
        guard !finished else { return }
        finished = true
        job.cleanUp()
        finish(success)
    }

    private func prepare() {
        guard !busy else { return }
        progress = "Preparing photos"
        task = Task { @MainActor in
            defer { task = nil }
            do {
                files = try await job.stage(providers) { progress = "Loading \($0) of \(count)" }
                if Task.isCancelled { close(false) }
            } catch {
                if Task.isCancelled { close(false) }
                else { errorText = error.localizedDescription }
            }
        }
    }

    private func save() {
        guard !busy, !finished, let profile = current else { return }
        progress = "Checking Photos access"
        task = Task { @MainActor in
            defer { task = nil; saving = false }
            var outputs: [URL] = []
            do {
                try await PhotoShareJob.authorize()
                outputs = try await job.render(files, profile: profile) { progress = "Editing \($0) of \(count)" }
                try Task.checkCancellation()
                saving = true
                progress = "Saving to Photos"
                try await PhotoShareJob.save(outputs)
                close(true)
            } catch {
                for url in outputs { try? FileManager.default.removeItem(at: url) }
                if Task.isCancelled { close(false) }
                else { errorText = error.localizedDescription }
            }
        }
    }

    private func keepOriginals() {
        guard !busy, !finished, files.count == count else { return }
        progress = inbox == nil ? "Copying photos" : "Importing originals"
        task = Task { @MainActor in
            defer { task = nil }
            do {
                if let inbox {
                    try await publish(files, to: inbox)
                } else {
                    var bytes = 0
                    var items = [[String: Any]]()
                    for url in files {
                        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        bytes += size
                        guard size > 0, bytes <= 20 * 1024 * 1024,
                              let type = UTType(filenameExtension: url.pathExtension) else {
                            errorText = "For more than 20 MB, use the Edit Photos in LumaRoll shortcut or import from the app."
                            return
                        }
                        items.append([type.identifier: try Data(contentsOf: url, options: .mappedIfSafe)])
                    }
                    try Task.checkCancellation()
                    UIPasteboard.general.setItems(items,
                        options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 300)])
                }
                close(true)
            } catch {
                if Task.isCancelled { close(false) }
                else { errorText = error.localizedDescription }
            }
        }
    }

    nonisolated private func publish(_ urls: [URL], to folder: URL) async throws {
        try PhotoDelivery.publish(urls, in: folder)
    }
}
