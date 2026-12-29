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
