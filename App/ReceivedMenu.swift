import SwiftUI

struct ReceivedMenu: View {
    enum Action { case edit, smart, batch(BatchSource), upscale, close }
    @EnvironmentObject var studio: Studio
    let select: (Action) -> Void
    private var count: Int { studio.receivedIDs.count }
    private var framed: EditProfile? {
        let matches = (studio.library.profiles ?? []).filter { $0.name.caseInsensitiveCompare("Framed") == .orderedSame }
        return matches.count == 1 ? matches.first : nil
    }

    var body: some View {
        GeometryReader { bounds in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.48).ignoresSafeArea()
                    .onTapGesture { select(.close) }.accessibilityHidden(true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(count == 1 ? "Photo imported" : "\(count) photos imported")
                                .font(.system(.title2, design: .serif, weight: .semibold))
                                .accessibilityIdentifier("import-ready")
                            Spacer()
                            IconButton("Close import menu", "xmark") { select(.close) }
                        }.padding(.bottom, 8)
                        if let framed {
                            row("Apply Framed", "crop", .batch(.profile(framed)), primary: true)
                        }
                        if count > 1 {
                            row("Batch Edit", "square.stack", .batch(studio.clipboard.map(BatchSource.copied) ?? .smart),
                                primary: framed == nil)
                        }
                        row(count > 1 ? "Edit first photo" : "Full editor", "slider.horizontal.3", .edit,
                            primary: count == 1 && framed == nil)
                        row(count > 1 ? "Smart mode for first photo" : "Smart mode", "wand.and.stars", .smart)
                        if count == 1 { row("Batch Edit", "square.stack", .batch(.smart)) }
                        row("AI Upscale", "arrow.up.left.and.arrow.down.right", .upscale)
                    }.padding(20)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: 520)
                .frame(height: min(bounds.size.height * 0.82, framed == nil ? 316 : 378))
                .foregroundStyle(Palette.ink).background(Palette.surface, in: RoundedRectangle(cornerRadius: 27))
                .padding(10)
            }
        }.accessibilityAddTraits(.isModal).accessibilityAction(.escape) { select(.close) }
    }

    private func row(_ label: String, _ icon: String, _ action: Action, primary: Bool = false) -> some View {
        Button { select(action) } label: {
            HStack {
                Label(label, systemImage: icon).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.horizontal, 14).frame(minHeight: 48)
                .foregroundStyle(primary ? Palette.base : Palette.ink)
                .background(primary ? Palette.gold : Palette.tile, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
