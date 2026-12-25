import SwiftUI

enum WhiteBalance {
    // Solve the red-blue and green-magenta residuals in the same space as
    // ColorLab's Warmth and Tint controls. Reject clipped and strongly colored taps.
    static func correction(_ rgb: SIMD3<Double>) -> (warmth: Double, tint: Double)? {
        let high = max(rgb.x, rgb.y, rgb.z), low = min(rgb.x, rgb.y, rgb.z)
        guard low > 0.07, high < 0.99, high - low < 0.30 else { return nil }
        let luma = 0.213 * rgb.x + 0.715 * rgb.y + 0.072 * rgb.z
        let scale = 0.35 + 2.6 * luma * (1 - luma)
        let magenta = (rgb.y - (rgb.x + rgb.z) / 2) / 1.105
        let temperature = (rgb.z - rgb.x - magenta * 0.15) / 1.95
        let warmth = min(42, max(-42, (temperature / (0.0022 * scale)).rounded()))
        let tint = min(38, max(-38, (magenta / 0.0018).rounded()))
        return (warmth, tint)
    }
}

enum QuickFix: String, CaseIterable {
    case backlight = "Backlit subject", shade = "Open shadows", sun = "Tame highlights"
    case crisp = "Crisp detail", portrait = "Gentle portrait", haze = "Reduce haze"
    case glow = "Golden light", cool = "Cool daylight"

    var dial: Dial {
        switch self {
        case .backlight: return .subject
        case .shade: return .shadows
        case .sun: return .highlights
        case .crisp: return .clarity
        case .portrait: return .sharpen
        case .haze: return .contrast
        case .glow, .cool: return .warmth
        }
    }

    func changes(_ meter: PhotoMeter?) -> [Dial: Double] {
        let high = meter?.highlights ?? 0.85
        let shadows = meter?.scene?.shadows ?? 0.30
        let subject = meter?.scene?.subject ?? 0.35
        switch self {
        case .backlight:
            return [.subject: max(12, min(54, 92 * (0.60 - subject))), .shadows: 10, .highlights: -14]
        case .shade: return [.shadows: min(52, 21 + 45 * shadows), .blacks: -6]
        case .sun: return [.highlights: -max(16, 92 * (high - 0.57)), .whites: -5]
        case .crisp: return [.clarity: 21, .sharpen: 20, .vibrance: 6]
        case .portrait: return [.shadows: 14, .highlights: -9, .sharpen: 6, .warmth: 5, .saturation: -4]
        case .haze: return [.contrast: 6, .blacks: -12, .clarity: 25, .vibrance: 9, .brightness: 4]
        case .glow: return [.warmth: 23, .tint: 3, .shadows: 7, .vibrance: 9]
        case .cool: return [.warmth: -17, .tint: 2, .highlights: -7]
        }
    }

    func applying(to edit: Edit, meter: PhotoMeter?) -> Edit {
        var next = edit
        for (key,value) in changes(meter) { next[key] = value.rounded() }
        return next
    }
}

struct QuickFixMenu: View {
    @EnvironmentObject var studio: Studio
    let select: (Dial) -> Void

    var body: some View {
        if studio.picker == .neutral {
            Button("Cancel balance") { studio.picker = nil }.frame(minHeight: 44)
        } else {
            Menu {
                Button("Pick white balance", systemImage: "eyedropper") {
                    select(.warmth)
                    studio.choose(.neutral)
                }
                Divider()
                ForEach(QuickFix.allCases, id: \.self) { fix in
                    Button(fix.rawValue, systemImage: fix.dial.icon) {
                        studio.set(fix.applying(to: studio.edit, meter: studio.current?.meter))
                        select(fix.dial)
                    }
                }
            } label: {
                Label("Quick fixes", systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.gold).frame(minHeight: 44)
            }.accessibilityIdentifier("quick-fixes")
        }
    }
}
