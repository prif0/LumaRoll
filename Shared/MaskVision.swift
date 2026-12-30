import Vision
import CoreImage
import Foundation

struct EyeSpot {
    let point: CGPoint
    let radius: Double
}

final class MaskVision {
    enum Method { case outline, offline, attention, unavailable }
    let matte: CIImage?
    let method: Method
    let eyes: [EyeSpot]
    private static let cache: NSCache<NSUUID, MaskVision> = {
        let memory = NSCache<NSUUID, MaskVision>()
        memory.countLimit = 6
        return memory
    }()

    init(matte: CIImage?, method: Method, eyes: [EyeSpot]) {
        self.matte = matte
        self.method = method
        self.eyes = eyes
    }

    static func analyze(_ source: CIImage, id: UUID?) -> MaskVision {
        if let id, let hit = cache.object(forKey: id as NSUUID) { return hit }
        let scale = min(1, 1024 / max(1, source.extent.width, source.extent.height))
        let size = CGSize(width: (source.extent.width * scale).rounded(), height: (source.extent.height * scale).rounded())
        guard let photo = try? Images.bitmap(source.sized(size)) else {
            return MaskVision(matte: nil, method: .unavailable, eyes: [])
        }
        let handler = VNImageRequestHandler(cgImage: photo, options: [:])
        var selection: CIImage?
        var method = Method.unavailable
        let foreground = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([foreground])
            if let item = foreground.results?.first, !item.allInstances.isEmpty {
                let mask = try item.generateScaledMaskForImage(forInstances: item.allInstances, from: handler)
                selection = CIImage(cvPixelBuffer: mask, options: [.colorSpace: NSNull()])
                method = .outline
            }
        } catch { /* Some devices have no Vision foreground model. */ }
        if selection == nil, let fallback = SubjectFallback.predict(photo) {
            selection = fallback
            method = .offline
        }
        if selection == nil {
            let request = VNGenerateAttentionBasedSaliencyImageRequest()
            try? handler.perform([request])
            if let observation = request.results?.first {
                selection = CIImage(cvPixelBuffer: observation.pixelBuffer, options: [.colorSpace: NSNull()])
                    .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.6])
                    .applyingFilter("CIColorClamp")
                method = .attention
            }
        }
        var spots = [EyeSpot]()
        let faces = VNDetectFaceLandmarksRequest()
        try? handler.perform([faces])
        for face in faces.results ?? [] {
            for region in [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap({ $0 }) {
                let points = region.pointsInImage(imageSize: size)
                guard !points.isEmpty else { continue }
                let x = points.map(\.x), y = points.map(\.y)
                let count = CGFloat(points.count)
                let center = CGPoint(x: x.reduce(0,+) / count / size.width, y: y.reduce(0,+) / count / size.height)
                let span = (x.max() ?? 0) - (x.min() ?? 0)
                spots.append(EyeSpot(point: center, radius: max(0.006, 0.51 * span / min(size.width, size.height))))
            }
        }
        if spots.isEmpty {
            let animals = VNDetectAnimalBodyPoseRequest()
            try? handler.perform([animals])
            for pet in animals.results ?? [] {
                let points = [VNAnimalBodyPoseObservation.JointName.leftEye, .rightEye].compactMap {
                    try? pet.recognizedPoint($0)
                }.filter { $0.confidence > 0.45 }.map(\.location)
                var radius = 0.017
                if points.count == 2 {
                    let dx = (points[0].x - points[1].x) * size.width
                    let dy = (points[0].y - points[1].y) * size.height
                    radius = max(0.006, min(0.085, hypot(dx, dy) * 0.18 / min(size.width, size.height)))
                }
                spots += points.map { EyeSpot(point: $0, radius: radius) }
            }
        }
        let result = MaskVision(matte: selection, method: method, eyes: spots)
        if let id { cache.setObject(result, forKey: id as NSUUID) }
        return result
    }
}
