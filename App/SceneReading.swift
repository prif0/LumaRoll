import CoreImage
import Vision

extension PreviewEngine {
    static func levelAngle(_ transform: CGAffineTransform) -> Double? {
        let inverse = transform.inverted()
        let degrees = atan2(inverse.b, inverse.a) * 180 / .pi
        guard degrees.isFinite && abs(degrees) <= 25 else { return nil }
        return (degrees * 10).rounded() / 10
    }

    func horizon(_ input: CIImage, crop: Crop) throws -> Double? {
        var neutral = crop
        neutral.angle = 0
        let frame = RenderPlan(edit: Edit(crop: neutral), input: input.extent.size).crop(input)
        let request = VNDetectHorizonRequest()
        let handler = VNImageRequestHandler(cgImage: try Images.bitmap(frame), options: [:])
        try handler.perform([request])
        guard let result = request.results?.first, result.confidence > 0.45 else { return nil }
        return Self.levelAngle(result.transform)
    }
}

extension Studio {
    func level() async {
        guard let source, let project = current else { return }
        pausePlayback()
        let proposed = try? await PreviewEngine.shared.horizon(source, crop: project.edit.crop)
        guard current?.id == project.id, edit.crop == project.edit.crop else { return }
        guard let proposed else { flash("No clear horizon · use Angle"); return }
        change { $0.crop.angle = proposed }
        flash(proposed == 0 ? "Already level" : "Horizon leveled")
    }
}

struct SceneReading: Codable, Equatable {
    enum Focus: String, Codable { case face, attention, center }
    let focus: Focus
    let box: CGRect
    let subject, sky, shadows: Double
    let colors: [Channel: Double]
    var daylight: Daylight?
    static let middle = CGRect(x: 0.26, y: 0.24, width: 0.48, height: 0.52)

    // Vision uses normalized coordinates with a lower-left origin, like Core Image.
    // Vision can block while iOS prepares its resources. Keep one request in
    // flight and keep measuring light and color even when it is unavailable.
    private static let visionSlot = DispatchSemaphore(value: 1)
    private final class Detection: @unchecked Sendable {
        let ready = DispatchSemaphore(value: 0)
        // Published once by the worker and read only after a successful wait.
        var result: (Focus, CGRect) = (.center, SceneReading.middle)
    }

    private static func locate(_ image: CIImage) -> (Focus, CGRect) {
        guard let bitmap = try? Images.bitmap(image),
              visionSlot.wait(timeout: .now()) == .success else { return (.center, middle) }
        let detection = Detection()
        DispatchQueue.global(qos: .userInitiated).async {
            detection.result = detect(bitmap)
            visionSlot.signal()
            detection.ready.signal()
        }
        guard detection.ready.wait(timeout: .now() + 2.5) == .success else { return (.center, middle) }
        return detection.result
    }

    private static func detect(_ bitmap: CGImage) -> (Focus, CGRect) {
        let handler = VNImageRequestHandler(cgImage: bitmap, options: [:])
        let faces = VNDetectFaceRectanglesRequest()
        if (try? handler.perform([faces])) != nil,
           let face = faces.results?.filter({ $0.confidence > 0.60 }).max(by: {
               $0.boundingBox.width < $1.boundingBox.width
           }), face.boundingBox.width > 0.045 {
            return (.face, face.boundingBox)
        }
        let attention = VNGenerateAttentionBasedSaliencyImageRequest()
        if (try? handler.perform([attention])) != nil,
           let region = attention.results?.first?.salientObjects?.first?.boundingBox,
           region.width > 0.05, region.height > 0.05, region.width * region.height < 0.85 {
            return (.attention, region)
        }
        return (.center, middle)
    }

    // A Vision attention proposal can be broad or center-biased. Within and
    // around it, favor coherent local detail over a flat sky or backdrop.
    static func refine(_ box: CGRect, luminance: [Double], side: Int) -> CGRect {
        var weight = 0.0, sumX = 0.0, sumY = 0.0
        for row in 1..<(side - 1) {
            for col in 1..<(side - 1) {
                let i = row * side + col
                let l = luminance[i]
                guard l >= 0 else { continue }
                let x = (Double(col) + 0.5) / Double(side)
                let y = 1 - (Double(row) + 0.5) / Double(side)
                let dx = (x - box.midX) / max(0.18, box.width)
                let dy = (y - box.midY) / max(0.18, box.height)
                let gradient = abs(l - luminance[i-1]) + abs(l - luminance[i-side])
                guard gradient > 0.045, luminance[i-1] >= 0, luminance[i-side] >= 0 else { continue }
                let strength = min(0.32, gradient - 0.045) * exp(-2.5 * (dx*dx + dy*dy))
                weight += strength
                sumX += x * strength
                sumY += y * strength
            }
        }
        guard weight > 1.5 else { return box }
        let x = box.minX + 0.65 * (sumX / weight - box.midX)
        let y = box.minY + 0.65 * (sumY / weight - box.midY)
        return CGRect(x: max(0, min(1 - box.width, x)), y: max(0, min(1 - box.height, y)),
                      width: box.width, height: box.height)
    }

    static func measure(_ image: CIImage) -> SceneReading {
        let (focus, proposal) = locate(image)
        let side = 72
        let sample = image.sized(CGSize(width: side, height: side))
        var bytes = [UInt8](repeating: 0, count: 4 * side * side)
        bytes.withUnsafeMutableBytes {
            Images.context.render(sample, toBitmap: $0.baseAddress!, rowBytes: 4 * side,
                                  bounds: sample.extent, format: .RGBA8, colorSpace: ColorLab.space)
        }
        var weight = [Channel: Double]()
        var luminance = [Double](repeating: -1, count: side * side)
        var total = 0.0, low = 0.0, subject = 0.0, count = 0.0, sky = 0.0
        for i in 0..<(side * side) {
            let j = i * 4
            guard bytes[j+3] > 240 else { continue }
            // Convert the bitmap's top row to Vision's upper edge (y = 1).
            let y = 1 - (Double(i / side) + 0.5) / Double(side)
            let r = Double(bytes[j]) / 255, g = Double(bytes[j+1]) / 255, b = Double(bytes[j+2]) / 255
            let l = 0.213 * r + 0.715 * g + 0.072 * b
            total += 1
            if l < 0.23 { low += 1 }
            luminance[i] = l
            let high = max(r,g,b), d = high - min(r,g,b)
            guard d > 0.065, l > 0.045, l < 0.94 else { continue }
            guard let c = Channel.closest(r, g, b) else { continue }
            if y > 0.62 && (c == .blue || c == .aqua) { sky += 1 }
            weight[c, default: 0] += min(1, d * 5)
        }
        let box = focus == .attention ? refine(proposal, luminance: luminance, side: side) : proposal
        for (i, l) in luminance.enumerated() where l >= 0 {
            let x = (Double(i % side) + 0.5) / Double(side)
            let y = 1 - (Double(i / side) + 0.5) / Double(side)
            if box.contains(CGPoint(x: x, y: y)) { subject += l; count += 1 }
        }
        return SceneReading(focus: focus, box: box, subject: count == 0 ? 0.46 : subject/count,
                            sky: sky/max(1,total), shadows: low/max(1,total),
                            colors: weight.mapValues { $0/max(1,total) },
                            daylight: Daylight.measure(luminance, side: side))
    }
}

extension PhotoMeter {
    static func analyze(_ image: CIImage) -> PhotoMeter {
        var reading = read(image)
        reading.scene = SceneReading.measure(image)
        return reading
    }
}

extension Edit {
    var needsMeter: Bool { autoTone != nil || self[.subject] != 0 }

    // Resolve once for the current image. The UI and renderer use this exact edit.
    // User overrides are absolute, including zero. Other controls adapt when pasted.
    func resolved(using meter: PhotoMeter?) -> Edit {
        guard let auto = autoTone, let manual = auto.manual, let meter else { return self }
        var result = self
        result.autoTone = nil
        let look = Look.named(self.look)
        let intensity = ColorLab.clamp((auto.amount ?? 100) / 100)
        if intensity == 0 { return result }
        let strength = amount / 100
        let scene = meter.scene
        let bias = (look.light + 0.42 * look.lift + 0.12 * look.warmth) * strength
        let delta = 0.46 - meter.key - bias
        let lowLight = auto.lowLight == true
        let rescue = lowLight ? min(1, max(0, (0.46 - meter.key) / 0.30)) : 0
        let light: Double = auto.light == .lighter ? 1 : (auto.light == .darker ? -1 : 0)
        let punch: Double = auto.character == .bold ? 1 : (auto.character == .soft ? -1 : 0)
        let white = max(0, meter.highlights - 0.73)
        let dark = scene?.shadows ?? max(0, delta)
        let base = min(26, max(-20, delta * 84))
        let ev = base + light * 20 + rescue * (42 - 72 * white)
        func adjust(_ dial: Dial, _ value: Double) {
            if !manual.dials.contains(dial) { result[dial] = self[dial] + (value * intensity).rounded() }
        }
        adjust(.exposure, ev)
        adjust(.shadows, min(48, dark * 24 + rescue * 24) + light * 11 - punch * 11)
        adjust(.highlights, -white * 70 - max(0, ev) * (0.12 + white) + punch * 7)
        adjust(.blacks, -dark * 5 - punch * 4 - rescue * 5)
        // Contrast acts in linear light. A small pivot correction keeps dark
        // textures visible in Bold and prevents gray blacks in Soft.
        let contrast = min(2, max(-2, (0.68 - meter.range) * 6)) + punch * 3
        adjust(.contrast, contrast)
        adjust(.brightness, contrast.rounded() * 0.68)
        adjust(.vibrance, min(16, max(-8, (0.24 - meter.chroma) * 65)) + punch * 9)
        adjust(.saturation, punch * 4 - rescue * 3)
        if let scene {
            if auto.landscape == true, crop == Crop(), scene.focus != .face, scene.sky >= 0.055,
               let daylight = scene.daylight, daylight.gap > 0.14, daylight.upper > 0.52 {
                adjust(.sky, daylight.sky * 0.65)
                adjust(.foreground, daylight.foreground * 0.65)
                if result.splitHeight == nil { result.splitHeight = daylight.position }
            }
            let fill = (meter.key - scene.subject) * 62 + (0.44 - scene.subject) * 24
            let confidence = scene.focus == .center ? 0.45 : 1.0
            adjust(.subject, min(36, max(-16, fill + rescue * 10)) * confidence)
            for (c, weight) in scene.colors where weight > 0.012 && !manual.colors.contains(c) {
                var hsl = self[c]
                let skin = scene.focus == .face && (c == .red || c == .orange)
                let sky = scene.sky > 0.05 && (c == .blue || c == .aqua)
                let chroma = min(10, max(-9, (0.29 - meter.chroma) * 54))
                let boost = skin ? -5 : chroma + punch * 8 + (sky ? 9 : 2)
                let lift = skin ? 6 : (sky ? -6 : min(6, max(-5, delta * 18)) + 2)
                let shift: Double = sky ? -6 : (c == .green ? -5 : 0)
                hsl.hue = min(100, max(-100, hsl.hue + (shift * intensity).rounded()))
                hsl.saturation = min(100, max(-100, hsl.saturation + (boost * intensity).rounded()))
                hsl.lightness = min(100, max(-100, hsl.lightness + (lift * intensity).rounded()))
                result[c] = hsl
            }
        }
        return result
    }
}
