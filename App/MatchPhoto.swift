import SwiftUI
import PhotosUI
import CoreImage

extension PreviewEngine {
    func matchSource(_ data: CIImage, project: Project, store: MediaStore, all: [Project],
                     time: Double, reference: URL) throws -> (CGImage, CGImage, ReferenceGrade) {
        let baseline = try preview(data, project: project, store: store, projects: all, time: time)
        try Task.checkCancellation()
        let sample = try Images.load(reference, maxSide: 640)
        let grade = ReferenceGrade(source: PaletteReading(CIImage(cgImage: baseline)),
                                   reference: PaletteReading(sample))
        return (baseline, try Images.bitmap(sample), grade)
    }
}

struct MatchPhoto: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var choice: Choice?
    @State private var reading: ReferenceGrade?
    @State private var before: CGImage?
    @State private var reference: CGImage?
    @State private var result: CGImage?
    @State private var rendered: Edit?
    @State private var amount = 75.0
    @State private var includeLight = true
    @State private var showBefore = false
    @State private var busy = false
    @State private var errorMessage: String?

    private enum Choice: Equatable {
        case sample
        case image(PhotosPickerItem)
    }

    private var target: Edit? {
        reading?.apply(studio.edit, meter: studio.current?.meter, percent: amount, includeLight: includeLight)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let reference {
                    HStack(spacing: 13) {
                        Image(decorative: reference, scale: 1).resizable().scaledToFit()
                            .frame(width: 86, height: 76).background(Palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .accessibilityLabel("Reference photo")
                        Text("Reference").font(.subheadline).foregroundStyle(Palette.muted)
                        Spacer()
                        choose("Change")
                    }
                }
                preview
                if let errorMessage {
                    Text(errorMessage).font(.callout).foregroundStyle(Palette.gold)
                }
                if reading != nil {
                    controls
                } else if !busy {
                    Text("Borrow the light and color of another photo. You can fine-tune the result in Adjust and HSL.")
                        .multilineTextAlignment(.center).font(.callout).foregroundStyle(Palette.muted)
                    choose("Choose a reference")
                    Button("Try the Amalfi sample") { choice = .sample }
                        .frame(minHeight: 44).accessibilityIdentifier("match-sample")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Palette.base)
            .navigationTitle("Match photo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard let rendered, rendered == target else { return }
                        studio.set(rendered)
                        dismiss()
                    }.accessibilityIdentifier("apply-match")
                        .disabled(busy || rendered == nil || rendered != target)
                }
            }
        }
        .onChange(of: picked) { _, value in if let value { choice = .image(value) } }
        .onChange(of: amount) { _, _ in showBefore = false }
        .onChange(of: includeLight) { _, _ in showBefore = false }
        .task(id: choice) { if let choice { await load(choice) } }
        .task(id: target) { if let target { await update(target) } }
    }

    private func choose(_ label: String) -> some View {
        PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .current) {
            Label(label, systemImage: "photo.on.rectangle")
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }.accessibilityIdentifier("pick-reference")
    }

    private var preview: some View {
        ZStack {
            if let image = (showBefore ? before : result) ?? before ?? studio.preview {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .accessibilityLabel(showBefore ? "Before match" : "Current preview")
            }
            if busy || (target != nil && result == nil && errorMessage == nil) {
                ProgressView().padding(14).background(.black.opacity(0.75), in: Circle())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        VStack(spacing: 2) {
            Picker("Match", selection: $includeLight) {
                Text("Color only").tag(false)
                Text("Light and color").tag(true)
            }.pickerStyle(.segmented).frame(minHeight: 44)
            HStack {
                Text("Strength").font(.subheadline)
                Slider(value: $amount, in: 0...100, step: 1)
                    .accessibilityLabel("Match strength").accessibilityIdentifier("match-strength")
                Text("\(Int(amount))%").font(.caption.monospacedDigit()).frame(width: 44)
            }.frame(minHeight: 44)
            Button(showBefore ? "Show match" : "Show before") { showBefore.toggle() }
                .frame(minHeight: 44).accessibilityIdentifier("match-compare")
        }
    }

    private func load(_ choice: Choice) async {
        guard let project = studio.current, let source = studio.source else { return }
        busy = true
        reading = nil
        result = nil
        rendered = nil
        errorMessage = nil
        showBefore = false
        reference = nil
        defer { if !Task.isCancelled { busy = false } }
        do {
            let url: URL
            var temporary: URL?
            defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
            switch choice {
            case .sample:
                guard let sample = studio.store.sampleURL else { throw StudioError.missingFile }
                url = sample
            case .image(let item):
                guard let media = try await item.loadTransferable(type: PickedMedia.self) else {
                    throw StudioError.unreadable
                }
                temporary = media.url
                url = media.url
            }
            try Task.checkCancellation()
            let matches = try await PreviewEngine.shared.matchSource(source, project: project, store: studio.store,
                all: studio.projects, time: studio.playhead, reference: url)
            try Task.checkCancellation()
            before = matches.0
            reference = matches.1
            reading = matches.2
            picked = nil
        } catch {
            if !Task.isCancelled {
                picked = nil
                self.choice = nil
                errorMessage = "Couldn’t read that reference. Choose another photo."
            }
        }
    }

    private func update(_ edit: Edit) async {
        guard var item = studio.current, let source = studio.source else { return }
        do {
            try await Task.sleep(for: .milliseconds(70))
            item.edit = edit
            let image = try await PreviewEngine.shared.preview(source, project: item, store: studio.store,
                projects: studio.projects, time: studio.playhead)
            try Task.checkCancellation()
            result = image
            rendered = edit
            errorMessage = nil
        } catch {
            if !Task.isCancelled { errorMessage = "Couldn’t render this match. Try another strength." }
        }
    }
}
