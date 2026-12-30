import CoreImage
import Foundation

enum MaskKind: String, CaseIterable, Codable {
    case subject = "Subject", background = "Background", eyes = "Eyes"
    case linear = "Linear", radial = "Radial", brush = "Brush"
    var symbol: String {
        switch self {
        case .subject: return "person.crop.rectangle"
        case .background: return "mountain.2"
        case .eyes: return "eye"
        case .linear: return "rectangle.lefthalf.filled"
        case .radial: return "circle.dotted"
        case .brush: return "paintbrush.pointed"
        }
    }
    var smart: Bool { self == .subject || self == .background || self == .eyes }
}

enum MaskDial: String, Codable, CaseIterable {
    case exposure = "Exposure", highlights = "Highlights", shadows = "Shadows"
    case warmth = "Temperature", contrast = "Contrast", clarity = "Clarity"
    case texture = "Texture", dehaze = "Dehaze", saturation = "Saturation"
}

struct MaskStroke: Equatable, Codable {
    let path: [CGPoint]
    let diameter: Double
    let erase: Bool
}

struct LocalMask: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: MaskKind
    var title: String
    var start: CGPoint
    var end: CGPoint
    var values: [MaskDial: Double]
    var feather = 55.0
    var amount = 100.0
    var radius = 2.0
    var inverted = false
    var visible = true
    var strokes = [MaskStroke]()
    var spots = [CGPoint]()

    init(_ kind: MaskKind, _ title: String? = nil, start: CGPoint = CGPoint(x: 0.5, y: 0.5),
         end: CGPoint = CGPoint(x: 0.8, y: 0.5), values: [MaskDial: Double]? = nil) {
        self.kind = kind
        self.title = title ?? kind.rawValue
        self.start = start
        self.end = end
        switch kind {
        case .subject: self.values = [.exposure: 12, .shadows: 22, .texture: 24, .clarity: 10]
        case .background: self.values = [.exposure: -24, .saturation: -10]
        case .eyes: self.values = [.exposure: 32, .warmth: 18, .clarity: 36, .texture: 24]
        case .linear: self.feather = 100; self.values = [.exposure: -32, .highlights: -15]
        case .radial: self.values = [.exposure: 24, .warmth: 22]
        case .brush: self.values = [.exposure: 24]
        }
        if let values { self.values = values }
    }

    static func canopy(crop: Crop, size: CGSize) -> [LocalMask] {
        func at(_ x: Double, _ y: Double) -> CGPoint {
            crop.sourcePoint(for: CGPoint(x: x, y: y), input: size)
        }
        return [
            LocalMask(.background, "Deep greens", values: [.exposure: -22, .highlights: -25, .dehaze: 18, .saturation: 12]),
            LocalMask(.linear, "Forest floor", start: at(0.5, 0.08), end: at(0.5, 0.48),
                      values: [.exposure: -53, .shadows: -35, .warmth: -9]),
            LocalMask(.linear, "Sunlight", start: at(0.95, 0.91), end: at(0.35, 0.46),
                      values: [.exposure: 27, .warmth: 62, .highlights: -24, .clarity: -22]),
            LocalMask(.subject, values: [.exposure: -8, .contrast: 17, .shadows: 32, .texture: 42, .clarity: 22]),
            LocalMask(.eyes)
        ]
    }
}

extension LocalMask {
    func field(size: CGSize, vision: MaskVision?) -> CIImage {
        let box = CGRect(origin: .zero, size: size)
        let short = min(size.width, size.height)
        let black = CIImage(color: .black).cropped(to: box)
        func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }
        let a = p(start), b = p(end)
        let fade = min(1, max(0, feather / 100))
        func circle(_ center: CGPoint, _ r: Double) -> CIImage {
            let outer = max(1, r)
            return CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(cgPoint: center), "inputRadius0": outer * (1 - max(0.02, fade)),
                "inputRadius1": outer, "inputColor0": CIColor.white, "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: box) ?? black
        }
        func reverse(_ image: CIImage) -> CIImage {
            image.applyingFilter("CIColorInvert").cropped(to: box)
        }
        var field = black
        var available = true
        switch kind {
        case .subject, .background:
            if let matte = vision?.matte {
                field = matte.sized(size).clampedToExtent().applyingGaussianBlur(sigma: short * 0.006 * fade).cropped(to: box)
                if kind == .background { field = reverse(field) }
            } else { available = false }
        case .eyes:
            let points = spots.isEmpty ? (vision?.eyes ?? []) : spots.map { EyeSpot(point: $0, radius: 0.02) }
            available = !points.isEmpty
            for spot in points {
                let patch = circle(p(spot.point), spot.radius * short * radius / 2)
                field = patch.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: field])
            }
        case .radial:
            field = circle(a, hypot(a.x - b.x, a.y - b.y))
        case .linear:
            let blend = min(1, max(0.03, fade))
            func along(_ t: CGFloat) -> CIVector { CIVector(x: a.x + t * (b.x-a.x), y: a.y + t * (b.y-a.y)) }
            if hypot(a.x-b.x, a.y-b.y) > 0.1 {
                field = CIFilter(name: "CILinearGradient", parameters: [
                    "inputPoint0": along(0.5 - blend/2), "inputPoint1": along(0.5 + blend/2),
                    "inputColor0": CIColor.white, "inputColor1": CIColor.black
                ])?.outputImage?.cropped(to: box) ?? black
            }
        case .brush: available = !strokes.isEmpty
        }
        if let marks = corrections(size) {
            let soft = marks.clampedToExtent().applyingGaussianBlur(sigma: max(0.3, short * 0.009 * fade)).cropped(to: box)
            field = soft.composited(over: field)
            available = true
        }
        if inverted && available { field = reverse(field) }
        if amount < 100 {
            field = black.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: field, kCIInputTimeKey: max(0, amount / 100)
            ])
        }
        return field.cropped(to: box)
    }

    private func corrections(_ size: CGSize) -> CIImage? {
        guard !strokes.isEmpty else { return nil }
        let scale = min(1, 1800 / max(size.width, size.height))
        let w = max(1, Int(size.width * scale)), h = max(1, Int(size.height * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: ColorLab.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        func loc(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(w), y: p.y * CGFloat(h)) }
        for line in strokes {
            guard let first = line.path.first else { continue }
            let d = max(1, line.diameter * CGFloat(min(w,h)))
            let c: CGFloat = line.erase ? 0 : 1
            ctx.setStrokeColor(red: c, green: c, blue: c, alpha: 1)
            ctx.setFillColor(red: c, green: c, blue: c, alpha: 1)
            let origin = loc(first)
            if line.path.count == 1 {
                ctx.fillEllipse(in: CGRect(x: origin.x - d/2, y: origin.y - d/2, width: d, height: d))
            } else {
                ctx.setLineWidth(d)
                ctx.beginPath()
                ctx.move(to: origin)
                for point in line.path.dropFirst() { ctx.addLine(to: loc(point)) }
                ctx.strokePath()
            }
        }
        return ctx.makeImage().map { CIImage(cgImage: $0).sized(size) }
    }
}
