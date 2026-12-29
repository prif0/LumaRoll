import CoreML
import CoreImage
import Foundation

enum DetailError: LocalizedError {
    case size, model, memory
    var errorDescription: String? {
        switch self {
        case .size: return "For 2× AI, crop to 12.5 MP or less, up to 4096 px on each side, or export at full resolution."
        case .model: return "The offline detail model couldn’t process this photo. Try Full resolution."
        case .memory: return "Couldn’t allocate the larger photo. Try a smaller crop."
        }
    }
}

enum DetailMode: String, CaseIterable {
    case natural = "Natural", restore = "Restore"
    var margin: Int { self == .natural ? 8 : 36 }
    var defaultStrength: Double { self == .natural ? 1 : 0.55 }
}

enum PhotoUpscaler {
    private static let tile = 256
    // Each margin covers the model's receptive radius (7 or 34 pixels).
    static var step: Int { tile - DetailMode.restore.margin * 2 }
    private static let restoreModel = load("PhotoDetail")
    private static let naturalModel = load("PhotoNatural")
    private static func load(_ name: String) -> MLModel? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else { return nil }
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        return try? MLModel(contentsOf: url, configuration: config)
    }

    static func accepts(_ size: CGSize) -> Bool {
        size.width >= 1 && size.height >= 1 && max(size.width, size.height) <= 4096 &&
            size.width * size.height <= 12_500_000
    }

    private static func buffer(_ width: Int, _ height: Int) throws -> CVPixelBuffer {
        var image: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &image) == kCVReturnSuccess,
              let image else { throw DetailError.memory }
        return image
    }

    static func render(_ image: CIImage, amount: Double, mode: DetailMode = .restore, progress: @Sendable (Double) -> Void = { _ in }) throws -> CIImage {
        try Task.checkCancellation()
        guard accepts(image.extent.size) else { throw DetailError.size }
        let margin = mode.margin
        let step = tile - margin * 2
        guard let model = (mode == .natural ? naturalModel : restoreModel) else { throw DetailError.model }
        let original = CIImage(cgImage: try Images.bitmap(image.atOrigin()))
        let w = Int(original.extent.width), h = Int(original.extent.height)
        let input = try buffer(tile, tile)
        let output = try buffer(w * 2, h * 2)
        let provider = try MLDictionaryFeatureProvider(dictionary: ["photo": MLFeatureValue(pixelBuffer: input)])
        let source = original.clampedToExtent()
        let total = ((w + step - 1) / step) * ((h + step - 1) / step)
        var finished = 0
        try fill(output) { dest, pitch in
            for y in stride(from: 0, to: h, by: step) {
                for x in stride(from: 0, to: w, by: step) {
                    try Task.checkCancellation()
                    try autoreleasepool {
                        // Core Image counts up from the bottom. BGRA memory starts at the top.
                        let region = CGRect(x: x - margin, y: h - y + margin - tile, width: tile, height: tile)
                        let patch = source.cropped(to: region).atOrigin()
                        Images.context.render(patch, to: input, bounds: patch.extent, colorSpace: ColorLab.space)
                        let prediction = try model.prediction(from: provider)
                        guard let pixels = prediction.featureValue(for: "result")?.imageBufferValue,
                              CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
                              CVPixelBufferGetWidth(pixels) == tile * 2, CVPixelBufferGetHeight(pixels) == tile * 2,
                              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else {
                            throw DetailError.model
                        }
                        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
                        guard let src = CVPixelBufferGetBaseAddress(pixels) else { throw DetailError.memory }
                        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
                        for row in 0..<(min(h - y, step) * 2) {
                            let start = src.advanced(by: (margin * 2 + row) * rowBytes + margin * 8)
                            let end = dest.advanced(by: (y * 2 + row) * pitch + x * 8)
                            end.copyMemory(from: start, byteCount: min(w - x, step) * 8)
                        }
                    }
                    finished += 1
                    progress(Double(finished) / Double(total))
                }
            }
        }
        try Task.checkCancellation()
        let base = source.applyingFilter("CILanczosScaleTransform",
            parameters: [kCIInputScaleKey: 2, "inputAspectRatio": 1])
            .cropped(to: CGRect(x: 0, y: 0, width: 2 * w, height: 2 * h))
        let detail = CIImage(cvPixelBuffer: output, options: [.colorSpace: ColorLab.space])
        return detail.gain(min(1, max(0, amount))).applyingFilter("CISourceAtopCompositing",
            parameters: [kCIInputBackgroundImageKey: base]).cropped(to: base.extent)
    }

    private static func fill(_ image: CVPixelBuffer, body: (UnsafeMutableRawPointer, Int) throws -> Void) throws {
        guard CVPixelBufferLockBaseAddress(image, []) == kCVReturnSuccess else { throw DetailError.memory }
        defer { CVPixelBufferUnlockBaseAddress(image, []) }
        guard let address = CVPixelBufferGetBaseAddress(image) else { throw DetailError.memory }
        try body(address, CVPixelBufferGetBytesPerRow(image))
    }
}
