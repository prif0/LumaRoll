import SwiftUI

enum EffectPreset: String, CaseIterable {
    case fine = "Fine 35", bloom = "Pearl bloom", sun = "Window light", leak = "Sun flare"
    case print = "Old print", prism = "Split glass", tape = "Night tape"

    var settings: [(Dial, Double)] {
        switch self {
        case .fine: return [(.grain, 28), (.dust, 8), (.halation, 6)]
        case .bloom: return [(.halation, 34), (.grain, 8)]
        case .sun: return [(.blinds, 42), (.halation, 12), (.grain, 10)]
        case .leak: return [(.leak, 44), (.grain, 16), (.halation, 11)]
        case .print: return [(.paper, 46), (.scratches, 22), (.dust, 33), (.grain, 21)]
        case .prism: return [(.prism, 23), (.halation, 14), (.grain, 7)]
        case .tape: return [(.scanlines, 42), (.prism, 10), (.grain, 29)]
        }
    }

    func apply(to edit: inout Edit) {
        for dial in Dial.effects { edit[dial] = 0 }
        for (dial, value) in settings { edit[dial] = value }
    }

    func matches(_ edit: Edit) -> Bool {
        let values = Dictionary(uniqueKeysWithValues: settings)
        return Dial.effects.allSatisfy { edit[$0] == values[$0, default: 0] }
    }
}

struct EffectMenu: View {
    @EnvironmentObject var studio: Studio
    @Binding var dial: Dial
    var body: some View {
        let active = EffectPreset.allCases.first { $0.matches(studio.edit) }
        Menu {
            ForEach(EffectPreset.allCases, id: \.self) { item in
                Button {
                    studio.picker = nil
                    studio.change { item.apply(to: &$0) }
                    dial = item.settings.first?.0 ?? .grain
                } label: {
                    Label(item.rawValue, systemImage: active == item ? "checkmark" : item.settings.first?.0.icon ?? "sparkles")
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                Text(active?.rawValue ?? "Effect presets").lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down").font(.caption2.bold())
            }.frame(minHeight: 44).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.gold)
        }.accessibilityIdentifier("effect-presets")
    }
}
