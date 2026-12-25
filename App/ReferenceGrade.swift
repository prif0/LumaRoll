import CoreImage

struct PaletteReading {
    struct Band {
        var n = 0.0
        var hue = 0.0
        var color = 0.0
        var light = 0.0
    }
    let tone: PhotoMeter
    let temperature: Double
    let magenta: Double
    let bands: [Channel: Band]

    init(_ image: CIImage) {
        tone = PhotoMeter.read(image)
        let n = 96
        let sample = image.sized(CGSize(width: n, height: n))
        var rgba = [UInt8](repeating: 0, count: 4*n*n)
        rgba.withUnsafeMutableBytes {
            Images.context.render(sample, toBitmap: $0.baseAddress!, rowBytes: n*4,
                                  bounds: sample.extent, format: .RGBA8, colorSpace: ColorLab.space)
        }
        var total = 0.0, temp = 0.0, tint = 0.0
        var groups = [Channel: Band]()
        for i in stride(from: 0, to: rgba.count, by: 4) where rgba[i+3] > 240 {
            let r = Double(rgba[i])/255, g = Double(rgba[i+1])/255, b = Double(rgba[i+2])/255
            let hi = max(r,g,b), lo = min(r,g,b), chroma = hi - lo
            let l = (hi + lo) / 2
            guard l > 0.065 && l < 0.94 else { continue }
            // Downweight vivid objects that are poor evidence of the illuminant.
            let weight = 1 / (1 + 28 * chroma * chroma)
            temp += (r - b) * weight
            tint += ((r + b) * 0.5 - g) * weight
            total += weight
            guard let key = Channel.closest(r,g,b) else { continue }
            let sector = hi == r ? (g-b)/chroma : (hi == g ? 2+(b-r)/chroma : 4+(r-g)/chroma)
            let offset = (sector * 60 - key.center + 540).truncatingRemainder(dividingBy: 360) - 180
            groups[key, default: Band()].n += 1
            groups[key, default: Band()].hue += offset
            groups[key, default: Band()].color += chroma
            groups[key, default: Band()].light += l
        }
        temperature = temp / max(1,total)
        magenta = tint / max(1,total)
        bands = groups
    }
}

struct ReferenceGrade {
    let source: PaletteReading
    let reference: PaletteReading

    func apply(_ original: Edit, meter: PhotoMeter?, percent: Double, includeLight: Bool) -> Edit {
        let strength = ColorLab.clamp(percent/100)
        guard strength > 0 else { return original }
        let base = original.resolved(using: meter)
        var output = original
        func bounded(_ delta: Double, limit: Double) -> Double {
            (max(-limit, min(limit, delta)) * strength).rounded()
        }
        func shift(_ key: Dial, _ delta: Double, limit: Double) {
            let change = bounded(delta, limit: limit)
            if change != 0 { output[key] = base[key] + change }
        }
        let ref = reference.tone, input = source.tone
        shift(.warmth, (reference.temperature - source.temperature) * 162, limit: 28)
        shift(.tint, (reference.magenta - source.magenta) * 255, limit: 18)
        shift(.vibrance, (ref.chroma - input.chroma) * 94, limit: 23)
        shift(.saturation, (ref.chroma - input.chroma) * 51, limit: 11)
        if includeLight {
            shift(.exposure, (ref.key - input.key) * 160, limit: 32)
            shift(.shadows, (input.range - ref.range) * 54, limit: 22)
            shift(.highlights, (ref.highlights - input.highlights) * 42, limit: 20)
            shift(.contrast, (ref.range - input.range) * 15, limit: 5)
        }
        for channel in Channel.allCases {
            guard let a = source.bands[channel], let b = reference.bands[channel],
                  min(a.n, b.n) >= 65 else { continue }
            let skin = meter?.scene?.focus == .face && (channel == .red || channel == .orange)
            var band = base[channel]
            let hue = bounded((b.hue/b.n - a.hue/a.n) * 1.45, limit: skin ? 5 : 22)
            let color = bounded((b.color/b.n - a.color/a.n) * 65, limit: skin ? 7 : 20)
            let light = includeLight ? bounded((b.light/b.n - a.light/a.n) * 55, limit: 12) : 0
            if hue == 0 && color == 0 && light == 0 { continue }
            band.hue = max(-100, min(100, band.hue + hue))
            band.saturation = max(-100, min(100, band.saturation + color))
            band.lightness = max(-100, min(100, band.lightness + light))
            output[channel] = band
        }
        return output
    }
}
