import SwiftUI
import CoreImage

struct PreviewLevels {
    let bins: [Int]
    let shadows: Int
    let highlights: Int
    let count: Int
    let warning: CGImage

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        var bytes = [UInt8](repeating: 0, count: w*h*4)
        bytes.withUnsafeMutableBytes {
            Images.context.render(CIImage(cgImage: image), toBitmap: $0.baseAddress!, rowBytes: 4*w,
                                  bounds: rect, format: .RGBA8, colorSpace: ColorLab.space)
        }
        var bins = [Int](repeating: 0, count: 128)
        var low = 0, high = 0, total = 0
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i+3] >= 250 {
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            let l = (54*r + 183*g + 19*b) / 256
            bins[l/2] += 1
            total += 1
            if max(r,g,b) <= 5 {
                low += 1
                bytes[i] = 45; bytes[i+1] = 111; bytes[i+2] = 246; bytes[i+3] = 255
            } else if min(r,g,b) >= 250 {
                high += 1
                bytes[i] = 255; bytes[i+1] = 60; bytes[i+2] = 51; bytes[i+3] = 255
            }
        }
        self.bins = bins
        shadows = low
        highlights = high
        count = total
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let tinted = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                   bytesPerRow: w*4, space: ColorLab.space,
                                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                   provider: provider, decode: nil, shouldInterpolate: true,
                                   intent: .defaultIntent) else { throw StudioError.output }
        warning = tinted
    }
}

extension PreviewEngine {
    func inspect(_ source: CIImage, project: Project, store: MediaStore, projects: [Project],
                 time: Double) throws -> (CGImage, PreviewLevels) {
        let bitmap = try preview(source, project: project, store: store, projects: projects, time: time)
        try Task.checkCancellation()
        return (bitmap, try PreviewLevels(bitmap))
    }
}

struct ZoomCanvas: View {
    let image: CGImage
    @Binding var zoom: CGFloat
    @State private var pan = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification: CGFloat = 1

    private func offset(_ size: CGSize, _ scale: CGFloat, _ move: CGSize) -> CGSize {
        let fit = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let limitX = max(0, (CGFloat(image.width) * fit * scale - size.width) / 2)
        let limitY = max(0, (CGFloat(image.height) * fit * scale - size.height) / 2)
        return CGSize(width: min(limitX, max(-limitX, move.width + pan.width)),
                      height: min(limitY, max(-limitY, move.height + pan.height)))
    }
    var body: some View {
        GeometryReader { bounds in
            let scale = min(6, max(1, zoom * magnification))
            Image(decorative: image, scale: 1)
                .resizable().scaledToFit()
                .frame(width: bounds.size.width, height: bounds.size.height)
                .scaleEffect(scale).offset(offset(bounds.size, scale, drag))
                .frame(width: bounds.size.width, height: bounds.size.height)
                .clipped().contentShape(Rectangle())
                .gesture(MagnificationGesture().updating($magnification) { value, state, _ in
                    state = value
                }.onEnded { factor in zoom = min(6, max(1, zoom * factor)) })
                .simultaneousGesture(DragGesture().updating($drag) { value, state, _ in
                    state = value.translation
                }.onEnded { value in pan = offset(bounds.size, zoom, value.translation) })
                .onTapGesture(count: 2) { zoom = zoom == 1 ? 3 : 1 }
                .onChange(of: zoom) { _, new in pan = offset(bounds.size, new, .zero) }
                .accessibilityLabel("Preview at \(Int(scale * 100)) percent")
        }
    }
}

struct DetailReview: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var warnings = false
    @State private var bitmap: CGImage?
    @State private var levels: PreviewLevels?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if let bitmap, let levels {
                    ZoomCanvas(image: warnings ? levels.warning : bitmap, zoom: $zoom)
                    HStack(spacing: 14) {
                        ForEach([1,2,4], id: \.self) { factor in
                            TabText(factor == 1 ? "Fit" : "\(factor)×", zoom == CGFloat(factor)) {
                                zoom = CGFloat(factor)
                            }.accessibilityIdentifier("zoom-\(factor)")
                        }
                        Spacer()
                        TabText("Warnings", warnings) { warnings.toggle() }
                            .accessibilityIdentifier("range-warning")
                    }
                    histogram(levels)
                    Text("Preview only · pinch to zoom and drag to pan")
                        .font(.caption).foregroundStyle(Palette.muted)
                } else if failed {
                    Text("Unable to analyze this preview.").frame(maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(Palette.base)
            .navigationTitle("Inspect detail").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("exit-detail")
                }
            }
        }
        .task {
            guard let source = studio.source, let item = studio.current else { failed = true; return }
            do {
                let reading = try await PreviewEngine.shared.inspect(source, project: item, store: studio.store,
                    projects: studio.projects, time: studio.playhead)
                bitmap = reading.0
                levels = reading.1
            } catch { failed = true }
        }
    }

    private func histogram(_ reading: PreviewLevels) -> some View {
        VStack(spacing: 9) {
            Canvas { context, size in
                let bins = reading.bins
                let peak = CGFloat(max(1, bins.max() ?? 1))
                let step = size.width / CGFloat(bins.count)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (i, n) in bins.enumerated() {
                    let y = size.height * (1 - sqrt(CGFloat(n) / peak))
                    path.addLine(to: CGPoint(x: CGFloat(i) * step, y: y))
                    path.addLine(to: CGPoint(x: CGFloat(i+1) * step, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(Palette.gold))
            }.frame(height: 68).background(Palette.tile)
                .accessibilityLabel("Brightness histogram from black to white")
            HStack {
                percent("Near black", reading.shadows, reading.count, .blue)
                Spacer()
                percent("Near white", reading.highlights, reading.count, .red)
            }
        }
    }

    private func percent(_ label: String, _ n: Int, _ total: Int, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
            Text(String(format: "%.1f%%", 100 * Double(n) / Double(max(1,total))))
                .monospacedDigit()
        }.font(.caption).accessibilityElement(children: .combine)
    }
}
