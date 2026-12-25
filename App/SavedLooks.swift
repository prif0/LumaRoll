import SwiftUI

// An allowlist keeps photo data, captions, file identifiers and placement out
// of a shared style. The receiver always assigns a new local identifier.
struct LookCode: Codable {
    static let prefix = "LumaRoll-1:"
    let name: String
    let look: String
    let amount: Double
    let values: [Dial: Double]
    let channels: [Channel: HSL]
    let auto: AutoTone?
    let mix: Double?
    let isolate: Channel?
    let splitHeight: Double?
    let feather: Double?

    init(_ recipe: Recipe) {
        let style = recipe.style
        name = recipe.name
        look = style.look
        amount = style.amount
        values = style.values
        channels = style.channels
        auto = style.autoTone
        mix = style.colorMix
        isolate = style.isolate
        splitHeight = style.splitHeight
        feather = style.feather
    }

    func encode() -> String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return Self.prefix + data.base64EncodedString()
    }

    static func decode(_ text: String) -> Recipe? {
        guard text.utf8.count <= 16384 else { return nil }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.hasPrefix(prefix),
              let bytes = Data(base64Encoded: String(input.dropFirst(prefix.count))),
              let code = try? JSONDecoder().decode(Self.self, from: bytes) else { return nil }
        let title = code.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 30,
              title.rangeOfCharacter(from: .controlCharacters) == nil,
              Look.named(code.look).name == code.look,
              (0...100).contains(code.amount), (0...100).contains(code.mix ?? 100),
              (0...100).contains(code.auto?.amount ?? 100),
              (10...90).contains(code.splitHeight ?? 50), (0...100).contains(code.feather ?? 50),
              code.values.allSatisfy({ $0.key.range.contains($0.value) }),
              code.channels.values.allSatisfy({ hsl in
                  [hsl.hue, hsl.saturation, hsl.lightness].allSatisfy { (-100...100).contains($0) }
              }) else { return nil }
        var style = Edit(look: code.look, amount: code.amount, values: code.values,
                         channels: code.channels, autoTone: code.auto)
        style.isolate = code.isolate
        style.splitHeight = code.splitHeight
        style.feather = code.feather
        style.colorMix = code.mix
        return Recipe(name: title, style: style)
    }
}

struct SavedLooks: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: Recipe?
    @State private var renaming: Recipe?
    @State private var title = ""
    @State private var importing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { importing = true } label: {
                        Label("Import look code", systemImage: "square.and.arrow.down")
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("import-code")
                    if let active = studio.library.importRecipe {
                        Button { studio.setImportRecipe(nil) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("New imports use \(active.name)").foregroundStyle(.primary)
                                Text("Turn off").font(.subheadline)
                            }
                        }.accessibilityIdentifier("stop-default")
                    }
                } footer: {
                    Text("Tap a look to apply it. Shared codes include the look name and settings only.")
                }
                Section("Saved looks") {
                    if studio.library.recipes.isEmpty {
                        Text("Use the bookmark in Looks to save your first edit.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(studio.library.recipes) { recipe in
                        recipeRow(recipe)
                    }
                }
            }
            .navigationTitle("My looks").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("exit-saved")
                }
            }
            .sheet(isPresented: $importing) { ImportLookCode() }
            .alert("Rename look", isPresented: Binding(
                get: { renaming != nil }, set: { if !$0 { renaming = nil } }
            ), presenting: renaming) { recipe in
                TextField("Look name", text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") { studio.renameRecipe(recipe.id, title) }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog("Remove saved look?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
            ), titleVisibility: .visible, presenting: pendingDelete) { recipe in
                Button("Remove \(recipe.name)", role: .destructive) { studio.removeRecipe(recipe.id) }
            }
        }
    }

    private func recipeRow(_ recipe: Recipe) -> some View {
        let active = studio.library.importRecipeID == recipe.id
        return HStack(spacing: 6) {
            Button {
                studio.set(studio.edit.applyingStyle(recipe.style))
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    if let item = studio.current {
                        ProjectTile(item: applying(recipe, to: item), exportPreview: true)
                            .frame(width: 58, height: 72).clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(recipe.name).font(.headline).lineLimit(2)
                        Text(active ? "On import" : recipe.style.look)
                            .font(.caption).foregroundStyle(active ? Palette.gold : Palette.muted)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let code = LookCode(recipe).encode() {
                ShareLink(item: code) {
                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                }.buttonStyle(.borderless).accessibilityLabel("Share \(recipe.name)")
            }
            Menu {
                Button(active ? "Stop applying on import" : "Use on new imports") {
                    studio.setImportRecipe(active ? nil : recipe.id)
                }
                Button("Rename") { title = recipe.name; renaming = recipe }
                Button("Remove", role: .destructive) { pendingDelete = recipe }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.buttonStyle(.borderless).accessibilityLabel("Options for \(recipe.name)")
                .accessibilityIdentifier("saved-options")
        }
    }

    private func applying(_ recipe: Recipe, to project: Project) -> Project {
        var copy = project
        copy.edit = project.edit.applyingStyle(recipe.style)
        return copy
    }
}

private struct ImportLookCode: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Paste a LumaRoll look code") {
                    TextEditor(text: $text).font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .frame(height: 96).accessibilityLabel("Look code")
                        .onChange(of: text) { _, _ in failed = false }
                }
                if let recipe = LookCode.decode(text) {
                    Section("Preview") {
                        if let item = studio.current {
                            Swatch(title: recipe.style.look, style: recipe.style, small: false,
                                   selected: false, action: {}).disabled(true).id(item.id)
                        }
                        Text(recipe.name)
                        Button("Save to My looks") {
                            if studio.acceptRecipe(text) { dismiss() }
                            else { failed = true }
                        }
                        if failed { Text("The look couldn’t be saved.") }
                    }
                } else if !text.isEmpty {
                    Text("Check the code. It must start with LumaRoll-1: and include the full settings.")
                        .foregroundStyle(Palette.gold)
                }
            }
            .navigationTitle("Import look").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
