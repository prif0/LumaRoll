import SwiftUI
import UniformTypeIdentifiers

enum PhotoInbox {
    static let local = URL.applicationSupportDirectory.appendingPathComponent("PhotoInbox", isDirectory: true)
    static let changed = Notification.Name("PhotoInboxChanged")
    static var folder: URL? {
        ShareProfiles.group?.appendingPathComponent("Incoming",isDirectory:true)
    }
}

struct ShareHelp: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:24) {
                    VStack(alignment:.leading,spacing:10) {
                        Label("From Photos",systemImage:"photo.on.rectangle.angled").font(.headline)
                        Text("Select up to 50 screenshots in Photos and tap Share → LumaRoll. Choose Framed or another profile and tap Done to save new copies.")
                        Text("If a crop is missing, open Edit profiles → ••• → Copy crop for Photos. In the share sheet, use ••• → Add a crop profile and paste it once.")
                        Text("To edit the originals, tap Import to LumaRoll, then switch back here. Choose an editor, a batch profile or AI Upscale.")
                        Text("If you chose Copy for LumaRoll, paste here within ten minutes. Your current roll gets a separate, editable copy.")
                        PasteButton(supportedContentTypes:[.image]) { providers in
                            studio.receivePaste(providers)
                            dismiss()
                        }.tint(Palette.gold).foregroundStyle(Palette.base)
                    }
                    Divider()
                    VStack(alignment:.leading,spacing:10) {
                        Label("Open directly with Shortcuts",systemImage:"arrow.up.forward.app").font(.headline)
                        Text("Create a shortcut called Edit in LumaRoll. Turn on Show in Share Sheet and accept Images.")
                        Text("Add Edit Photos in LumaRoll. Set Images to Shortcut Input. Use that shortcut from Share to open the editor menu directly.")
                    }
                    Text("Your original stays in Photos. New photos use your roll’s import profile and default look.").font(.footnote).foregroundStyle(Palette.muted)
                }.padding(22).frame(maxWidth:540,alignment:.leading)
            }.background(Palette.base)
            .navigationTitle("Photos & Shortcuts").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }.preferredColorScheme(.dark).tint(Palette.gold)
    }
}

struct TransferBar: View {
    @EnvironmentObject var studio: Studio
    var body: some View {
        HStack(spacing: 8) {
            Label("Shared photos ready", systemImage: "photo.stack")
                .font(.subheadline.weight(.semibold))
            Spacer()
            PasteButton(supportedContentTypes: [.image]) { studio.receivePaste($0) }
                .labelStyle(.titleOnly).tint(Palette.gold).foregroundStyle(Palette.base)
                .accessibilityIdentifier("paste-shared")
            IconButton("Dismiss transfer", "xmark") { studio.dismissTransfer() }
        }.padding(.leading, 15).padding(.trailing, 4).padding(.vertical, 4)
            .background(Palette.tile, in: RoundedRectangle(cornerRadius: 15))
            .padding(.horizontal, 12).padding(.bottom, 6)
    }
}
