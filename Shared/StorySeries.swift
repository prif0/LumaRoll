import UIKit
import CoreImage

enum StorySeries: String, CaseIterable, Codable, Identifiable {
    case voyage = "Postcards", night = "Darkroom", issue = "Editorial", journal = "Scrapbook"
    case summer = "Sun club", moon = "Orbit", flower = "Bloom", grid = "Blueprint"
    case minimal = "Minimal", analog = "Analog"
    var id: String { rawValue }

    struct Setting {
        let mat: Ink
        let detail: Ink
        let type: Lettering
        let captions: [String]
        init(_ mat: Ink, _ detail: Ink, _ type: Lettering, _ titles: String) {
            self.mat = mat
            self.detail = detail
            self.type = type
            self.captions = titles.components(separatedBy: " / ")
        }
    }
    var setting: Setting {
        switch self {
        case .voyage:
            return Setting(.cream, .poppy, .italic,
                "From here / A little getaway / Southbound / Lost in transit / The long way home / Off the coast / Wish you were here / VOYAGE / Two stops / Day trip / A weekend away / On the road / A view from here / The old town / Take me back / Letters home")
        case .night:
            return Setting(.charcoal, .butter, .mono,
                "FRAME 01 / Night study / CONTACT 07 / 8 MM / LAST SHOW / STILL LIFE / DARKROOM / NOIR / Before + after / Development / Index 24 / Night shift / Aperture / Low light / Test print / SILVER PRINT")
        case .issue:
            return Setting(.white, .charcoal, .serif,
                "In focus / Off duty / The archive / Behind the scenes / A short film / Field notes / Dispatch / ÉDITION / Side by side / Three studies / The collection / Still stories / Perspective / Form & light / The review / Plate one")
        case .journal:
            return Setting(.blush, .blue, .script,
                "A good day / Dear diary / Little things / Memories / Lately / Today / With love / Journal / You and me / My week / Life lately / Keep forever / Close to home / Here and now / Found paper / Made by hand")
        case .summer:
            return Setting(.butter, .poppy, .bold,
                "DAYLIGHT / Golden hour / NOON / ON REPEAT / Summer nights / POOLSIDE / Out of office / SOL / Then & now / Three days / SUN CLUB / High summer / Solar / BEACH CLUB / Endless days / Hot print")
        case .moon:
            return Setting(.blue, .lilac, .sans,
                "Blue hour / A quiet night / LUNAR / Galaxy / Nightfall / Focus / After hours / ORBIT / Phases / Three moons / Constellation / Sky study / Eclipse / Under the sky / Starlight / Nocturne")
        case .flower:
            return Setting(.mint, .poppy, .italic,
                "In bloom / Little joys / Wildflower / The garden / Spring light / Morning / Love notes / Flora / Together / Growing / Pressed petals / Field trip / A small world / Open air / Picked today / Botanical study")
        case .grid:
            return Setting(.blue, .mint, .mono,
                "PLATE 01 / Test study / SERIAL 135 / Camera roll / IN MOTION / Section A / Record / PLAN / Pair 02 / Triplicate / GRID 04 / Cut & paste / Detail / Elevation / Rough cut / Work print")
        case .minimal:
            return Setting(.white, .olive, .sans,
                "Pause / Today / Film notes / Found light / Still / In view / A moment / FORMA / Pair / Rhythm / Four frames / Layers / Light / Threshold / Slow days / Study 01")
        case .analog:
            return Setting(.charcoal, .poppy, .mono,
                "REWIND / Time capsule / ASA 400 / TAPE 01 / Home movie / REC / Date unknown / PLAY / Side A + B / Scene select / All takes / Outtakes / Lens / Fade in / Cut here / End credits")
        }
    }

    // A series-specific print mark stays independent of the editable title and photo grade.
    func draw(on ctx: CGContext, in rect: CGRect, design: Design) {
        let w = rect.width, h = rect.height
        let unit = min(w, h) / 1000
        let accent = setting.detail.color
        let bright = design.mat.foreground
        let right = design.layout != .arch
        let x = right ? 0.858 * w : 0.143 * w
        let y = (design.layout == .cover || design.y < 0.35) ? h * 0.82 : h * 0.146
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: unit, y: unit)
        func circle(_ radius: CGFloat, fill: UIColor? = nil) {
            let box = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
            if let fill { ctx.setFillColor(fill.cgColor); ctx.fillEllipse(in: box) }
            else { ctx.strokeEllipse(in: box) }
        }
        func segment(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: endX, y: endY))
            ctx.strokePath()
        }
        func number(_ value: String, size: CGFloat, color: UIColor) {
            let font = Lettering.mono.font(size)
            let attr: [NSAttributedString.Key:Any] = [.font: font, .foregroundColor: color]
            let dim = (value as NSString).size(withAttributes: attr)
            (value as NSString).draw(at: CGPoint(x: -dim.width / 2, y: -dim.height / 2), withAttributes: attr)
        }
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(4)
        switch self {
        case .voyage:
            ctx.rotate(by: -0.22)
            circle(60)
            circle(52)
            number("VIA", size: 29, color: accent)
            for i in -1...1 {
                let offset = CGFloat(i) * 14
                ctx.move(to: CGPoint(x: -142, y: offset))
                ctx.addCurve(to: CGPoint(x: -40, y: offset), control1: CGPoint(x: -105, y: offset + 17),
                             control2: CGPoint(x: -93, y: offset - 23))
                ctx.strokePath()
            }
        case .night:
            for i in 0..<4 {
                let cx = CGFloat(i) * 25 - 47
                ctx.setFillColor(accent.withAlphaComponent(CGFloat(i + 1) / 4).cgColor)
                ctx.fill(CGRect(x: cx, y: -26, width: 21, height: 52))
            }
        case .issue:
            ctx.setFillColor(design.mat.color.cgColor)
            ctx.fill(CGRect(x: -52, y: -49, width: 104, height: 98))
            number("Nº 1", size: 27, color: bright)
            ctx.setStrokeColor(bright.cgColor)
            ctx.setLineWidth(1.7)
            segment(-37, 22, 37, 22)
        case .journal:
            ctx.setLineCap(.round)
            ctx.rotate(by: 0.14)
            ctx.setLineWidth(8)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: -38, y: -8))
            path.addCurve(to: CGPoint(x: 48, y: 32), controlPoint1: CGPoint(x: -27, y: -147),
                          controlPoint2: CGPoint(x: 22, y: 118))
            path.addCurve(to: CGPoint(x: -73, y: 22), controlPoint1: CGPoint(x: 121, y: -67),
                          controlPoint2: CGPoint(x: -92, y: -36))
            path.addLine(to: CGPoint(x: -32, y: 36))
            path.addLine(to: CGPoint(x: -56, y: 58))
            accent.setStroke()
            path.lineWidth = 6
            path.stroke()
        case .summer:
            circle(34, fill: accent)
            for _ in 0..<14 { ctx.setLineWidth(7); segment(42, 0, 65, 0); ctx.rotate(by: .pi / 7) }
        case .moon:
            ctx.setStrokeColor(accent.cgColor)
            ctx.rotate(by: -0.41)
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: CGRect(x: -78, y: -26, width: 156, height: 52))
            circle(35, fill: accent)
            ctx.translateBy(x: 69, y: 10)
            circle(8, fill: .white)
        case .flower:
            for _ in 0..<7 {
                ctx.setFillColor(accent.cgColor)
                ctx.fillEllipse(in: CGRect(x: -17, y: -65, width: 34, height: 53))
                ctx.rotate(by: 2 * .pi / 7)
            }
            circle(20, fill: Ink.butter.color)
        case .grid:
            ctx.setLineWidth(2)
            for i in -3...3 {
                let t = CGFloat(i) * 18
                segment(t, -54, t, 54)
                segment(-54, t, 54, t)
            }
            ctx.setLineWidth(6)
            circle(38)
        case .minimal:
            ctx.setStrokeColor(bright.cgColor)
            ctx.setLineWidth(2)
            segment(0, -43, 0, 43)
            segment(-43, 0, 43, 0)
        case .analog:
            circle(17, fill: accent)
            ctx.translateBy(x: -68, y: 0)
            number("REC", size: 32, color: .white)
        }
    }
}
