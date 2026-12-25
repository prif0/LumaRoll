import UIKit
import SwiftUI
import CoreImage

enum StorySeries: String, CaseIterable, Codable, Identifiable {
    case voyage = "Postcards", night = "Darkroom", issue = "Editorial", journal = "Scrapbook"
    case summer = "Sun club", moon = "Orbit", flower = "Bloom", grid = "Blueprint"
    case minimal = "Minimal", analog = "Analog"
    var id: String { rawValue }

    struct Setting {
        let mat: Ink
        let detail: Ink
        let type: Lettering
        let captions: [String]
        init(_ mat: Ink, _ detail: Ink, _ type: Lettering, _ titles: String) {
            self.mat = mat
            self.detail = detail
            self.type = type
            self.captions = titles.components(separatedBy: " / ")
        }
    }
    var setting: Setting {
        switch self {
        case .voyage:
            return Setting(.cream, .poppy, .italic,
                "From here / A little getaway / Southbound / Lost in transit / The long way home / Off the coast / Wish you were here / VOYAGE / Two stops / Day trip / A weekend away / On the road / A view from here / The old town / Take me back / Letters home")
        case .night:
            return Setting(.charcoal, .butter, .mono,
                "FRAME 01 / Night study / CONTACT 07 / 8 MM / LAST SHOW / STILL LIFE / DARKROOM / NOIR / Before + after / Development / Index 24 / Night shift / Aperture / Low light / Test print / SILVER PRINT")
        case .issue:
            return Setting(.white, .charcoal, .serif,
                "In focus / Off duty / The archive / Behind the scenes / A short film / Field notes / Dispatch / ÉDITION / Side by side / Three studies / The collection / Still stories / Perspective / Form & light / The review / Plate one")
        case .journal:
            return Setting(.blush, .blue, .script,
                "A good day / Dear diary / Little things / Memories / Lately / Today / With love / Journal / You and me / My week / Life lately / Keep forever / Close to home / Here and now / Found paper / Made by hand")
        case .summer:
            return Setting(.butter, .poppy, .bold,
                "DAYLIGHT / Golden hour / NOON / ON REPEAT / Summer nights / POOLSIDE / Out of office / SOL / Then & now / Three days / SUN CLUB / High summer / Solar / BEACH CLUB / Endless days / Hot print")
        case .moon:
            return Setting(.blue, .lilac, .sans,
                "Blue hour / A quiet night / LUNAR / Galaxy / Nightfall / Focus / After hours / ORBIT / Phases / Three moons / Constellation / Sky study / Eclipse / Under the sky / Starlight / Nocturne")
        case .flower:
            return Setting(.mint, .poppy, .italic,
                "In bloom / Little joys / Wildflower / The garden / Spring light / Morning / Love notes / Flora / Together / Growing / Pressed petals / Field trip / A small world / Open air / Picked today / Botanical study")
        case .grid:
            return Setting(.blue, .mint, .mono,
                "PLATE 01 / Test study / SERIAL 135 / Camera roll / IN MOTION / Section A / Record / PLAN / Pair 02 / Triplicate / GRID 04 / Cut & paste / Detail / Elevation / Rough cut / Work print")
        case .minimal:
            return Setting(.white, .olive, .sans,
                "Pause / Today / Film notes / Found light / Still / In view / A moment / FORMA / Pair / Rhythm / Four frames / Layers / Light / Threshold / Slow days / Study 01")
        case .analog:
            return Setting(.charcoal, .poppy, .mono,
                "REWIND / Time capsule / ASA 400 / TAPE 01 / Home movie / REC / Date unknown / PLAY / Side A + B / Scene select / All takes / Outtakes / Lens / Fade in / Cut here / End credits")
        }
    }

    // A series-specific print mark stays independent of the editable title and photo grade.
    func draw(on ctx: CGContext, in rect: CGRect, design: Design) {
        let w = rect.width, h = rect.height
        let unit = min(w, h) / 1000
        let accent = setting.detail.color
        let bright = design.mat.foreground
        let right = design.layout != .arch
        let x = right ? 0.858 * w : 0.143 * w
        let y = (design.layout == .cover || design.y < 0.35) ? h * 0.82 : h * 0.146
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: unit, y: unit)
        func circle(_ radius: CGFloat, fill: UIColor? = nil) {
            let box = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
            if let fill { ctx.setFillColor(fill.cgColor); ctx.fillEllipse(in: box) }
            else { ctx.strokeEllipse(in: box) }
        }
        func segment(_ x: CGFloat, _ y: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: endX, y: endY))
            ctx.strokePath()
        }
        func number(_ value: String, size: CGFloat, color: UIColor) {
            let font = Lettering.mono.font(size)
            let attr: [NSAttributedString.Key:Any] = [.font: font, .foregroundColor: color]
            let dim = (value as NSString).size(withAttributes: attr)
            (value as NSString).draw(at: CGPoint(x: -dim.width / 2, y: -dim.height / 2), withAttributes: attr)
        }
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(4)
        switch self {
        case .voyage:
            ctx.rotate(by: -0.22)
            circle(60)
            circle(52)
            number("VIA", size: 29, color: accent)
            for i in -1...1 {
                let offset = CGFloat(i) * 14
                ctx.move(to: CGPoint(x: -142, y: offset))
                ctx.addCurve(to: CGPoint(x: -40, y: offset), control1: CGPoint(x: -105, y: offset + 17),
                             control2: CGPoint(x: -93, y: offset - 23))
                ctx.strokePath()
            }
        case .night:
            for i in 0..<4 {
                let cx = CGFloat(i) * 25 - 47
                ctx.setFillColor(accent.withAlphaComponent(CGFloat(i + 1) / 4).cgColor)
                ctx.fill(CGRect(x: cx, y: -26, width: 21, height: 52))
            }
        case .issue:
            ctx.setFillColor(design.mat.color.cgColor)
            ctx.fill(CGRect(x: -52, y: -49, width: 104, height: 98))
            number("Nº 1", size: 27, color: bright)
            ctx.setStrokeColor(bright.cgColor)
            ctx.setLineWidth(1.7)
            segment(-37, 22, 37, 22)
        case .journal:
            ctx.setLineCap(.round)
            ctx.rotate(by: 0.14)
            ctx.setLineWidth(8)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: -38, y: -8))
            path.addCurve(to: CGPoint(x: 48, y: 32), controlPoint1: CGPoint(x: -27, y: -147),
                          controlPoint2: CGPoint(x: 22, y: 118))
            path.addCurve(to: CGPoint(x: -73, y: 22), controlPoint1: CGPoint(x: 121, y: -67),
                          controlPoint2: CGPoint(x: -92, y: -36))
            path.addLine(to: CGPoint(x: -32, y: 36))
            path.addLine(to: CGPoint(x: -56, y: 58))
            accent.setStroke()
            path.lineWidth = 6
            path.stroke()
        case .summer:
            circle(34, fill: accent)
            for _ in 0..<14 { ctx.setLineWidth(7); segment(42, 0, 65, 0); ctx.rotate(by: .pi / 7) }
        case .moon:
            ctx.setStrokeColor(accent.cgColor)
            ctx.rotate(by: -0.41)
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: CGRect(x: -78, y: -26, width: 156, height: 52))
            circle(35, fill: accent)
            ctx.translateBy(x: 69, y: 10)
            circle(8, fill: .white)
        case .flower:
            for _ in 0..<7 {
                ctx.setFillColor(accent.cgColor)
                ctx.fillEllipse(in: CGRect(x: -17, y: -65, width: 34, height: 53))
                ctx.rotate(by: 2 * .pi / 7)
            }
            circle(20, fill: Ink.butter.color)
        case .grid:
            ctx.setLineWidth(2)
            for i in -3...3 {
                let t = CGFloat(i) * 18
                segment(t, -54, t, 54)
                segment(-54, t, 54, t)
            }
            ctx.setLineWidth(6)
            circle(38)
        case .minimal:
            ctx.setStrokeColor(bright.cgColor)
            ctx.setLineWidth(2)
            segment(0, -43, 0, 43)
            segment(-43, 0, 43, 0)
        case .analog:
            circle(17, fill: accent)
            ctx.translateBy(x: -68, y: 0)
            number("REC", size: 32, color: .white)
        }
    }
}

struct Story: Identifiable, Equatable {
    static let layouts: [Layout] = [.white, .instant, .negative, .film, .cinema, .viewfinder,
        .stamp, .cover, .spread, .triptych, .contact, .polaroids, .circle, .arch, .torn, .gallery]
    let series: StorySeries
    let slot: Int
    var id: String { "\(series.rawValue)-\(slot)" }
    var layout: Layout { Story.layouts[slot] }
    var title: String { series.setting.captions[slot] }
    var design: Design {
        let setting = series.setting
        var result = Design.template(layout, keeping: title)
        result.series = series
        result.mat = setting.mat
        result.face = setting.type
        result.ink = .white
        result.size = 6.3
        result.shadow = true
        switch layout {
        case .instant, .gallery:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.shadow = false
            result.y = 0.905
        case .cover:
            result.size = 12
            result.y = 0.119
        case .stamp:
            result.y = 0.791
            result.size = 5.0
        case .cinema:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.shadow = false
            result.y = 0.948
            result.size = 4.7
        case .circle:
            result.ink = result.mat.foreground == UIColor.white ? .white : .charcoal
            result.y = 0.963
            result.size = 3.4
            result.shadow = false
        case .triptych, .contact, .spread, .polaroids:
            result.y = 0.851
            result.size = 4.8
        case .viewfinder: result.y = 0.776
        default: result.y = 0.757
        }
        return result
    }

    func apply(to previous: Edit, ratio: Aspect) -> Edit {
        var result = previous
        var next = design
        let old = previous.design
        let oldDefault: String
        if let previousSeries = old.series, let index = Self.layouts.firstIndex(of: old.layout) {
            oldDefault = Story(series: previousSeries, slot: index).title
        } else { oldDefault = Design.template(old.layout, keeping: "").text }
        if !old.text.isEmpty && old.text != oldDefault { next.text = old.text }
        if next.layout.canCombine {
            next.extraID = old.extraID
            next.thirdID = old.thirdID
            next.fourthID = old.fourthID
        }
        result.design = next
        result.crop.aspect = ratio
        return result
    }
}

struct TemplatePicker: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var series = StorySeries.voyage
    @State private var aspect = Aspect.portrait
    @State private var selected: Story?
    @State private var reduced: CIImage?
    @State private var error: String?
    private var stories: [Story] { Story.layouts.indices.map { Story(series: series, slot: $0) } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 9) {
                Picker("Canvas", selection: $aspect) {
                    ForEach([Aspect.portrait, .story, .square, .original]) { size in Text(size.rawValue).tag(size) }
                }.pickerStyle(.segmented).padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(StorySeries.allCases) { item in
                            TabText(item.rawValue, item == series) { series = item; selected = nil }
                                .accessibilityIdentifier("collection-\(item.rawValue)")
                        }
                    }.padding(.horizontal, 18)
                }
                if let reduced {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 144, maximum: 260), spacing: 14)], spacing: 20) {
                            ForEach(stories) { story in
                                Button { selected = story } label: {
                                    templateCell(story, reduced)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("story-\(story.slot)")
                                .accessibilityLabel(story.title)
                                .accessibilityAddTraits(selected == story ? .isSelected : [])
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 7)
                    }.id(series)
                } else if let error {
                    ContentUnavailableView("Preview unavailable", systemImage: "photo", description: Text(error))
                } else { Spacer(); ProgressView(); Spacer() }
            }
            .background(Palette.base.ignoresSafeArea())
            .navigationTitle("Templates").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if let selected { studio.set(selected.apply(to: studio.edit, ratio: aspect)) }
                        dismiss()
                    }.disabled(selected == nil).accessibilityIdentifier("apply-template")
                }
            }
            .task {
                guard let source = studio.source else { return }
                let factor = min(1, 440 / max(source.extent.width, source.extent.height))
                let target = CGSize(width: max(1, round(source.extent.width * factor)),
                                    height: max(1, round(source.extent.height * factor)))
                do {
                    let bitmap = try await PreviewEngine.shared.bitmap(source.sized(target))
                    reduced = CIImage(cgImage: bitmap)
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func templateCell(_ story: Story, _ source: CIImage) -> some View {
        let recipe = story.apply(to: studio.edit, ratio: aspect)
        return VStack(alignment: .leading, spacing: 8) {
            StoryPreview(source: source, recipe: recipe)
                .overlay {
                    if selected == story {
                        RoundedRectangle(cornerRadius: 5).stroke(Palette.gold, lineWidth: 2).padding(-3)
                    }
                }
            Text(story.title).font(.subheadline.weight(.medium)).lineLimit(1)
                .foregroundStyle(selected == story ? Palette.gold : Palette.ink)
        }.contentShape(Rectangle())
    }
}

private struct StoryPreview: View {
    @EnvironmentObject var studio: Studio
    let source: CIImage
    let recipe: Edit
    @State private var preview: CGImage?
    @State private var failed = false
    var body: some View {
        let size = recipe.crop.outputSize(for: source.extent.size)
        Rectangle().fill(Palette.tile)
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay {
                if let preview { Image(decorative: preview, scale: 1).resizable().scaledToFit() }
                else if failed { Image(systemName: "photo.badge.exclamationmark") }
                else { ProgressView() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .task(id: recipe) {
                guard var item = studio.current else { return }
                preview = nil
                failed = false
                item.edit = recipe
                do {
                    let rendered = try await PreviewEngine.shared.preview(source, project: item, store: studio.store,
                                                                          projects: studio.projects, time: studio.playhead)
                    if !Task.isCancelled { preview = rendered }
                } catch { if !Task.isCancelled { failed = true } }
            }
    }
}
