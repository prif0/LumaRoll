import SwiftUI
import UniformTypeIdentifiers

enum PhotoInbox {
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
                        Text("For one original photo, use the share sheet’s ••• menu to import it into the editor or copy it.")
                        Text("If you chose Copy photo, paste here within five minutes. Your current roll gets a separate, editable copy.")
                        PasteButton(supportedContentTypes:[.image]) { providers in
                            studio.receivePaste(providers)
                            dismiss()
                        }.tint(Palette.gold).foregroundStyle(Palette.base)
                    }
                    Divider()
                    VStack(alignment:.leading,spacing:10) {
                        Label("Open directly with Shortcuts",systemImage:"arrow.up.forward.app").font(.headline)
                        Text("Create a shortcut called Edit in LumaRoll. Turn on Show in Share Sheet and accept Images.")
                        Text("Add Open File. Choose Shortcut Input as the file and LumaRoll as the app. Run it from the photo’s Share menu.")
                    }
                    Text("Your original stays in Photos. New photos use your roll’s import profile and default look.").font(.footnote).foregroundStyle(Palette.muted)
                }.padding(22).frame(maxWidth:540,alignment:.leading)
            }.background(Palette.base)
            .navigationTitle("Photos & Shortcuts").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }.preferredColorScheme(.dark).tint(Palette.gold)
    }
}
