import SwiftUI
import CoreImage

enum ImagePickerTool {
    case light, color, neutral
    var prompt: String {
        switch self {
        case .light: return "Tap where you want light"
        case .color: return "Tap a color in the photo"
        case .neutral: return "Tap a gray or white area"
        }
    }
}

extension Studio {
    func choose(_ tool: ImagePickerTool) {
        if picker == tool { picker = nil; return }
        if player != nil || preparing { pausePlayback() }
        picker = tool
    }

    func pickPoint(_ point: CGPoint) {
        guard let tool = picker, let preview, let source, editable else { return }
        if tool == .neutral {
            guard let rgb = Channel.average(preview, at: point),
                  let correction = WhiteBalance.correction(rgb) else {
                flash("Try a neutral midtone")
                return
            }
            let current = controls
            change {
                $0[.warmth] = current[.warmth] + correction.warmth
                $0[.tint] = current[.tint] + correction.tint
            }
            flash("White balance adjusted")
        } else if tool == .color {
            guard let band = Channel.sample(preview, at: point) else {
                flash("Try a more colorful spot")
                return
            }
            selectedChannel = band
            flash("\(band.rawValue.capitalized) selected")
        } else {
            let location = edit.crop.sourcePoint(for: point, input: source.extent.size)
            let value = controls[.subject]
            change { edit in
                edit.lightPoint = location
                edit[.subject] = value == 0 ? 24 : value
            }
            flash("Adjust the Subject slider")
        }
        picker = nil
    }
}

struct PointPickerLayer: View {
    @EnvironmentObject var studio: Studio
    let tool: ImagePickerTool
    let image: CGImage
    let size: CGSize

    var body: some View {
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        Color.clear.frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { p in
                studio.pickPoint(CGPoint(x: p.x / width, y: 1 - p.y / height))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tool.prompt)
            .accessibilityIdentifier("point-picker")
            .accessibilityAction { studio.pickPoint(CGPoint(x: 0.5, y: 0.5)) }
            .overlay(alignment: .top) {
                Text(tool.prompt).font(.subheadline.weight(.medium))
                    .foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule()).padding(.top, 8)
                    .allowsHitTesting(false)
            }
    }
}
