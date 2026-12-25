import UIKit
import CoreImage

extension Ink {
    var color: UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    var foreground: UIColor { [.olive, .charcoal, .blue, .poppy].contains(self) ? .white : .black }
}

extension Lettering {
    func font(_ size: CGFloat) -> UIFont {
        let name: String
        switch self {
        case .serif: name = "Georgia"
        case .italic: name = "Georgia-Italic"
        case .sans: return .systemFont(ofSize: size, weight: .medium)
        case .mono: return .monospacedSystemFont(ofSize: size, weight: .medium)
        case .bold: return .systemFont(ofSize: size, weight: .black)
        case .script: name = "SnellRoundhand-Bold"
        }
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size)
    }
}

struct Seed {
    private var value: UInt64 = 6937
    mutating func next() -> CGFloat {
        value = value &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(value >> 32) / CGFloat(UInt32.max)
    }
}

// Rectangles in normalized, top-left print coordinates.
struct PrintSlot {
    var rect: CGRect
    var angle: Double = 0
    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ angle: Double = 0) {
        self.rect = CGRect(x: x, y: y, width: w, height: h)
        self.angle = angle
    }
    static func slots(_ layout: Layout) -> [PrintSlot] {
        switch layout {
        case .white: return [PrintSlot(0.045, 0.045, 0.91, 0.91)]
        case .instant: return [PrintSlot(0.052, 0.043, 0.896, 0.79)]
        case .negative: return [PrintSlot(0.04, 0.08, 0.92, 0.84)]
        case .film: return [PrintSlot(0.09, 0.02, 0.89, 0.96)]
        case .stamp: return [PrintSlot(0.05, 0.045, 0.9, 0.84)]
        case .gallery: return [PrintSlot(0.12, 0.09, 0.76, 0.72)]
        case .spread: return [PrintSlot(0.034, 0.034, 0.932, 0.455), PrintSlot(0.034, 0.511, 0.932, 0.455)]
        case .triptych: return (0..<3).map { PrintSlot(0.045, 0.035 + 0.315 * CGFloat($0), 0.91, 0.30) }
        case .contact: return (0..<4).map { i in
            PrintSlot(0.033 + 0.48 * CGFloat(i % 2), 0.035 + 0.48 * CGFloat(i / 2), 0.453, 0.45)
        }
        case .polaroids: return [PrintSlot(0.105, 0.076, 0.63, 0.44, 0.11), PrintSlot(0.26, 0.475, 0.63, 0.44, -0.09)]
        case .tape: return [PrintSlot(0.07, 0.07, 0.86, 0.86)]
        default: return []
        }
    }
}

enum Artwork {
    // Transparent lettering and textures are drawn once per recipe, not per video frame.
    static func overlay(_ edit: Edit, size: CGSize, date: Date) -> CIImage? {
        let design = edit.design
        let hasTexture = [Dial.dust, .scratches, .leak, .paper, .blinds, .scanlines].contains { edit[$0] > 0 }
        guard hasTexture || !design.text.isEmpty || design.layout != .plain else { return nil }
        let scale = min(1, 3072 / max(size.width, size.height))
        let surface = CGSize(width: max(1, round(size.width * scale)), height: max(1, round(size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let bitmap = UIGraphicsImageRenderer(size: surface, format: format).image { renderer in
            let context = renderer.cgContext
            let box = CGRect(origin: .zero, size: surface)
            if hasTexture { texture(edit, context, box) }
            decorate(design, context, box, date)
        }
        guard let cg = bitmap.cgImage else { return nil }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: size.width / surface.width,
                                                                     y: size.height / surface.height))
    }

    static func texture(_ edit: Edit, _ ctx: CGContext, _ rect: CGRect) {
        let w = rect.width, h = rect.height, u = min(w, h) / 1000
        var seed = Seed()
        ctx.saveGState()
        if edit[.dust] > 0 {
            for i in 0..<1100 {
                let r = (0.4 + pow(seed.next(), 6) * 3.5) * u
                let alpha = (0.15 + seed.next() * 0.8) * edit[.dust] / 100
                ctx.setFillColor((i % 5 == 0 ? UIColor.black : UIColor.white).withAlphaComponent(alpha).cgColor)
                ctx.fillEllipse(in: CGRect(x: seed.next() * w, y: seed.next() * h, width: 1.3 * r, height: r))
            }
        }
        if edit[.scratches] > 0 {
            for _ in 0..<48 {
                let x = seed.next() * w, y = seed.next() * h
                ctx.setStrokeColor(UIColor.white.withAlphaComponent((0.2 + 0.45 * seed.next()) * edit[.scratches] / 100).cgColor)
                ctx.setLineWidth((0.35 + seed.next() * 1.6) * u)
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addQuadCurve(to: CGPoint(x: x + seed.next() * 8 * u, y: y + h * seed.next() * 0.32),
                                 control: CGPoint(x: x - seed.next() * 9 * u, y: y + 42 * u))
                ctx.strokePath()
            }
        }
        if edit[.paper] > 0 {
            ctx.setFillColor(UIColor(red: 0.98, green: 0.84, blue: 0.65, alpha: edit[.paper] * 0.002).cgColor)
            ctx.fill(rect)
            for _ in 0..<8500 {
                let x = seed.next() * w, y = seed.next() * h
                ctx.setStrokeColor((seed.next() > 0.35 ? UIColor.white : UIColor.brown)
                    .withAlphaComponent(edit[.paper] / 430).cgColor)
                ctx.setLineWidth((seed.next() + 0.4) * u)
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: x + 12 * u * (seed.next() - 0.5), y: y + 8 * u * seed.next()))
                ctx.strokePath()
            }
        }
        if edit[.blinds] > 0 {
            ctx.saveGState()
            ctx.translateBy(x: w / 2, y: h / 2)
            ctx.rotate(by: -0.46)
            ctx.setFillColor(UIColor.black.withAlphaComponent(edit[.blinds] / 195).cgColor)
            for i in -12...12 {
                ctx.fill(CGRect(x: -w - h, y: CGFloat(i) * max(w, h) / 8, width: 2 * (w + h), height: max(w, h) / 16))
            }
            ctx.restoreGState()
        }
        if edit[.leak] > 0 {
            let alpha = edit[.leak] / 100
            let colors = [UIColor(red: 1, green: 0.91, blue: 0.56, alpha: 0.96 * alpha).cgColor,
                          UIColor(red: 1, green: 0.3, blue: 0.06, alpha: 0.68 * alpha).cgColor,
                          UIColor(red: 1, green: 0, blue: 0.14, alpha: 0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: ColorLab.space, colors: colors, locations: [0, 0.36, 1]) {
                let center = CGPoint(x: -w * 0.04, y: h * 0.73)
                ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                       endRadius: w * 0.69, options: [])
            }
        }
        if edit[.scanlines] > 0 {
            ctx.setFillColor(UIColor.black.withAlphaComponent(edit[.scanlines] / 225).cgColor)
            for i in 0..<240 {
                ctx.fill(CGRect(x: 0, y: CGFloat(i) * h / 240, width: w, height: h / 580))
            }
        }
        ctx.restoreGState()
    }

    private static func decorate(_ d: Design, _ ctx: CGContext, _ rect: CGRect, _ date: Date) {
        let w = rect.width, h = rect.height, u = min(w, h) / 1000
        let mat = d.mat.color, type = d.mat.foreground
        func fill(_ color: UIColor, _ box: CGRect) { ctx.setFillColor(color.cgColor); ctx.fill(box) }
        func line(_ color: UIColor, _ width: CGFloat) -> UIBezierPath {
            color.setStroke()
            let path = UIBezierPath()
            path.lineWidth = width
            return path
        }
        func label(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, face: Lettering,
                   color: UIColor, shadow: Bool = false, limit: CGFloat = 0.92) {
            guard !text.isEmpty else { return }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping
            var attrs: [NSAttributedString.Key: Any] = [.font: face.font(size), .foregroundColor: color,
                                                         .paragraphStyle: paragraph]
            if shadow {
                let drop = NSShadow()
                let edge = color == .black || color == Ink.charcoal.color || color == Ink.blue.color ||
                    color == Ink.olive.color ? UIColor.white : UIColor.black
                drop.shadowOffset = CGSize(width: 0, height: 2 * u)
                drop.shadowBlurRadius = 5 * u
                drop.shadowColor = edge.withAlphaComponent(0.84)
                attrs[.shadow] = drop
                attrs[.strokeWidth] = -2.0
                attrs[.strokeColor] = edge.withAlphaComponent(0.56)
            }
            let width = w * limit
            let string = text as NSString
            let bounds = string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
            let boxWidth = min(width, ceil(bounds.width) + 3 * u)
            let boxHeight = min(h, ceil(bounds.height) + 5 * u)
            let px = max(0, min(w - boxWidth, x * w - boxWidth / 2))
            let py = max(0, min(h - boxHeight, y * h - boxHeight / 2))
            string.draw(with: CGRect(x: px, y: py, width: boxWidth, height: boxHeight),
                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd  MM  ''yy"
        let stamp = formatter.string(from: date)
        switch d.layout {
        case .negative:
            for i in 0..<12 {
                for y in [0.019, 0.945] {
                    let box = CGRect(x: (CGFloat(i) + 0.25) * w / 12, y: y * h, width: w / 24, height: h * 0.036)
                    type.withAlphaComponent(0.88).setFill()
                    UIBezierPath(roundedRect: box, cornerRadius: 4 * u).fill()
                }
            }
        case .film:
            for i in 0..<6 {
                type.setFill()
                let hole = CGRect(x: w * 0.013, y: (CGFloat(i) + 0.28) * h / 6, width: w * 0.056, height: h * 0.07)
                UIBezierPath(roundedRect: hole, cornerRadius: 9 * u).fill()
            }
        case .cinema:
            fill(mat, CGRect(x: 0, y: 0, width: w, height: h * 0.105))
            fill(mat, CGRect(x: 0, y: h * 0.895, width: w, height: h * 0.105))
        case .viewfinder:
            let path = line(mat, 4 * u)
            for x in [CGFloat(0.07), 0.93] {
                for y in [CGFloat(0.07), 0.93] {
                    path.move(to: CGPoint(x: x * w, y: (y < 0.5 ? y + 0.06 : y - 0.06) * h))
                    path.addLine(to: CGPoint(x: x * w, y: y * h))
                    path.addLine(to: CGPoint(x: (x < 0.5 ? x + 0.07 : x - 0.07) * w, y: y * h))
                }
            }
            path.move(to: CGPoint(x: w / 2 - 22 * u, y: h / 2))
            path.addLine(to: CGPoint(x: w / 2 + 22 * u, y: h / 2))
            path.move(to: CGPoint(x: w / 2, y: h / 2 - 22 * u))
            path.addLine(to: CGPoint(x: w / 2, y: h / 2 + 22 * u))
            path.stroke()
        case .stamp:
            label(stamp, x: 0.78, y: 0.943, size: 27 * u, face: .mono, color: type)
            fill(type, CGRect(x: w * 0.05, y: h * 0.944, width: 0.44 * w, height: 1.3 * u))
        case .cover:
            fill(mat, CGRect(x: 0.07 * w, y: 0.2 * h, width: 0.86 * w, height: 2.5 * u))
            label("VOL. 01", x: 0.16, y: 0.23, size: 24 * u, face: .mono, color: mat)
            label(stamp, x: 0.82, y: 0.23, size: 24 * u, face: .mono, color: mat)
        case .circle, .arch:
            mat.setFill()
            let mask = UIBezierPath(rect: rect)
            mask.usesEvenOddFillRule = true
            if d.layout == .circle {
                let side = min(w, h) * 0.86
                mask.append(UIBezierPath(ovalIn: CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)))
            } else {
                let box = rect.insetBy(dx: w * 0.08, dy: h * 0.062)
                let r = min(box.width, box.height) / 2
                mask.append(UIBezierPath(roundedRect: box, byRoundingCorners: [.topLeft, .topRight],
                                         cornerRadii: CGSize(width: r, height: r)))
            }
            mask.fill()
        case .torn:
            var seed = Seed()
            for edge in [CGFloat(0), h] {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: edge))
                for i in 0...190 {
                    let offset = (0.03 + 0.017 * seed.next() + 0.012 * sin(CGFloat(i) * 0.13)) * h
                    path.addLine(to: CGPoint(x: CGFloat(i) * w / 190, y: edge == 0 ? offset : h - offset))
                }
                path.addLine(to: CGPoint(x: w, y: edge))
                mat.setFill()
                path.fill()
            }
        case .tape:
            for n in [CGFloat(0.071), 0.929] {
                ctx.saveGState()
                ctx.translateBy(x: n * w, y: n * h)
                ctx.rotate(by: -.pi / 4)
                fill(UIColor(red: 0.88, green: 0.80, blue: 0.64, alpha: 0.78),
                     CGRect(x: -0.15 * w, y: -0.025 * h, width: w * 0.30, height: h * 0.05))
                ctx.restoreGState()
            }
        case .vhs:
            label("PLAY  ▶", x: 0.18, y: 0.10, size: 47 * u, face: .mono, color: mat, shadow: true)
            label(stamp, x: 0.76, y: 0.91, size: 43 * u, face: .mono, color: mat, shadow: true)
        case .date:
            label(stamp, x: 0.75, y: 0.91, size: 51 * u, face: .mono, color: mat, shadow: true)
        default: break
        }
        if let series = d.series { series.draw(on: ctx, in: rect, design: d) }
        label(d.text, x: d.x, y: d.y, size: min(w, h) * d.size / 100, face: d.face, color: d.ink.color, shadow: d.shadow)
    }
}
