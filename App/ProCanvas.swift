import SwiftUI
import CoreImage

enum MaskTouch: String, CaseIterable {
    case place = "Place", paint = "Add", erase = "Erase"
}

struct MaskViewState: Equatable {
    var layers: [LocalMask]
    var overlay: UUID?
}

struct MaskPreview {
    let image: CGImage
    let method: MaskVision.Method?
    let eyes: Int
}

extension PreviewEngine {
    func maskPreview(_ source: CIImage, project: Project, state: MaskViewState) throws -> MaskPreview {
        try Task.checkCancellation()
        let vision = state.layers.contains(where: { $0.kind.smart }) ? MaskVision.analyze(source, id: project.id) : nil
        try Task.checkCancellation()
        let scale = min(1, 1152 / max(source.extent.width, source.extent.height))
        let input = source.sized(CGSize(width: round(source.extent.width * scale), height: round(source.extent.height * scale)))
        var edit = project.edit
        edit.design = Design()
        edit.masks = state.layers
        let plan = RenderPlan(edit: edit, input: input.extent.size, date: project.created,
                              meter: project.meter, maskID: project.id)
        let painted = plan.basePhoto(input)
        let output = plan.localEdits(painted, original: input, overlay: state.overlay, analysis: vision)
        try Task.checkCancellation()
        return MaskPreview(image: try Images.bitmap(output), method: vision?.method, eyes: vision?.eyes.count ?? 0)
    }
}

struct ProCanvas: View {
    let image: CGImage
    let layer: LocalMask?
    let touch: MaskTouch
    let diameter: Double
    let crop: Crop
    let originalSize: CGSize
    let finish: ([CGPoint]) -> Void
    @State private var path: [CGPoint] = []

    var body: some View {
        GeometryReader { canvas in
            let scale = min(canvas.size.width / CGFloat(image.width), canvas.size.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            Image(decorative: image, scale: 1).resizable()
                .frame(width: size.width, height: size.height)
                .overlay { if let layer { guide(layer, size: size) } }
                .clipped().contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    if let last = path.last, hypot(last.x - drag.location.x, last.y - drag.location.y) < 1 { return }
                    path.append(drag.location)
                }.onEnded { drag in
                    defer { path.removeAll() }
                    if path.last != drag.location { path.append(drag.location) }
                    guard size.width > 1, size.height > 1 else { return }
                    finish(path.map { CGPoint(x: min(1, max(0, $0.x / size.width)), y: min(1, max(0, 1 - $0.y / size.height))) })
                })
                .accessibilityElement(children: .ignore).accessibilityLabel("Mask canvas")
                .accessibilityIdentifier("mask-canvas")
                .accessibilityAction { finish([CGPoint(x: 0.5, y: 0.5)]) }
                .position(x: canvas.size.width / 2, y: canvas.size.height / 2)
        }
    }

    private func guide(_ layer: LocalMask, size: CGSize) -> some View {
        Canvas { ctx, _ in
            func project(_ p: CGPoint) -> CGPoint {
                let o = crop.sourcePoint(for: .zero, input: originalSize)
                let u = crop.sourcePoint(for: CGPoint(x: 1, y: 0), input: originalSize)
                let v = crop.sourcePoint(for: CGPoint(x: 0, y: 1), input: originalSize)
                let t = CGAffineTransform(a: u.x - o.x, b: u.y - o.y, c: v.x - o.x, d: v.y - o.y, tx: o.x, ty: o.y)
                let q = p.applying(t.inverted())
                return CGPoint(x: q.x * size.width, y: (1 - q.y) * size.height)
            }
            func ring(_ point: CGPoint, _ radius: Double) {
                let shape = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                ctx.stroke(shape, with: .color(.black.opacity(0.65)), lineWidth: 3)
                ctx.stroke(shape, with: .color(.white), lineWidth: 1.2)
            }
            if touch == .place && (layer.kind == .linear || layer.kind == .radial) {
                let a = path.first ?? project(layer.start)
                let b = path.last ?? project(layer.end)
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                ctx.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                if layer.kind == .radial { ring(a, hypot(a.x-b.x, a.y-b.y)) }
                ring(a, 7)
                ring(b, 4)
            } else if touch == .place && layer.kind == .eyes {
                if let point = path.last { ring(point, max(5, min(size.width, size.height) * layer.radius / 100)) }
            } else if let point = path.last {
                let d = min(size.width, size.height) * diameter / 100
                var line = Path()
                line.addLines(path)
                ctx.stroke(line, with: .color((touch == .erase ? Color.white : Color.red).opacity(0.4)),
                           style: StrokeStyle(lineWidth: d, lineCap: .round, lineJoin: .round))
                ring(point, d / 2)
            }
        }.allowsHitTesting(false)
    }
}
