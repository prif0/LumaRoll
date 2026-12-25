import SwiftUI

enum ReviewPage: String, Identifiable {
    case compare, versions, detail, saved, match
    var id: String { rawValue }
}

struct SplitReview: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var before: CGImage?
    @State private var after: CGImage?
    @State private var fraction = 0.5
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Text("Before")
                    Spacer()
                    Text("After").foregroundStyle(Palette.gold)
                }.font(.subheadline.weight(.semibold))
                if let before, let after {
                    GeometryReader { bounds in
                        let scale = min(bounds.size.width / CGFloat(after.width), bounds.size.height / CGFloat(after.height))
                        comparison(before, after, width: CGFloat(after.width) * scale, height: CGFloat(after.height) * scale)
                            .frame(width: bounds.size.width, height: bounds.size.height)
                    }
                    Slider(value: $fraction, in: 0...1) { Text("Before and after divider") }
                        .accessibilityIdentifier("compare-slider")
                        .tint(Palette.gold).frame(minHeight: 44)
                } else if failed {
                    Text("This preview couldn’t be rendered.").frame(maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 18).padding(.vertical)
            .background(Palette.base)
            .navigationTitle("Split view").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("exit-split")
                }
            }
        }
        .task {
            guard var project = studio.current, let source = studio.source else { failed = true; return }
            do {
                let engine = PreviewEngine.shared
                let processed = try await engine.preview(source, project: project, store: studio.store,
                                                         projects: studio.projects, time: studio.playhead)
                project.edit = Edit(crop: project.edit.crop)
                before = try await engine.preview(source, project: project, store: studio.store,
                                                  projects: [], time: studio.playhead)
                after = processed
            } catch { failed = true }
        }
    }

    private func comparison(_ left: CGImage, _ right: CGImage, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Image(decorative: right, scale: 1).resizable()
            Image(decorative: left, scale: 1).resizable()
                .mask(alignment: .leading) { Rectangle().frame(width: width * fraction) }
            Rectangle().fill(.white).frame(width: 2)
                .shadow(radius: 2).offset(x: width * fraction - 1)
            Image(systemName: "arrow.left.and.right")
                .font(.subheadline.weight(.bold)).foregroundStyle(.black)
                .frame(width: 32, height: 32).background(.white, in: Circle())
                .shadow(radius: 3).offset(x: width * fraction - 16)
        }
        .frame(width: width, height: height).clipped().contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            fraction = min(1, max(0, value.location.x / max(width, 1)))
        })
        .accessibilityHidden(true)
    }
}

struct VersionList: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var removing: UUID?
    private var versions: [EditVersion] { studio.current?.versions ?? [] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { studio.saveVersion() } label: {
                        Label("Save current edit", systemImage: "plus.circle")
                            .frame(minHeight: 44)
                    }.disabled(versions.first?.edit == studio.edit).accessibilityIdentifier("save-version")
                } footer: {
                    Text("Tap a version to restore all edits. Undo takes you back.")
                }
                if let item = studio.current {
                    ForEach(versions) { version in
                        Button {
                            studio.set(version.edit)
                            dismiss()
                        } label: {
                            row(version, item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("version-\(version.id)")
                        .swipeActions {
                            Button("Delete", role: .destructive) { removing = version.id }
                        }
                    }
                }
            }
            .navigationTitle("Versions").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("exit-versions")
                }
            }
            .confirmationDialog("Delete this saved version?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { id in
                Button("Delete version", role: .destructive) { studio.removeVersion(id) }
            }
        }
    }

    private func row(_ version: EditVersion, _ item: Project) -> some View {
        var preview = item
        preview.edit = version.edit
        preview.versions = nil
        return HStack(spacing: 14) {
            ProjectTile(item: preview, exportPreview: true)
                .frame(width: 76, height: 88).clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 6) {
                Text(version.edit.look + (version.edit.autoTone == nil ? "" : " · Auto"))
                    .font(.headline)
                Text(version.created.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if version.edit == item.edit {
                Image(systemName: "checkmark").foregroundStyle(Palette.gold)
            }
        }.contentShape(Rectangle())
    }
}
