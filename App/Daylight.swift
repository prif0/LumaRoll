import CoreImage

/// A graduated exposure is anchored to the final crop. Position is the
/// percentage measured down from the top of the displayed photograph.
struct Daylight: Codable, Equatable {
    let upper, lower, position: Double
    var gap: Double { upper - lower }
    var sky: Double { bounded(-gap * 78) }
    var foreground: Double { bounded(gap * 100) }

    private func bounded(_ n: Double) -> Double { min(50, max(-50, n.rounded())) }

    static func read(_ source: CIImage) -> Daylight {
        let side = 72
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let sample = source.sized(CGSize(width: side, height: side))
        data.withUnsafeMutableBytes {
            Images.context.render(sample, toBitmap: $0.baseAddress!, rowBytes: side*4, bounds: sample.extent,
                                  format: .RGBA8, colorSpace: ColorLab.space)
        }
        var luminance = [Double](repeating: -1, count: side * side)
        for i in luminance.indices where data[4*i+3] > 240 {
            let r = Double(data[4*i]), g = Double(data[4*i+1]), b = Double(data[4*i+2])
            luminance[i] = (0.213*r + 0.715*g + 0.072*b) / 255
        }
        return measure(luminance, side: side)
    }

    static func measure(_ luminance: [Double], side: Int) -> Daylight {
        // Trim bright reflections and isolated shadows before comparing rows.
        var sums = [0.0]
        var counts = [0]
        for y in 0..<side {
            let row = luminance[(y*side)..<((y+1)*side)].filter { $0 >= 0 }.sorted()
            let trim = row.count / 8
            let values = row.dropFirst(trim).dropLast(trim)
            let mean = values.reduce(0,+) / Double(max(1,values.count))
            sums.append(sums[y] + mean)
            counts.append(counts[y] + (values.isEmpty ? 0 : 1))
        }
        var best = Daylight(upper: 0, lower: 0, position: 50)
        var maximum = 0.0
        for y in (side / 5)...(side * 4 / 5) {
            let a = counts[y], b = counts[side] - a
            guard min(a,b) >= side / 6 else { continue }
            let top = sums[y] / Double(a), bottom = (sums[side] - sums[y]) / Double(b)
            let score = Double(a * b) * (top - bottom) * (top - bottom)
            if score > maximum {
                maximum = score
                best = Daylight(upper: top, lower: bottom, position: (100 * Double(y) / Double(side)).rounded())
            }
        }
        return best
    }
}

extension Edit {
    func graduatedLight(_ image: CIImage) -> CIImage {
        let top = self[.sky], bottom = self[.foreground]
        guard top != 0 || bottom != 0 else { return image }
        let box = image.extent
        let middle = box.maxY - (splitHeight ?? 50) / 100 * box.height
        let radius = max(1, box.height * (0.015 + (feather ?? 50) * 0.0045))
        guard let mask = CIFilter(name: "CISmoothLinearGradient", parameters: [
            "inputPoint0": CIVector(x: box.midX, y: middle - radius),
            "inputPoint1": CIVector(x: box.midX, y: middle + radius),
            "inputColor0": CIColor.black, "inputColor1": CIColor.white
        ])?.outputImage else { return image }
        func adjusted(_ amount: Double) -> CIImage {
            if amount == 0 { return image }
            return image.applyingFilter("CIExposureAdjust", parameters: ["inputEV": amount * 0.016])
        }
        return adjusted(top).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: adjusted(bottom), kCIInputMaskImageKey: mask.cropped(to: box)
        ]).cropped(to: box)
    }
}

extension PreviewEngine {
    func balance(_ image: CIImage, crop: Crop) -> Daylight {
        Daylight.read(RenderPlan(edit: Edit(crop: crop), input: image.extent.size).crop(image))
    }
}

extension Studio {
    func balanceRegions() async {
        guard let source, let project = current, editable else { return }
        pausePlayback()
        let lighting = await PreviewEngine.shared.balance(source, crop: project.edit.crop)
        guard !Task.isCancelled, project.id == current?.id, project.edit == edit else { return }
        guard abs(lighting.gap) >= 0.045 else { flash("Light is already even"); return }
        change {
            $0[.sky] = lighting.sky
            $0[.foreground] = lighting.foreground
            $0.splitHeight = lighting.position
        }
        flash("Balanced upper and lower light")
    }
}
