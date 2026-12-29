import UIKit
import CoreImage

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
