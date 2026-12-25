import Foundation

struct LookPicks {
    let title: String
    let looks: [Look]
    private let meter: PhotoMeter?

    init(_ reading: PhotoMeter?) {
        meter = reading
        let scene = reading?.scene
        let colors = scene?.colors ?? [:]
        let names: [String]
        if scene?.focus == .face {
            title = "Picks for portraits"
            names = ["Apricot", "Capri", "Muse", "Roma", "Petal", "Graphite"]
        } else if let reading, reading.key < 0.30 {
            title = "Picks for low light"
            names = ["Fresco", "Apricot", "Notte", "Chrome", "Capri", "Silver"]
        } else if (scene?.sky ?? 0) > 0.075 || (colors[.aqua] ?? 0) > 0.12 {
            title = "Picks for water and sky"
            names = ["Lido", "Riviera", "Capri", "Salt", "Marine", "Procida"]
        } else if (colors[.green] ?? 0) > 0.12 {
            title = "Picks for greenery"
            names = ["Oliva", "Riviera", "Grove", "Capri", "Honey", "Ink"]
        } else if (colors[.orange] ?? 0) + (colors[.red] ?? 0) > 0.24 {
            title = "Picks for warm colors"
            names = ["Roma", "Apricot", "Caffè", "Muse", "Fresco", "Corallo"]
        } else if let reading, reading.highlights > 0.94 {
            title = "Picks for bright light"
            names = ["Roma", "Procida", "Lido", "Velvet", "Marine", "Silver"]
        } else {
            title = "Everyday picks"
            names = ["Riviera", "Roma", "Apricot", "Capri", "Oliva", "Chrome"]
        }
        looks = names.map(Look.named)
    }

    // Offer a starting point with headroom when the photo is already vivid
    // or contrasty. The regular Intensity rail always has the last word.
    func amount(_ look: Look) -> Double {
        guard let meter else { return 80 }
        let contrast = max(0, meter.range - 0.62) * max(0, look.contrast - 1)
        let color = max(0, meter.chroma - 0.16) * max(0, look.saturation - 0.90)
        let cast = meter.scene?.focus == .face ? abs(look.warmth) * 160 : 0
        let darker = meter.key < 0.3 && look.light < 0 ? 16.0 : 0
        let value = 87 - contrast * 180 - color * 165 - cast - darker
        return max(42, value.rounded())
    }
}
