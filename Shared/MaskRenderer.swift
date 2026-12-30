import CoreImage

extension LocalMask {
    func adjust(_ input: CIImage) -> CIImage {
        func v(_ dial: MaskDial) -> Double { min(1, max(-1, (values[dial] ?? 0) / 100)) }
        var image = input
        let box = input.extent
        let scale = min(box.width, box.height) / 1000
        let shadows = v(.shadows), highs = v(.highlights)
        if shadows != 0 || highs != 0 {
            image = image.applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": CIVector(x: 0, y: 0),
                "inputPoint1": CIVector(x: 0.25, y: 0.25 + shadows * 0.19),
                "inputPoint2": CIVector(x: 0.5, y: 0.5 + (highs + shadows) * 0.042),
                "inputPoint3": CIVector(x: 0.75, y: 0.75 + highs * 0.18),
                "inputPoint4": CIVector(x: 1, y: 1 + min(0, highs) * 0.10)
            ])
        }
        let contrast = v(.contrast) * 0.38 + v(.dehaze) * 0.23
        let saturation = v(.saturation) + v(.dehaze) * 0.22
        if contrast != 0 || saturation != 0 {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + contrast, kCIInputSaturationKey: max(0, 1 + saturation),
                kCIInputBrightnessKey: contrast * 0.27
            ])
        }
        if v(.exposure) != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: ["inputEV": v(.exposure) * 2.5])
        }
        let warmth = v(.warmth)
        if warmth != 0 {
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + 0.52 * warmth, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1 + 0.05 * warmth, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - 0.60 * warmth, w: 0)
            ])
        }
        for dial in [MaskDial.texture, .clarity] where v(dial) != 0 {
            let radius = max(0.75, scale * (dial == .texture ? 1.7 : 10))
            if v(dial) > 0 {
                image = image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                    kCIInputRadiusKey: radius, kCIInputIntensityKey: v(dial) * (dial == .texture ? 1.4 : 0.68)
                ]).cropped(to: box)
            } else {
                let blur = image.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: box)
                image = image.applyingFilter("CIDissolveTransition", parameters: [
                    kCIInputTargetImageKey: blur, kCIInputTimeKey: -v(dial) * 0.8
                ])
            }
        }
        return image.cropped(to: box)
    }
}

extension RenderPlan {
    func localEdits(_ image: CIImage, original: CIImage, overlay: UUID? = nil,
                    analysis: MaskVision? = nil) -> CIImage {
        guard let masks = edit.masks, !masks.isEmpty else { return image }
        let box = image.extent
        let needsVision = masks.contains { $0.visible && $0.kind.smart }
        let vision = analysis ?? (needsVision ? MaskVision.analyze(original, id: maskID) : nil)
        var result = image
        var selected: CIImage?
        for mask in masks where mask.visible && mask.amount > 0 {
            let field = crop(mask.field(size: original.extent.size, vision: vision)).cropped(to: box)
            if mask.id == overlay { selected = field }
            let base = result.insertingIntermediate(cache: false)
            result = mask.adjust(base).applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: base, kCIInputMaskImageKey: field
            ]).cropped(to: box)
        }
        if let selected {
            let red = CIImage(color: CIColor(red: 1, green: 0.035, blue: 0.17, alpha: 0.58)).cropped(to: box)
            result = red.composited(over: result).applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: result, kCIInputMaskImageKey: selected
            ])
        }
        return result.cropped(to: box)
    }
}
