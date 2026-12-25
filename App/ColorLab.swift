import CoreImage
import Foundation

struct Look: Identifiable, Equatable {
    let name: String
    let family: String
    let contrast, saturation, warmth, tint, lift, light, split: Double
    var id: String { name }

    init(_ name: String, _ family: String, _ contrast: Double = 1, _ saturation: Double = 1,
         _ warmth: Double = 0, _ tint: Double = 0, _ lift: Double = 0, _ light: Double = 0,
         _ split: Double = 0) {
        self.name = name
        self.family = family
        self.contrast = contrast
        self.saturation = saturation
        self.warmth = warmth
        self.tint = tint
        self.lift = lift
        self.light = light
        self.split = split
    }

    static let neutral = Look("Original", "All")
    static let families = ["All", "Picks", "Italia", "Favorites", "Film", "Sun", "Soft", "Night", "Coast", "Mono", "Saved"]
    // Retired profiles remain addressable when a project or recipe references them.
    static let profiles: [Look] = [
        // Contrast, saturation, warmth, magenta, black lift, light, shadow split.
        Look("Riviera", "Film", 1.14, 1.12, 0.070, 0.008, 0.035, 0.018, 0.100),
        Look("Muse",    "Film", 0.94, 0.82, 0.049, 0.034, 0.078, 0.010, 0.038),
        Look("Roma",    "Film", 1.22, 0.85, 0.095, 0.010, 0.042,-0.032, 0.085),
        // Riviera variations: soft morning, pastel, bright water, midday, sunset and blue hour.
        Look("Capri",   "Italia", 1.04, 1.06, 0.041, 0.000, 0.029, 0.042, 0.071),
        Look("Rosa",    "Italia", 0.96, 0.91, 0.060, 0.040, 0.067, 0.028, 0.043),
        Look("Lido",    "Italia", 1.13, 1.16, 0.031,-0.020, 0.030, 0.005, 0.147),
        Look("Sole",    "Italia", 1.19, 1.23, 0.088, 0.000, 0.020, 0.012, 0.095),
        Look("Corallo", "Italia", 1.08, 1.14, 0.104, 0.032, 0.056,-0.012, 0.052),
        Look("Procida", "Italia", 1.20, 1.02,-0.017, 0.019, 0.035,-0.050, 0.081),
        // Roma variations: creamy skin tones, sunlit stone, olive, terracotta, espresso and dusk.
        Look("Seta",    "Italia", 1.00, 0.83, 0.050, 0.022, 0.071, 0.019, 0.017),
        Look("Piazza",  "Italia", 1.11, 0.82, 0.089,-0.003, 0.046, 0.022, 0.069),
        Look("Oliva",   "Italia", 1.15, 0.76, 0.073,-0.031, 0.048,-0.021, 0.035),
        Look("Terra",   "Italia", 1.21, 0.97, 0.124, 0.022, 0.045,-0.047, 0.036),
        Look("Caffè",   "Italia", 1.27, 0.72, 0.088, 0.008, 0.028,-0.073, 0.030),
        Look("Notte",   "Italia", 1.31, 0.90, 0.040, 0.022, 0.014,-0.078, 0.143),
        Look("Super 4", "Film", 1.17, 1.28,-0.015,-0.026, 0.032, 0.005, 0.114),
        Look("Linen",   "Film", 0.90, 0.72, 0.080, 0.004, 0.065, 0.043, 0.013),
        Look("Fresco",  "Film", 1.08, 0.95,-0.024, 0.014, 0.094,-0.028, 0.090),
        Look("Expired", "Film", 0.84, 1.13, 0.100, 0.059, 0.133,-0.075,-0.091),
        Look("Vista",   "Film", 1.26, 1.04,-0.020,-0.031, 0.042,-0.043, 0.034),
        Look("Honey",   "Sun",  1.09, 1.04, 0.136,-0.022, 0.022, 0.024, 0.040),
        Look("Apricot", "Sun",  0.97, 1.08, 0.106, 0.046, 0.055, 0.038,-0.007),
        Look("Siena",   "Sun",  1.24, 0.80, 0.151, 0.018, 0.011,-0.032, 0.035),
        Look("Mesa",    "Sun",  1.15, 0.93, 0.142,-0.018, 0.081,-0.066, 0.099),
        Look("Ember",   "Sun",  1.26, 1.22, 0.152, 0.035, 0.010,-0.078, 0.135),
        Look("Dune",    "Sun",  0.97, 0.59, 0.086,-0.016, 0.041, 0.045, 0.028),
        Look("Citrus",  "Sun",  1.03, 1.24, 0.091,-0.051, 0.016, 0.064, 0.053),
        Look("Mango",   "Sun",  1.13, 1.17, 0.139, 0.023, 0.088, 0.006,-0.006),
        Look("Cloud",   "Soft", 0.84, 0.87,-0.010, 0.025, 0.073, 0.062, 0.010),
        Look("Petal",   "Soft", 0.93, 0.83, 0.039, 0.067, 0.034, 0.084,-0.050),
        Look("Oat",     "Soft", 0.87, 0.61, 0.063, 0.007, 0.068, 0.027, 0.029),
        Look("Milk",    "Soft", 0.89, 0.72, 0.008,-0.012, 0.038, 0.105, 0.021),
        Look("Bloom",   "Soft", 1.04, 1.10, 0.014, 0.042, 0.045, 0.078, 0.096),
        Look("Silk",    "Soft", 0.90, 0.86,-0.031, 0.048, 0.087, 0.009,-0.052),
        Look("Mist",    "Soft", 0.76, 0.71,-0.072,-0.016, 0.065, 0.006, 0.058),
        Look("Pearl",   "Soft", 1.06, 0.69, 0.016, 0.008, 0.042, 0.065, 0.014),
        Look("Nocturne","Night",1.23, 0.74,-0.108, 0.025, 0.008,-0.100, 0.116),
        Look("Velvet",  "Night",1.23, 0.87, 0.028, 0.065, 0.011,-0.104,-0.075),
        Look("After",   "Night",1.29, 1.10,-0.050, 0.079, 0.040,-0.070, 0.134),
        Look("Grove",   "Night",1.18, 0.80, 0.009,-0.064, 0.029,-0.076, 0.114),
        Look("Port",    "Night",1.16, 0.66, 0.080, 0.063, 0.031,-0.096,-0.053),
        Look("Chrome",  "Night",1.39, 0.61,-0.040, 0.003, 0.018,-0.013, 0.050),
        Look("Neon",    "Night",1.34, 1.39,-0.060, 0.064, 0.016,-0.048, 0.146),
        Look("Earth",   "Night",1.12, 0.62, 0.079,-0.032, 0.031,-0.083, 0.012),
        Look("Cove",    "Coast",1.13, 1.15,-0.078,-0.047, 0.051,-0.018, 0.127),
        Look("Swell",   "Coast",1.14, 1.08,-0.038, 0.004, 0.008, 0.042, 0.095),
        Look("Ice",     "Coast",1.05, 0.76,-0.122, 0.023, 0.007, 0.049, 0.035),
        Look("Salt",    "Coast",0.96, 0.91,-0.044,-0.024, 0.070, 0.035, 0.066),
        Look("Lagoon",  "Coast",1.20, 1.30,-0.050,-0.070, 0.024, 0.000, 0.139),
        Look("Yacht",   "Coast",1.18, 0.82,-0.014, 0.009, 0.039, 0.052, 0.104),
        Look("Marine",  "Coast",1.21, 1.02,-0.090, 0.018, 0.055,-0.045, 0.009),
        Look("Breeze",  "Coast",0.91, 1.18,-0.039,-0.018, 0.015, 0.057, 0.050),
        Look("Ink",     "Mono", 1.42, 0.00, 0.000, 0.000, 0.000,-0.019, 0.000),
        Look("Graphite","Mono", 1.10, 0.00, 0.000, 0.000, 0.063,-0.022, 0.000),
        Look("Silver",  "Mono", 1.06, 0.00,-0.021, 0.003, 0.044, 0.051, 0.016),
        Look("News",    "Mono", 1.56, 0.00, 0.005, 0.000, 0.010, 0.073, 0.005),
        Look("Sepia",   "Mono", 1.06, 0.00, 0.111, 0.001, 0.053, 0.007,-0.026),
        Look("Coal",    "Mono", 1.31, 0.00, 0.000, 0.000, 0.005,-0.112, 0.000),
        Look("Archive", "Mono", 0.91, 0.00, 0.041,-0.014, 0.086,-0.016, 0.000),
        Look("Fog",     "Mono", 0.83, 0.00,-0.007, 0.000, 0.107, 0.040, 0.000)
    ]
    static func named(_ name: String) -> Look { profiles.first { $0.name == name } ?? neutral }
    static let all: [Look] = [
        "Riviera", "Roma", "Apricot", "Muse", "Capri", "Lido", "Corallo", "Procida",
        "Oliva", "Caffè", "Notte", "Fresco", "Honey", "Ember", "Citrus", "Cloud",
        "Petal", "Mist", "Bloom", "Nocturne", "Velvet", "Grove", "Chrome", "Neon",
        "Ice", "Lagoon", "Salt", "Marine", "Ink", "Graphite", "Silver", "Sepia"
    ].map { named($0) }
}

enum ColorLab {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let dimension = 32
    private static let cache: NSCache<NSString, NSData> = {
        let result = NSCache<NSString, NSData>()
        result.totalCostLimit = 28 * 1024 * 1024
        return result
    }()

    static func cube(_ edit: Edit, meter: PhotoMeter? = nil) -> Data? {
        let look = Look.named(edit.look)
        let mix = look == .neutral ? 0 : edit.amount / 100
        // Only projects saved with 1.2 use the old curve. New Auto resolves to dials.
        let auto: AdaptiveGrade? = edit.autoTone.flatMap { mode in
            guard mode.manual == nil else { return nil }
            return meter.map { AdaptiveGrade(mode, meter: $0, look: look, mix: mix) }
        }
        let italian = look.family == "Italia" && mix > 0
        let scale = clamp((edit.colorMix ?? 100) / 100)
        let active = Channel.allCases.compactMap { c -> (Double, HSL)? in
            guard scale > 0, let values = edit.channels[c] else { return nil }
            return (c.center, HSL(hue: values.hue * scale, saturation: values.saturation * scale,
                                  lightness: values.lightness * scale))
        }
        let tone: [Dial] = [.highlights, .shadows, .whites, .blacks, .warmth, .tint, .fade]
        let knobs = tone.map { edit[$0] / 100 }
        let isolated = scale == 0 ? nil : edit.isolate
        guard auto != nil || isolated != nil || mix > 0 || !active.isEmpty || knobs.contains(where: { $0 != 0 }) else { return nil }
        let key = "\(look.name)/\(mix)/\(knobs)/\(active)/\(String(describing: auto))/\(isolated?.rawValue ?? "")/\(scale)" as NSString
        if let data = cache.object(forKey: key) { return data as Data }
        let n = dimension
        var samples = [Float]()
        samples.reserveCapacity(n * n * n * 4)
        let divisor = Double(n - 1)
        for bi in 0..<n {
            let b = Double(bi) / divisor
            for gi in 0..<n {
                let g = Double(gi) / divisor
                for ri in 0..<n {
                    let r = Double(ri) / divisor
                    let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    let dark = 1 - l
                    let lift = look.lift * mix + knobs[6] * 0.24
                    let low = knobs[1] * 0.32 * dark * dark * (0.3 + 3 * l)
                    let high = knobs[0] * 0.32 * l * l * (0.3 + 3 * dark)
                    let tone = low + high + knobs[2] * 0.30 * pow(l, 4) + knobs[3] * 0.30 * pow(dark, 4)
                    let temp = (look.warmth * mix + knobs[4] * 0.22) * (0.35 + 2.6 * l * dark)
                    let magenta = look.tint * mix + knobs[5] * 0.18
                    let split = look.split * mix * (l - 0.5) * 1.65
                    func grade(_ channel: Double) -> Double {
                        let sat = l + (channel - l) * look.saturation
                        let printValue = (sat - 0.45) * look.contrast + 0.45 + look.light
                        return (channel + mix * (printValue - channel)) * (1 - lift) + lift + tone
                    }
                    var rgb = SIMD3(grade(r) + temp + split + magenta * 0.48,
                                    grade(g) - magenta * 0.7 - split * 0.14,
                                    grade(b) - temp * 0.95 - split * 0.58 + magenta * 0.33)
                    if italian {
                        // Keep reds and oranges from oversaturating, shift ocean blues toward teal.
                        let warm = max(0, r - b) * mix
                        let water = max(0, b - r) * max(0, g - r) * mix
                        rgb.y += warm * 0.033 + water * look.split * 0.56
                        rgb.x -= warm * 0.046
                        rgb.z += warm * 0.046 - water * 0.043
                    }
                    if let auto { rgb = auto.apply(rgb, luma: l) }
                    if italian || auto != nil {
                        let weight = auto != nil ? 1 : mix
                        for k in 0..<3 {
                            let v = rgb[k]
                            let rolled: Double
                            if v > 0.82 { rolled = 1 - 0.18 / (1 + (v - 0.82) / 0.18) }
                            else if v < 0.10 { rolled = 0.10 / (1 + (0.10 - v) / 0.10) }
                            else { continue }
                            rgb[k] += (rolled - v) * weight * 0.77
                        }
                    }
                    if !active.isEmpty || isolated != nil { rgb = selective(rgb, active, isolate: isolated, mix: scale) }
                    samples.append(Float(clamp(rgb.x)))
                    samples.append(Float(clamp(rgb.y)))
                    samples.append(Float(clamp(rgb.z)))
                    samples.append(1)
                }
            }
        }
        let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        cache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    static func clamp(_ value: Double) -> Double { max(0, min(1, value)) }

    static func selective(_ color: SIMD3<Double>, _ adjustments: [(Double, HSL)],
                          isolate: Channel? = nil, mix: Double = 1) -> SIMD3<Double> {
        let r = clamp(color.x), g = clamp(color.y), b = clamp(color.z)
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        guard delta > 0.00001 else { return color }
        let l = (high + low) / 2
        let s = delta / max(0.00001, 1 - abs(2 * l - 1))
        var h: Double
        if high == r { h = (g - b) / delta }
        else if high == g { h = 2 + (b - r) / delta }
        else { h = 4 + (r - g) / delta }
        h *= 60
        if h < 0 { h += 360 }
        var shift = 0.0, chroma = 0.0, light = 0.0
        for (center, values) in adjustments {
            let d = abs(h - center)
            let width: Double = center <= 60 ? 34 : 55
            let weight = max(0, 1 - min(d, 360 - d) / width) * min(1, s * 5)
            shift += weight * values.hue * 0.50
            chroma += weight * values.saturation / 100
            light += weight * values.lightness * 0.0038
        }
        let hh = (h + shift + 720).truncatingRemainder(dividingBy: 360) / 60
        let ll = clamp(l + light)
        let c = (1 - abs(2 * ll - 1)) * clamp(s * (1 + chroma))
        let x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
        let rgb: SIMD3<Double>
        switch Int(hh) {
        case 0: rgb = SIMD3(c, x, 0)
        case 1: rgb = SIMD3(x, c, 0)
        case 2: rgb = SIMD3(0, c, x)
        case 3: rgb = SIMD3(0, x, c)
        case 4: rgb = SIMD3(x, 0, c)
        default: rgb = SIMD3(c, 0, x)
        }
        let output = rgb + SIMD3(repeating: ll - c / 2)
        guard let isolate else { return output }
        let d = abs(h - isolate.center)
        let distance = min(d, 360 - d)
        let ramp = clamp((distance - 14) / (isolate.center <= 60 ? 19 : 32))
        let gray = output.x * 0.213 + output.y * 0.715 + output.z * 0.072
        let weight = ramp * ramp * (3 - 2 * ramp) * mix
        return output + (SIMD3(repeating: gray) - output) * weight
    }
}
