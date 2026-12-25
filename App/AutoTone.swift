import CoreImage
import Foundation

struct AutoTone: Codable, Equatable {
    enum Light: String, CaseIterable, Codable {
        case darker = "Darker", balanced = "Balanced", lighter = "Lighter"
    }
    enum Character: String, CaseIterable, Codable {
        case soft = "Soft", natural = "Natural", bold = "Bold"
    }
    var light: Light = .balanced
    var character: Character = .natural
    var lowLight: Bool?
    var amount: Double?
    // Older saved edits decode this flag as nil and keep their original rendering.
    var landscape: Bool? = true
    struct Manual: Codable, Equatable {
        var dials = Set<Dial>()
        var colors = Set<Channel>()
    }
    // Missing in version 1.2. Preserve its curve until the user opens Auto again.
    var manual: Manual? = Manual()
}

// Measured on the original, never a previously processed frame. The meter stays
// with the project, so copying a recipe to another image does not copy its exposure.
struct PhotoMeter: Codable, Equatable {
    let key: Double
    let range: Double
    let chroma: Double
    let highlights: Double
    var scene: SceneReading?

    static func read(_ image: CIImage) -> PhotoMeter {
        let n = 80
        var raw = [UInt8](repeating: 0, count: n * n * 4)
        let sample = image.sized(CGSize(width: n, height: n))
        raw.withUnsafeMutableBytes { bytes in
            Images.context.render(sample, toBitmap: bytes.baseAddress!, rowBytes: n * 4,
                                  bounds: sample.extent, format: .RGBA8, colorSpace: ColorLab.space)
        }
        var histogram = [Int](repeating: 0, count: 256)
        var sum = 0.0, count = 0, color = 0.0
        for i in stride(from: 0, to: raw.count, by: 4) where raw[i + 3] > 220 {
            let a = Double(raw[i + 3])
            let r = Double(raw[i]) / a, g = Double(raw[i+1]) / a, b = Double(raw[i+2]) / a
            let l = ColorLab.clamp(0.213 * r + 0.715 * g + 0.072 * b)
            histogram[Int(l * 255)] += 1
            sum += l
            color += max(r,g,b) - min(r,g,b)
            count += 1
        }
        guard count > 0 else { return PhotoMeter(key: 0.48, range: 0.7, chroma: 0.22, highlights: 0.9) }
        func percentile(_ fraction: Double) -> Double {
            var total = 0
            for (bin, frequency) in histogram.enumerated() {
                total += frequency
                if Double(total) >= fraction * Double(count) { return Double(bin) / 255 }
            }
            return 1
        }
        return PhotoMeter(key: 0.6 * sum / Double(count) + 0.4 * percentile(0.50),
                          range: percentile(0.95) - percentile(0.05),
                          chroma: color / Double(count), highlights: percentile(0.97))
    }
}

struct AdaptiveGrade {
    let exposure, contrast, saturation, protect: Double

    init(_ auto: AutoTone, meter: PhotoMeter, look: Look, mix: Double) {
        let bias = look.light + 0.42 * look.lift + 0.12 * look.warmth
        let correction = (0.47 - meter.key) * 0.46 - bias * mix * 0.75
        let light = auto.light == .darker ? -0.105 : (auto.light == .lighter ? 0.105 : 0)
        exposure = min(0.135, max(-0.115, correction)) + light
        let punch = auto.character == .soft ? -0.24 : (auto.character == .bold ? 0.29 : 0)
        contrast = min(0.20, max(-0.14, (0.70 - meter.range) * 0.43)) + punch
        saturation = min(0.13, max(-0.07, (0.22 - meter.chroma) * 0.48)) + punch * 0.62
        protect = max(0, meter.highlights - 0.80) * 0.28
    }

    func apply(_ rgb: SIMD3<Double>, luma: Double) -> SIMD3<Double> {
        // Anchor both ends of the tone curve so Light doesn't wash out whites.
        let envelope = 4 * luma * (1 - luma)
        let light = exposure * (1.24 - 0.48 * luma) + contrast * (luma - 0.5)
        let change = envelope * (light - protect * luma * luma)
        let y = rgb.x * 0.213 + rgb.y * 0.715 + rgb.z * 0.072
        let vivid = max(rgb.x,rgb.y,rgb.z) - min(rgb.x,rgb.y,rgb.z)
        let boost = saturation * max(0.15, 1 - vivid * 0.9)
        return rgb + (rgb - SIMD3(repeating: y)) * boost + SIMD3(repeating: change)
    }
}
