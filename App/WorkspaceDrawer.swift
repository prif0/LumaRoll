import SwiftUI

struct WorkspaceDrawer: View {
    enum Destination { case editor, smart, batch, profiles, design, share, upscale }
    let smart: Bool
    let editable: Bool
    let photo: Bool
    let close: () -> Void
    let open: (Destination) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("LumaRoll").font(.system(.largeTitle, design: .serif, weight: .semibold).italic())
                    .tracking(-1).lineLimit(1).minimumScaleFactor(0.65)
                Spacer()
                IconButton("Close sidebar", "xmark", action: close).modifier(ControlGlass())
            }.padding(.leading, 9).padding(.vertical, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    row("Full editor", "slider.horizontal.3", .editor, on: !smart)
                    row("Smart mode", "wand.and.stars", .smart, on: smart)
                    Divider().padding(.vertical, 12)
                    row("Batch Edit", "square.stack", .batch).disabled(!editable)
                    row("Edit profiles", "folder", .profiles).disabled(!editable)
                    row("AI Upscale", "arrow.up.left.and.arrow.down.right", .upscale).disabled(!editable || !photo)
                    row("Studio & frames", "square.on.square", .design).disabled(!editable)
                    Divider().padding(.vertical, 12)
                    row("Photos & Shortcuts", "square.and.arrow.down", .share)
                    Text("Appearance").font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                        .padding(.top, 15).padding(.leading, 13)
                    ForEach(WorkspaceTheme.allCases, id: \.self) { choice in
                        let current = choice == AppearanceSettings.shared.theme
                        Button {
                            AppearanceSettings.shared.theme = choice
                            close()
                        } label: {
                            HStack(spacing: 14) {
                                Circle().fill(choice.base).overlay(Circle().stroke(.white.opacity(0.4)))
                                    .frame(width: 21, height: 21)
                                Text(choice.rawValue).font(.subheadline)
                                Spacer()
                                if current { Image(systemName: "checkmark").foregroundStyle(Palette.gold) }
                            }.frame(minHeight: 44).padding(.horizontal, 14).contentShape(Rectangle())
                        }.accessibilityAddTraits(current ? .isSelected : [])
                    }
                }.padding(.bottom, 16)
            }.scrollIndicators(.hidden)
        }
        .padding(.horizontal, 14).foregroundStyle(Palette.ink)
        .background(Palette.surface.ignoresSafeArea()).buttonStyle(.plain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.translation.width < -65 && abs(value.translation.height) < 55 { close() }
        })
    }

    private func row(_ name: String, _ icon: String, _ target: Destination, on: Bool = false) -> some View {
        Button { open(target) } label: {
            HStack(spacing: 13) {
                Image(systemName: icon).frame(width: 23)
                Text(name).font(.body.weight(on ? .semibold : .regular))
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.subheadline.bold()) }
            }.foregroundStyle(on ? Palette.gold : Palette.ink)
                .padding(.horizontal, 13).frame(minHeight: 49)
                .background(on ? Palette.gold.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }.accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
