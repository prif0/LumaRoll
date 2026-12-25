import CoreImage

enum PaintTool: String, Codable, CaseIterable {
    case brighten = "Brighten", darken = "Darken", soften = "Soften", desaturate = "Desaturate", erase = "Erase"
    var symbol: String {
        switch self {
        case .brighten: return "sun.max"
        case .darken: return "moon.fill"
        case .soften: return "drop"
        case .desaturate: return "circle.lefthalf.filled"
        case .erase: return "eraser"
        }
    }
}

struct PaintStroke: Codable, Equatable {
    let tool: PaintTool
    let strength: Double
    let diameter: Double
    let points: [CGPoint]

    // Keep points in normalized, upright source coordinates. A later crop or
    // rotation transforms the mask and photo together.
    init(tool: PaintTool, strength: Double, sizePercent: Double, path: [CGPoint],
         crop: Crop, sourceSize: CGSize) {
        self.tool = tool
        self.strength = min(1, max(0, strength / 100))
        let window = crop.outputSize(for: sourceSize)
        let ratio = min(window.width, window.height) / max(1, min(sourceSize.width, sourceSize.height))
        diameter = ratio * min(0.55, max(0.01, sizePercent / 100))
        points = path.map { crop.sourcePoint(for: $0, input: sourceSize) }
    }
}

struct BrushDraft {
    private(set) var strokes: [PaintStroke]
    private var past = [[PaintStroke]]()
    private var future = [[PaintStroke]]()
    init(_ strokes: [PaintStroke]) { self.strokes = strokes }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    mutating func append(_ stroke: PaintStroke) {
        guard stroke.strength > 0, !stroke.points.isEmpty else { return }
        if stroke.tool == .erase && strokes.isEmpty { return }
        replace(strokes + [stroke])
    }
    mutating func clear() { if !strokes.isEmpty { replace([]) } }
    private mutating func replace(_ new: [PaintStroke]) {
        past.append(strokes)
        if past.count > 40 { past.removeFirst() }
        future.removeAll()
        strokes = new
    }
    mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(strokes)
        strokes = previous
    }
    mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(strokes)
        strokes = next
    }
}

extension RenderPlan {
    func paint(_ input: CIImage, sourceSize: CGSize) -> CIImage {
        guard let strokes = edit.strokes, !strokes.isEmpty else { return input }
        var output = input
        let box = input.extent
        let scale = min(box.width, box.height)
        for tool in PaintTool.allCases where tool != .erase && strokes.contains(where: { $0.tool == tool }) {
            guard let sourceMask = paintMask(strokes, tool: tool, size: sourceSize) else { continue }
            let mask = crop(sourceMask).clampedToExtent()
                .applyingGaussianBlur(sigma: max(0.45, scale * 0.0035)).cropped(to: box)
            let layer: CIImage
            switch tool {
            case .brighten, .darken:
                let ev = tool == .brighten ? 1.15 : -1.45
                layer = output.applyingFilter("CIExposureAdjust", parameters: ["inputEV": ev])
            case .soften:
                layer = output.clampedToExtent().applyingGaussianBlur(sigma: max(1.5, scale * 0.009)).cropped(to: box)
            case .desaturate:
                layer = output.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            case .erase: continue
            }
            output = layer.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: output, kCIInputMaskImageKey: mask
            ]).cropped(to: box)
        }
        return output
    }

    private func paintMask(_ strokes: [PaintStroke], tool: PaintTool, size: CGSize) -> CIImage? {
        // A single grayscale mask per active tool bounds memory even after many strokes.
        let factor = min(1, 2048 / max(1, size.width, size.height))
        let w = max(1, Int((size.width * factor).rounded()))
        let h = max(1, Int((size.height * factor).rounded()))
        guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        g.setFillColor(gray: 0, alpha: 1)
        g.fill(CGRect(x: 0, y: 0, width: w, height: h))
        g.setLineCap(.round)
        g.setLineJoin(.round)
        func position(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(w), y: p.y * CGFloat(h)) }
        for stroke in strokes where stroke.tool == tool || stroke.tool == .erase {
            guard let first = stroke.points.first else { continue }
            let gray: CGFloat = stroke.tool == .erase ? 0 : 1
            let diameter = max(1, CGFloat(min(w,h)) * stroke.diameter)
            let start = position(first)
            if stroke.points.count == 1 {
                g.setFillColor(gray: gray, alpha: stroke.strength)
                g.fillEllipse(in: CGRect(x: start.x - diameter/2, y: start.y - diameter/2, width: diameter, height: diameter))
            } else {
                g.setStrokeColor(gray: gray, alpha: stroke.strength)
                g.setLineWidth(diameter)
                g.beginPath()
                g.move(to: start)
                for point in stroke.points.dropFirst() { g.addLine(to: position(point)) }
                g.strokePath()
            }
        }
        guard let mask = g.makeImage() else { return nil }
        return CIImage(cgImage: mask, options: [.colorSpace: NSNull()]).sized(size)
    }
}
