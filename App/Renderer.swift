import CoreImage
import UIKit

extension CIImage {
    func atOrigin() -> CIImage {
        transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
    }
    func sized(_ size: CGSize) -> CIImage {
        atOrigin().transformed(by: CGAffineTransform(scaleX: size.width / extent.width, y: size.height / extent.height))
            .cropped(to: CGRect(origin: .zero, size: size))
    }
    func fill(_ rect: CGRect) -> CIImage {
        let s = max(rect.width / extent.width, rect.height / extent.height)
        let x = rect.midX - extent.midX * s, y = rect.midY - extent.midY * s
        return transformed(by: CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: x, ty: y)).cropped(to: rect)
    }
    func gain(_ alpha: Double) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
    }
}

enum Images {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let cpu = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    static func bitmap(_ image: CIImage) throws -> CGImage {
        if let cg = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: ColorLab.space)
            ?? cpu.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: ColorLab.space) {
            return cg
        }
        throw StudioError.output
    }

    static func load(_ url: URL, maxSide: Int? = nil) throws -> CIImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw StudioError.unreadable }
        if let maxSide {
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxSide,
                                         kCGImageSourceShouldCacheImmediately: true]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
            else { throw StudioError.unreadable }
            return CIImage(cgImage: cg)
        }
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
              image.extent.width > 0, image.extent.height > 0 else { throw StudioError.unreadable }
        return image.atOrigin()
    }

    static let noise: CIImage = {
        let n = 512
        var bytes = [UInt8](repeating: 255, count: n * n * 4)
        var seed = Seed()
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let l = UInt8(seed.next() * 255)
            bytes[offset] = l
            bytes[offset + 1] = l
            bytes[offset + 2] = l
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: n * 4, size: CGSize(width: n, height: n),
                       format: .RGBA8, colorSpace: ColorLab.space)
    }()
}

struct RenderPlan {
    let edit: Edit
    let size: CGSize
    let grade: Data?
    let art: CIImage?
    let companions: [UUID: CIImage]
    let maskID: UUID?
    let focus: CGRect
    var rect: CGRect { CGRect(origin: .zero, size: size) }

    init(edit: Edit, input: CGSize, date: Date = Date(), movie: Bool = false,
         companions: [UUID: CIImage] = [:], meter: PhotoMeter? = nil, maskID: UUID? = nil) {
        self.maskID = maskID
        var controls = edit.resolved(using: meter)
        if movie { controls.masks = nil }
        self.edit = controls
        if let point = edit.lightPoint {
            focus = CGRect(x: point.x - 0.115, y: point.y - 0.115, width: 0.23, height: 0.23)
        } else {
            focus = meter?.scene?.box ?? SceneReading.middle
        }
        self.companions = companions
        size = edit.crop.outputSize(for: input, movie: movie)
        grade = ColorLab.cube(controls, meter: meter)
        art = Artwork.overlay(edit, size: size, date: date)
    }

    func crop(_ source: CIImage) -> CIImage {
        let crop = edit.crop
        let rotations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        let content = source.atOrigin().cropped(to: crop.sourceRect(source.extent.size)).atOrigin()
        var image = content.oriented(rotations[crop.turns % 4]).atOrigin()
        if crop.mirrored { image = image.oriented(.upMirrored).atOrigin() }
        let box = image.extent
        let window = crop.window(box.size)
        if crop.angle != 0 {
            let tx = CGAffineTransform(translationX: box.midX, y: box.midY)
                .rotated(by: crop.angle * .pi / 180).translatedBy(x: -box.midX, y: -box.midY)
            image = image.clampedToExtent().transformed(by: tx)
        }
        return image.cropped(to: window).sized(size)
    }

    func develop(_ input: CIImage, time: Double) -> CIImage {
        var im = input
        let box = input.extent
        let scale = min(box.width, box.height) / 1000
        func unit(_ dial: Dial) -> Double { edit[dial] / 100 }
        if edit[.exposure] != 0 {
            im = im.applyingFilter("CIExposureAdjust", parameters: ["inputEV": unit(.exposure) * 2])
        }
        if let grade {
            im = im.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": ColorLab.dimension, "inputCubeData": grade, "inputColorSpace": ColorLab.space
            ])
        }
        if edit[.contrast] != 0 || edit[.saturation] != 0 || edit[.brightness] != 0 {
            im = im.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + unit(.contrast) * 0.68,
                kCIInputSaturationKey: 1 + unit(.saturation),
                kCIInputBrightnessKey: unit(.brightness) * 0.31
            ])
        }
        if edit[.vibrance] != 0 {
            im = im.applyingFilter("CIVibrance", parameters: ["inputAmount": unit(.vibrance)])
        }
        if edit[.clarity] > 0 {
            im = im.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: 11 * scale, kCIInputIntensityKey: unit(.clarity) * 1.7
            ]).cropped(to: box)
        }
        if edit[.sharpen] > 0 {
            im = im.clampedToExtent().applyingFilter("CISharpenLuminance", parameters: [
                kCIInputSharpnessKey: unit(.sharpen) * 1.8
            ]).cropped(to: box)
        }
        if edit[.blur] > 0 {
            im = im.clampedToExtent().applyingGaussianBlur(sigma: unit(.blur) * 25 * scale).cropped(to: box)
        }
        if edit[.halation] > 0 {
            im = im.clampedToExtent().applyingFilter("CIBloom", parameters: [
                kCIInputIntensityKey: unit(.halation) * 0.95, kCIInputRadiusKey: scale * 30
            ]).cropped(to: box)
        }
        if edit[.vignette] > 0 {
            im = im.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: box.midX, y: box.midY), kCIInputIntensityKey: unit(.vignette) * 2.4,
                kCIInputRadiusKey: scale * 440, "inputFalloff": 0.71
            ])
        }
        if edit[.prism] > 0 {
            let shift = unit(.prism) * scale * 19
            let red = im.clampedToExtent().transformed(by: CGAffineTransform(translationX: shift, y: 0))
                .cropped(to: box).applyingFilter("CIColorMatrix", parameters: [
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
            let cyan = im.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
            im = red.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: cyan])
        }
        if edit[.pixelate] > 0 {
            im = im.clampedToExtent().applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: max(1, scale * 48 * unit(.pixelate))
            ]).cropped(to: box)
        }
        if edit[.grain] > 0 {
            let s = max(0.77, scale * 1.35)
            let transform = CGAffineTransform(translationX: floor(time * 18) * 37, y: floor(time * 18) * 23)
                .scaledBy(x: s, y: s)
            let grain = Images.noise.applyingFilter("CIAffineTile", parameters: [
                kCIInputTransformKey: NSValue(cgAffineTransform: transform)
            ]).cropped(to: box).gain(unit(.grain) * 0.63)
            im = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: im])
        }
        return im.cropped(to: box)
    }

    // Apply the feathered light in source coordinates so it follows every crop and flip.
    private func lightSubject(_ input: CIImage) -> CIImage {
        guard edit[.subject] != 0 else { return input }
        let box = input.extent
        let radiusX = max(0.12, focus.width * 0.92) * box.width
        let radiusY = max(0.12, focus.height * 0.92) * box.height
        let center = CGAffineTransform(translationX: box.minX + focus.midX * box.width,
                                       y: box.minY + focus.midY * box.height)
        guard let gradient = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: 0, y: 0), "inputRadius0": 180, "inputRadius1": 1000,
            "inputColor0": CIColor.white, "inputColor1": CIColor.black
        ])?.outputImage else { return input }
        let mask = gradient.transformed(by: center.scaledBy(x: radiusX / 1000, y: radiusY / 1000)).cropped(to: box)
        let lit = input.applyingFilter("CIExposureAdjust", parameters: ["inputEV": edit[.subject] * 0.016])
        return lit.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: input, kCIInputMaskImageKey: mask
        ]).cropped(to: box)
    }

    func basePhoto(_ source: CIImage, time: Double = 0) -> CIImage {
        let developed = develop(edit.graduatedLight(crop(lightSubject(source))), time: time)
        return paint(developed, sourceSize: source.extent.size)
    }

    func render(_ source: CIImage, time: Double = 0) -> CIImage {
        let image = localEdits(basePhoto(source, time: time), original: source)
        let slots = PrintSlot.slots(edit.design.layout)
        var output = image
        if !slots.isEmpty {
            output = CIImage(color: CIColor(color: edit.design.mat.color)).cropped(to: rect)
            for (index, slot) in slots.enumerated() {
                let key = index == 1 ? edit.design.extraID : (index == 2 ? edit.design.thirdID : edit.design.fourthID)
                let incoming: CIImage
                if index > 0, let key, let extra = companions[key] {
                    incoming = develop(extra, time: time)
                } else if index > 0 && edit.design.layout.canCombine {
                    let focus = image.extent.insetBy(dx: size.width * 0.093 * CGFloat(index),
                                                     dy: size.height * 0.093 * CGFloat(index))
                    incoming = image.cropped(to: focus)
                } else {
                    incoming = image
                }
                let slotBox = CGRect(x: slot.rect.minX * size.width, y: (1 - slot.rect.maxY) * size.height,
                                     width: slot.rect.width * size.width, height: slot.rect.height * size.height)
                var printImage = incoming.fill(slotBox)
                if slot.angle != 0 {
                    let backing = slotBox.insetBy(dx: -0.018 * size.width, dy: -0.021 * size.height)
                    let card = CIImage(color: .white).cropped(to: backing)
                    let tr = CGAffineTransform(translationX: slotBox.midX, y: slotBox.midY)
                        .rotated(by: slot.angle).translatedBy(x: -slotBox.midX, y: -slotBox.midY)
                    printImage = printImage.composited(over: card).transformed(by: tr)
                }
                output = printImage.composited(over: output)
            }
        }
        if let art { output = art.composited(over: output) }
        return output.cropped(to: rect)
    }
}
