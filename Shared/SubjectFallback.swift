import CoreML
import CoreImage

// The lightweight model is available without a system model download.
// This code path only runs when Vision doesn't provide an instance mask.
enum SubjectFallback {
    private static let model: MLModel? = {
        guard let url = Bundle.main.url(forResource: "SubjectMatte", withExtension: "mlmodelc") else { return nil }
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        return try? MLModel(contentsOf: url, configuration: config)
    }()

    static func predict(_ image: CGImage) -> CIImage? {
        guard let model else { return nil }
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
        var input: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 320, 320, kCVPixelFormatType_32BGRA, attributes, &input) == kCVReturnSuccess,
              let input else { return nil }
        let photo = CIImage(cgImage: image).sized(CGSize(width: 320, height: 320))
        Images.context.render(photo, to: input, bounds: photo.extent, colorSpace: ColorLab.space)
        guard let features = try? MLDictionaryFeatureProvider(dictionary: ["photo": MLFeatureValue(pixelBuffer: input)]),
              let prediction = try? model.prediction(from: features),
              let buffer = prediction.featureValue(for: "mask")?.imageBufferValue,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var count = 0
        for y in 0..<320 {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<320 where row[x] > 127 { count += 1 }
        }
        guard count > 24, count < 320 * 320 - 24 else { return nil }
        return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    }
}
