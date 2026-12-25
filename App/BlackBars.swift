import CoreImage

enum BlackBars {
    // Sample across each line while keeping one sample per source pixel along
    // the axis being trimmed. A dark scene alone isn't evidence of a border.
    static func content(in source: CIImage) -> CGRect? {
        let width = Int(source.extent.width.rounded()), height = Int(source.extent.height.rounded())
        guard min(width,height) >= 16, max(width,height) <= 32768 else { return nil }
        func margins(horizontal: Bool) -> (Int, Int) {
            let length = horizontal ? height : width
            let across = min(176, horizontal ? width : height)
            let w = horizontal ? across : length, h = horizontal ? length : across
            let image = source.sized(CGSize(width: w, height: h))
            var pixels = [UInt8](repeating: 0, count: w*h*4)
            pixels.withUnsafeMutableBytes {
                Images.context.render(image, toBitmap: $0.baseAddress!, rowBytes: w*4,
                                      bounds: image.extent, format: .RGBA8, colorSpace: ColorLab.space)
            }
            func line(_ i: Int) -> (black: Bool, content: Bool) {
                var dark = 0, visible = 0, sum = 0
                for j in 0..<across {
                    let p = (horizontal ? i*w+j : j*w+i)*4
                    guard pixels[p+3] >= 252 else { continue }
                    let peak = max(pixels[p],pixels[p+1],pixels[p+2])
                    if peak <= 8 { dark += 1 }
                    if peak > 18 { visible += 1 }
                    sum += Int(peak)
                }
                return (dark * 100 >= across * 99 && sum <= across * 4, visible * 8 >= across)
            }
            func scan(_ reverse: Bool) -> Int {
                func index(_ i: Int) -> Int { reverse ? length - 1 - i : i }
                var size = 0
                let limit = length * 45 / 100
                while size <= limit && line(index(size)).black { size += 1 }
                guard size >= 2, size <= limit else { return 0 }
                // Require a sharp transition. Preserve vignettes and gradual fades.
                guard line(index(size)).content || line(index(size+1)).content else { return 0 }
                return size
            }
            return (scan(false),scan(true))
        }
        // The rendered bitmap is top-down. Core Image crop rectangles start at the bottom.
        let (top, bottom) = margins(horizontal: true)
        let (left, right) = margins(horizontal: false)
        guard bottom+top+left+right > 0 else { return nil }
        let area = CGRect(x: left, y: bottom, width: width-left-right, height: height-bottom-top)
        guard area.width >= CGFloat(width) * 0.23, area.height >= CGFloat(height) * 0.23 else { return nil }
        return area.applying(CGAffineTransform(scaleX: 1/CGFloat(width), y: 1/CGFloat(height)))
    }
}

extension MediaStore {
    func detectBars(_ project: Project, second: Double) async throws -> CGRect? {
        let frame: CIImage
        if project.isVideo {
            frame = try await still(project, side: 4096, second: second)
        } else {
            frame = try Images.load(url(project))
        }
        return BlackBars.content(in: frame)
    }
}
