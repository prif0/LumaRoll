import SwiftUI
import CoreImage

enum ImagePickerTool {
    case light, color, neutral
    var prompt: String {
        switch self {
        case .light: return "Tap where you want light"
        case .color: return "Tap a color in the photo"
        case .neutral: return "Tap a gray or white area"
        }
    }
}

extension Channel {
    static func closest(_ r: Double, _ g: Double, _ b: Double) -> Channel? {
        let high = max(r,g,b), d = high - min(r,g,b)
        guard d > 0.045 else { return nil }
        let sector = high == r ? (g-b)/d : (high == g ? 2+(b-r)/d : 4+(r-g)/d)
        let h = (sector * 60 + 360).truncatingRemainder(dividingBy: 360)
        func distance(_ c: Channel) -> Double {
            let diff = abs(c.center - h)
            return min(diff, 360 - diff)
        }
        return allCases.min(by: { distance($0) < distance($1) })
    }

    // Average a small area to avoid selecting a single grain or compression artifact.
    static func sample(_ image: CGImage, at point: CGPoint) -> Channel? {
        guard let rgb = average(image, at: point) else { return nil }
        return closest(rgb.x, rgb.y, rgb.z)
    }
    static func average(_ image: CGImage, at point: CGPoint) -> SIMD3<Double>? {
        let source = CIImage(cgImage: image)
        let x = point.x * source.extent.width, y = point.y * source.extent.height
        let box = CGRect(x: x.rounded() - 3, y: y.rounded() - 3, width: 7, height: 7)
            .intersection(source.extent)
        guard !box.isEmpty else { return nil }
        let average = source.applyingFilter("CIAreaAverage", parameters: [
            kCIInputExtentKey: CIVector(cgRect: box)
        ])
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes {
            Images.context.render(average, toBitmap: $0.baseAddress!, rowBytes: 4,
                                  bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                  format: .RGBA8, colorSpace: ColorLab.space)
        }
        guard rgba[3] > 128 else { return nil }
        return SIMD3(Double(rgba[0]), Double(rgba[1]), Double(rgba[2])) / 255
    }
}

extension Crop {
    // Invert crop(), including the rotation around the center of the mirrored image.
    // Both points are normalized from the lower left, independent of preview size.
    func sourcePoint(for point: CGPoint, input: CGSize) -> CGPoint {
        let content = sourceRect(input)
        let size = rotatedSize(content.size)
        let frame = window(size)
        let p = CGPoint(x: frame.minX + point.x * frame.width - size.width/2,
                        y: frame.minY + point.y * frame.height - size.height/2)
            .applying(CGAffineTransform(rotationAngle: -angle * .pi / 180))
        let x = 0.5 + (mirrored ? -p.x : p.x) / size.width
        let y = 0.5 + p.y / size.height
        let original: CGPoint
        switch turns % 4 {
        case 1: original = CGPoint(x: 1-y, y: x)
        case 2: original = CGPoint(x: 1-x, y: 1-y)
        case 3: original = CGPoint(x: y, y: 1-x)
        default: original = CGPoint(x: x, y: y)
        }
        return CGPoint(x: (content.minX + original.x * content.width) / input.width,
                       y: (content.minY + original.y * content.height) / input.height)
    }
}

extension Studio {
    func choose(_ tool: ImagePickerTool) {
        if picker == tool { picker = nil; return }
        if player != nil || preparing { pausePlayback() }
        picker = tool
    }

    func pickPoint(_ point: CGPoint) {
        guard let tool = picker, let preview, let source, editable else { return }
        if tool == .neutral {
            guard let rgb = Channel.average(preview, at: point),
                  let correction = WhiteBalance.correction(rgb) else {
                flash("Try a neutral midtone")
                return
            }
            let current = controls
            change {
                $0[.warmth] = current[.warmth] + correction.warmth
                $0[.tint] = current[.tint] + correction.tint
            }
            flash("White balance adjusted")
        } else if tool == .color {
            guard let band = Channel.sample(preview, at: point) else {
                flash("Try a more colorful spot")
                return
            }
            selectedChannel = band
            flash("\(band.rawValue.capitalized) selected")
        } else {
            let location = edit.crop.sourcePoint(for: point, input: source.extent.size)
            let value = controls[.subject]
            change { edit in
                edit.lightPoint = location
                edit[.subject] = value == 0 ? 24 : value
            }
            flash("Adjust the Subject slider")
        }
        picker = nil
    }
}

struct PointPickerLayer: View {
    @EnvironmentObject var studio: Studio
    let tool: ImagePickerTool
    let image: CGImage
    let size: CGSize

    var body: some View {
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        Color.clear.frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture { p in
                studio.pickPoint(CGPoint(x: p.x / width, y: 1 - p.y / height))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tool.prompt)
            .accessibilityIdentifier("point-picker")
            .accessibilityAction { studio.pickPoint(CGPoint(x: 0.5, y: 0.5)) }
            .overlay(alignment: .top) {
                Text(tool.prompt).font(.subheadline.weight(.medium))
                    .foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule()).padding(.top, 8)
                    .allowsHitTesting(false)
            }
    }
}
