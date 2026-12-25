import Foundation

struct ColorMix: Identifiable {
    let name: String
    let focus: Channel
    let adjustments: [Channel: HSL]
    let single: Bool
    var id: String { name }

    init(_ name: String, _ focus: Channel, _ adjustments: [Channel: HSL], single: Bool = false) {
        self.name = name
        self.focus = focus
        self.adjustments = adjustments
        self.single = single
    }

    static let seasons = [
        ColorMix("Fall", .yellow, [
            .red: HSL(hue: 9, saturation: 14, lightness: -4),
            .orange: HSL(hue: -7, saturation: 17, lightness: 5),
            .yellow: HSL(hue: -43, saturation: 19, lightness: -6),
            .green: HSL(hue: -91, saturation: -27, lightness: -9),
            .aqua: HSL(saturation: -30), .blue: HSL(saturation: -24, lightness: -8)
        ]),
        ColorMix("Winter", .blue, [
            .orange: HSL(saturation: -12, lightness: 6),
            .yellow: HSL(saturation: -45, lightness: 10),
            .green: HSL(hue: 36, saturation: -51),
            .aqua: HSL(hue: 23, saturation: 13, lightness: 15),
            .blue: HSL(hue: -16, saturation: 12, lightness: 12),
            .purple: HSL(hue: -26, saturation: -12)
        ]),
        ColorMix("Spring", .green, [
            .red: HSL(hue: -21, saturation: 4, lightness: 14),
            .orange: HSL(saturation: -6, lightness: 8),
            .yellow: HSL(hue: 17, saturation: 10, lightness: 9),
            .green: HSL(hue: -28, saturation: 14, lightness: 16),
            .blue: HSL(hue: -10, lightness: 13),
            .pink: HSL(saturation: 23, lightness: 9)
        ]),
        ColorMix("Summer", .aqua, [
            .orange: HSL(saturation: 12, lightness: 5),
            .yellow: HSL(hue: -18, saturation: 12),
            .green: HSL(hue: 27, saturation: -11, lightness: -5),
            .aqua: HSL(hue: -10, saturation: 29, lightness: 7),
            .blue: HSL(hue: -32, saturation: 19, lightness: -10)
        ])
    ]

    static let accents = Channel.allCases.map { c in
        ColorMix(c.rawValue.capitalized, c,
                 [c: HSL(saturation: c == .orange ? 15 : 32, lightness: c == .blue ? -9 : 6)], single: true)
    }

    func apply(to edit: inout Edit) {
        // Switching season replaces the mix. Color accents can be combined.
        if !single { edit.isolate = nil }
        if edit.colorMix == 0 { edit.colorMix = nil }
        for c in Channel.allCases where !single || c == focus { edit[c] = adjustments[c] ?? HSL() }
    }

    func matches(_ edit: Edit) -> Bool {
        single ? edit[focus] == adjustments[focus] : edit.channels == adjustments
    }
}
