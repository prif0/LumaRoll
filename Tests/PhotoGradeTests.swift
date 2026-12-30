import XCTest
import CoreImage
import UIKit
@testable import LumaRoll

final class PhotoGradeTests: XCTestCase {
    private let names = ["astronaut", "coffee", "chelsea", "rocket"]

    private func photo(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: name == "rocket" ? "jpg" : "png"))
    }

    private func render(_ source: CIImage, _ meter: PhotoMeter, _ edit: Edit) throws -> CIImage {
        let plan = RenderPlan(edit: edit, input: source.extent.size, meter: meter)
        let cg = try Images.bitmap(plan.render(source))
        XCTAssertEqual(CGFloat(cg.width), source.extent.width)
        XCTAssertEqual(CGFloat(cg.height), source.extent.height)
        return CIImage(cgImage: cg)
    }

    private func attach(_ images: [CIImage], names: [String], columns: Int, title: String) throws {
        let photos = try images.map { UIImage(cgImage: try Images.bitmap($0)) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: columns * 332, height: (photos.count / columns) * 324)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let sheet = renderer.image { ctx in
            UIColor(white: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            for (i, photo) in photos.enumerated() {
                let x = CGFloat(i % columns) * 332, y = CGFloat(i / columns) * 324
                let scale = min(316 / photo.size.width, 268 / photo.size.height)
                let w = photo.size.width * scale, h = photo.size.height * scale
                photo.draw(in: CGRect(x: x + (332 - w) / 2, y: y + (282 - h) / 2, width: w, height: h))
                let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 19, weight: .medium),
                                                            .foregroundColor: UIColor.white]
                let label = names[i] as NSString
                label.draw(at: CGPoint(x: x + (332 - label.size(withAttributes: attrs).width) / 2, y: y + 283),
                           withAttributes: attrs)
            }
        }
        let file = XCTAttachment(image: sheet)
        file.name = title
        file.lifetime = .keepAlways
        add(file)
    }

    func testCanopyOnRealPhotos() throws {
        var photos = [CIImage]()
        var captions = [String]()
        for name in ["chelsea", "astronaut"] {
            let input = try Images.load(photo(name))
            let vision = MaskVision.analyze(input, id: nil)
            let size = input.extent.size
            var edit = Edit()
            edit.masks = LocalMask.canopy(crop: Crop(), size: size)
            let plan = RenderPlan(edit: edit, input: size)
            let output = plan.localEdits(input, original: input, analysis: vision)
            let matte = LocalMask(.subject).field(size: size, vision: vision)
            let fallback = try XCTUnwrap(SubjectFallback.predict(try Images.bitmap(input)))
            for field in [fallback, matte] {
                var luminance = [UInt8](repeating: 0, count: 100 * 100 * 4)
                let small = field.sized(CGSize(width: 100, height: 100))
                luminance.withUnsafeMutableBytes { raw in
                    Images.context.render(small, toBitmap: raw.baseAddress!, rowBytes: 400,
                                          bounds: small.extent, format: .RGBA8, colorSpace: ColorLab.space)
                }
                let count = stride(from: 0, to: luminance.count, by: 4).filter { luminance[$0] > 160 }.count
                XCTAssertGreaterThan(count, 1600, "Tiny fallback region on " + name)
                XCTAssertLessThan(count, 9300, "Mask selected the whole " + name + " photo")
            }
            let bitmap = try Images.bitmap(output)
            XCTAssertNotEqual(try XCTUnwrap(bitmap.dataProvider?.data) as Data,
                              try XCTUnwrap(Images.bitmap(input).dataProvider?.data) as Data)
            photos += [input, matte, CIImage(cgImage: bitmap)]
            captions += ["Source", "\(vision.method) · \(vision.eyes.count) eyes", "Canopy"]
        }
        try attach(photos, names: captions, columns: 3, title: "47-Canopy")
    }

    func testItaliaPresetsOnPhotographs() throws {
        let looks = Look.profiles.filter { $0.family == "Italia" }
        XCTAssertEqual(looks.count, 12)
        for name in names {
            let src = try Images.load(photo(name), maxSide: 500)
            let meter = PhotoMeter.read(src)
            let book = [Look.neutral, Look.named("Riviera"), Look.named("Roma")] + looks
            var photos = [CIImage]()
            var unique = Set<Data>()
            for style in book {
                let out = try render(src, meter, Edit(look: style.name))
                let reading = PhotoMeter.read(out)
                XCTAssertGreaterThan(reading.range, 0.1, style.name)
                XCTAssertLessThan(abs(reading.key - meter.key), 0.23, style.name)
                let thumb = try Images.bitmap(out.sized(CGSize(width: 36, height: 36)))
                unique.insert(try XCTUnwrap(thumb.dataProvider?.data) as Data)
                photos.append(out)
            }
            XCTAssertEqual(unique.count, book.count, name)
            try attach(photos, names: book.map(\.name), columns: 3, title: "Italia-\(name)")
        }
    }

    func testAutoLightAndStrengthOnPhotographs() throws {
        for name in names {
            let src = try Images.load(photo(name), maxSide: 500)
            let meter = PhotoMeter.analyze(src)
            let scene = try XCTUnwrap(meter.scene)
            let info = XCTAttachment(string: "\(name) \(scene.focus.rawValue) \(scene.box)")
            info.name = "Focus-\(name)"
            info.lifetime = .keepAlways
            add(info)
            var photos = [CIImage](), labels = [String]()
            var prior = [String: Double]()
            for light in AutoTone.Light.allCases {
                var spread = [Double]()
                for style in AutoTone.Character.allCases {
                    let auto = AutoTone(light: light, character: style)
                    let result = try render(src, meter, Edit(autoTone: auto))
                    let measured = PhotoMeter.read(result)
                    if let darker = prior[style.rawValue] {
                        XCTAssertGreaterThan(measured.key, darker + 0.018, "\(name) / \(light) / \(style)")
                    }
                    prior[style.rawValue] = measured.key
                    spread.append(measured.range)
                    photos.append(result)
                    labels.append("\(light.rawValue) · \(style.rawValue)")
                }
                XCTAssertGreaterThan(spread[2], spread[0], "\(name) / \(light)")
            }
            try attach(photos, names: labels, columns: 3, title: "Auto-\(name)")
        }
    }

    func testSmartCopiesMatchPreviewAndLeaveProjectsUntouched() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MediaStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        var library = Library()
        let portrait = try await store.importFile(PickedMedia.copy(photo("astronaut"), movie: false))
        let dusk = try await store.importFile(PickedMedia.copy(photo("rocket"), movie: false))
        let video = Project(file: "untouched.mp4", isVideo: true)
        library.projects += [portrait, video, dusk]
        try store.write(library)
        let tone = AutoTone(light: .lighter, character: .natural, amount: 50)
        let copies = SmartCopies(roll: library.projects, selected: [dusk.id, video.id, portrait.id], tone: tone)
        XCTAssertEqual(copies.items.map(\.id), [portrait.id, dusk.id])
        XCTAssertTrue(SmartCopies(roll: library.projects, selected: [], tone: tone).items.isEmpty)
        var tiles = [CIImage]()
        for (index, project) in [portrait, dusk].enumerated() {
            let copy = copies.items[index]
            XCTAssertEqual(copy, project.smartPreview(tone))
            XCTAssertEqual(copy.edit.autoTone?.amount, 50)
            let url = try store.url(project)
            let data = try Data(contentsOf: url)
            let input = try Images.load(url)
            let meter = try XCTUnwrap(project.meter)
            let half = try render(input, meter, copy.edit)
            var full = tone
            full.amount = nil
            let maximum = try render(input, meter, project.smartPreview(full).edit)
            let low = PhotoMeter.read(input).key
            let mid = PhotoMeter.read(half).key
            let high = PhotoMeter.read(maximum).key
            XCTAssertGreaterThan(mid, low)
            XCTAssertGreaterThan(high, mid)
            let exported = try await store.export(copy, all: library.projects, to: root, format: .png, index: index + 1)
            let result = try Images.load(exported)
            XCTAssertEqual(PhotoMeter.read(result).key, mid, accuracy: 0.008)
            XCTAssertEqual(try Data(contentsOf: url), data)
            tiles += [input, result, maximum]
        }
        XCTAssertEqual(try store.read().projects, library.projects)
        try attach(tiles, names: ["Before", "Lighter 50%", "Lighter 100%", "Before", "Lighter 50%", "Lighter 100%"],
                   columns: 3, title: "Smart-strength")
    }

    func testAdaptiveRecipePersistenceAndExports() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MediaStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let recipe = Edit(look: "Piazza", amount: 81, autoTone: AutoTone(light: .lighter, character: .soft))
        var library = Library()
        library.projects = []
        var corrections = Set<Double>()
        for (i, name) in names.enumerated() {
            var project = try await store.importFile(PickedMedia.copy(photo(name), movie: false))
            project.edit = project.edit.applyingStyle(recipe)
            let meter = try XCTUnwrap(project.meter)
            let controls = project.edit.resolved(using: meter)
            corrections.insert(controls[.exposure])
            XCTAssertNil(controls.autoTone)
            XCTAssertFalse(controls.channels.isEmpty, name)
            let src = try Images.load(store.url(project))
            let expected = try render(src, meter, project.edit)
            let url = try await store.export(project, all: [project], to: root, format: .png, index: i)
            let actual = try Images.load(url)
            XCTAssertEqual(expected.extent, actual.extent)
            XCTAssertEqual(PhotoMeter.read(expected).key, PhotoMeter.read(actual).key, accuracy: 0.008)
            library.projects.append(project)
        }
        XCTAssertGreaterThanOrEqual(corrections.count, 3)
        try store.write(library)
        XCTAssertEqual(try store.read().projects, library.projects)
        let legacy = try JSONEncoder().encode(Edit(look: "Roma"))
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("autoTone"))
        XCTAssertNil(try JSONDecoder().decode(Edit.self, from: legacy).autoTone)
    }

    func testAutoDialsAreTheRenderAndCanBeOverridden() throws {
        let src = try Images.load(photo("rocket"), maxSide: 420)
        let meter = PhotoMeter.analyze(src)
        var edit = Edit(autoTone: AutoTone())
        let plan = RenderPlan(edit: edit, input: src.extent.size, meter: meter)
        let visible = edit.resolved(using: meter)
        XCTAssertEqual(plan.edit, visible)
        XCTAssertNotEqual(visible[.exposure], 0)
        XCTAssertNotEqual(visible[.blue], HSL())
        let a = try Images.bitmap(plan.render(src))
        let b = try Images.bitmap(RenderPlan(edit: visible, input: src.extent.size, meter: meter).render(src))
        XCTAssertEqual(try XCTUnwrap(a.dataProvider?.data) as Data, try XCTUnwrap(b.dataProvider?.data) as Data)
        edit[.exposure] = 0
        edit[.blue] = HSL(hue: 13, saturation: -28, lightness: 25)
        edit.autoTone?.character = .bold
        let saved = try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(edit))
        let applied = saved.resolved(using: meter)
        XCTAssertEqual(applied[.exposure], 0)
        XCTAssertEqual(applied[.blue], edit[.blue])
        XCTAssertGreaterThan(applied[.contrast], visible[.contrast])
        let mode = try JSONDecoder().decode(AutoTone.self, from: Data(#"{"light":"Balanced","character":"Natural"}"#.utf8))
        let old = Edit(look: "Roma", autoTone: mode)
        XCTAssertNil(old.autoTone?.manual)
        XCTAssertNotNil(old.resolved(using: meter).autoTone)
    }

    func testLowLightAndSeasonalMixes() throws {
        let src = try Images.load(photo("astronaut"), maxSide: 460)
        let dim = src.applyingFilter("CIExposureAdjust", parameters: ["inputEV": -2.2])
        let meter = PhotoMeter.analyze(dim)
        let standard = try render(dim, meter, Edit(autoTone: AutoTone()))
        let lit = try render(dim, meter, Edit(autoTone: AutoTone(lowLight: true)))
        let key = PhotoMeter.read(lit).key
        XCTAssertGreaterThan(key, PhotoMeter.read(standard).key + 0.025)
        XCTAssertLessThan(key, PhotoMeter.read(src).key + 0.07)
        try attach([dim, standard, lit], names: ["Underexposed", "Auto", "Auto · Low light"],
                   columns: 3, title: "Recovery-portrait")
        let sample = try Images.load(XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png")), maxSide: 430)
        var results = [CIImage](), labels = [String]()
        for image in [src,sample] {
            results.append(image)
            labels.append("Original")
            var e = Edit()
            for style in ColorMix.seasons {
                style.apply(to: &e)
                XCTAssertEqual(e.channels, style.adjustments)
                XCTAssertTrue(style.matches(e))
                results.append(try render(image, PhotoMeter.read(image), e))
                labels.append(style.name)
            }
            ColorMix.accents[5].apply(to: &e)
            XCTAssertEqual(e[.blue].saturation, 32)
            XCTAssertEqual(e[.orange], ColorMix.seasons[3].adjustments[.orange])
            results.append(try render(image, PhotoMeter.read(image), e))
            labels.append("Summer + Blue")
        }
        try attach(results, names: labels, columns: 3, title: "Seasons-HSL")
    }

    func testBlackBarsTrimOnlySolidEdges() throws {
        let real = try Images.load(photo("coffee"), maxSide: 360)
        let rect = CGRect(x: 21, y: 36, width: 280, height: 176)
        let full = CGRect(x: 0, y: 0, width: 320, height: 240)
        func padded(_ frame: CGRect, _ color: CIColor) -> CIImage {
            real.fill(frame).composited(over: CIImage(color: color).cropped(to: full))
        }
        let framed = padded(rect, .black)
        let content = try XCTUnwrap(BlackBars.content(in: framed))
        var edit = Edit()
        edit.crop.content = content
        XCTAssertEqual(edit.crop.sourceRect(full.size), rect)
        let plan = RenderPlan(edit: edit, input: full.size)
        let trimmed = plan.render(framed)
        XCTAssertEqual(trimmed.extent.size, rect.size)
        XCTAssertNil(BlackBars.content(in: trimmed))
        try attach([framed,trimmed], names: ["Black bars", "Auto Crop"], columns: 2, title: "Bars-crop")
        edit.crop.turns = 1
        edit.crop.mirrored = true
        XCTAssertEqual(edit.crop.outputSize(for: full.size), CGSize(width: 176, height: 280))
        let side = CGRect(x: 0, y: 0, width: 320, height: 201)
        let single = try XCTUnwrap(BlackBars.content(in: padded(side, .black)))
        XCTAssertEqual(Crop(content: single).sourceRect(full.size), side)
        XCTAssertNil(BlackBars.content(in: padded(rect, .clear)))
        XCTAssertNil(BlackBars.content(in: padded(rect, CIColor(red: 0.06, green: 0.05, blue: 0.07))))
        XCTAssertNil(BlackBars.content(in: CIImage(color: .black).cropped(to: full)))
        XCTAssertNil(BlackBars.content(in: real))
    }

    func testBrushPlacementEraseAndHistory() throws {
        let box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let base = CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4)).cropped(to: box)
        let target = CGPoint(x: 0.29, y: 0.72)
        for turn in 0...3 {
            let crop = Crop(aspect: .portrait, turns: turn, mirrored: turn % 2 == 1, zoom: 1.1,
                            x: 0.25, y: -0.16, angle: 9)
            func stroke(_ tool: PaintTool) -> PaintStroke {
                PaintStroke(tool: tool, strength: 100, sizePercent: 24, path: [target], crop: crop, sourceSize: box.size)
            }
            var draft = BrushDraft([])
            draft.append(stroke(.brighten))
            let edit = Edit(crop: crop, strokes: draft.strokes)
            let plan = RenderPlan(edit: edit, input: box.size)
            let original = plan.crop(base)
            let image = plan.render(base)
            func key(_ input: CIImage, _ y: CGFloat) -> Double {
                let area = CGRect(x: plan.size.width * target.x - 3, y: plan.size.height * y - 3, width: 6, height: 6)
                return PhotoMeter.read(input.cropped(to: area)).key
            }
            XCTAssertGreaterThan(key(image, target.y), key(original, target.y) + 0.08)
            XCTAssertEqual(key(image, 0.28), key(original, 0.28), accuracy: 0.01)
            draft.append(stroke(.erase))
            let erased = RenderPlan(edit: Edit(crop: crop, strokes: draft.strokes), input: box.size).render(base)
            XCTAssertEqual(key(erased, target.y), key(original, target.y), accuracy: 0.01)
            draft.undo()
            XCTAssertEqual(draft.strokes, edit.strokes)
            draft.redo()
            draft.clear()
            draft.undo()
            XCTAssertEqual(draft.strokes.count, 2)
            draft.append(stroke(.darken))
            XCTAssertFalse(draft.canRedo)
            XCTAssertEqual(try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(edit)), edit)
            XCTAssertNil(Edit().applyingStyle(edit).strokes)
            XCTAssertEqual(edit.applyingStyle(Edit(look: "Roma")).strokes, edit.strokes)
        }
    }

    func testBrushOnPhotograph() throws {
        let photo = try Images.load(self.photo("coffee"), maxSide: 600)
        let meter = PhotoMeter.read(photo)
        func stroke(_ tool: PaintTool, _ amount: Double = 100) -> PaintStroke {
            PaintStroke(tool: tool, strength: amount, sizePercent: 38,
                        path: [CGPoint(x: 0.18, y: 0.55), CGPoint(x: 0.75, y: 0.55)],
                        crop: Crop(), sourceSize: photo.extent.size)
        }
        let changes: [[PaintStroke]] = [[], [stroke(.brighten)], [stroke(.darken)],
                                        [stroke(.soften)], [stroke(.desaturate)], [stroke(.brighten, 40)]]
        let images = try changes.map { try render(photo, meter, Edit(strokes: $0)) }
        let area = CGRect(x: photo.extent.midX - 60, y: photo.extent.midY - 25, width: 120, height: 62)
        let readings = images.map { PhotoMeter.read($0.cropped(to: area)) }
        XCTAssertGreaterThan(readings[1].key, readings[5].key)
        XCTAssertGreaterThan(readings[5].key, readings[0].key)
        XCTAssertLessThan(readings[2].key, readings[0].key)
        XCTAssertLessThan(readings[4].chroma, readings[0].chroma)
        let sharp = try Images.bitmap(images[0].cropped(to: area))
        let soft = try Images.bitmap(images[3].cropped(to: area))
        XCTAssertNotEqual(try XCTUnwrap(sharp.dataProvider?.data) as Data, try XCTUnwrap(soft.dataProvider?.data) as Data)
        try attach(images, names: ["Original", "Brighten", "Darken", "Soften", "Desaturate", "Brighten 40%"],
                   columns: 3, title: "Brush-effects")
    }

    func testEyedropperAndPlacedLightAcrossTransforms() throws {
        let box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let base = CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4)).cropped(to: box)
        let tile = CIImage(color: CIColor(red: 0.02, green: 0.4, blue: 0.93))
            .cropped(to: CGRect(x: 6, y: 140, width: 96, height: 60))
        let bitmap = try Images.bitmap(tile.composited(over: base))
        XCTAssertEqual(Channel.sample(bitmap, at: CGPoint(x: 0.2, y: 0.8)), .blue)
        XCTAssertNil(Channel.sample(bitmap, at: CGPoint(x: 0.2, y: 0.2)))
        XCTAssertEqual(Channel.closest(0.99, 0.1, 0.13), .red)
        let picked = CGPoint(x: 0.29, y: 0.68)
        for turn in 0...3 {
            for flip in [false, true] {
                let crop = Crop(aspect: .portrait, turns: turn, mirrored: flip, zoom: 1.1, x: 0.25,
                                y: -0.16, angle: 9, content: CGRect(x: 0.05, y: 0.12, width: 0.88, height: 0.8))
                let position = crop.sourcePoint(for: picked, input: box.size)
                let light = Edit(values: [.subject: 52], crop: crop, lightPoint: position)
                let plan = RenderPlan(edit: light, input: box.size)
                let image = plan.render(base)
                let area = CGRect(x: plan.size.width * picked.x - 1, y: plan.size.height * picked.y - 1,
                                  width: 2, height: 2)
                XCTAssertGreaterThan(PhotoMeter.read(image.cropped(to: area)).key, 0.49, "\(turn), \(flip)")
                XCTAssertNil(Edit().applyingStyle(light).lightPoint)
                XCTAssertEqual(try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(light)), light)
            }
        }
    }

    func testStrengthWhiteBalanceAndLeveling() throws {
        let sample = try Images.load(photo("rocket"), maxSide: 300)
        let meter = PhotoMeter.analyze(sample)
        var edit = Edit(autoTone: AutoTone())
        let full = edit.resolved(using: meter)
        edit.autoTone?.amount = 50
        let half = edit.resolved(using: meter)
        XCTAssertEqual(half[.exposure] * 2, full[.exposure], accuracy: 1)
        edit.autoTone?.amount = 0
        XCTAssertEqual(edit.resolved(using: meter), Edit())
        edit[.contrast] = 25
        XCTAssertEqual(edit.resolved(using: meter)[.contrast], 25)
        let amber = try XCTUnwrap(WhiteBalance.correction(SIMD3(0.65,0.53,0.47)))
        XCTAssertLessThan(amber.warmth, 0)
        let green = try XCTUnwrap(WhiteBalance.correction(SIMD3(0.5,0.64,0.5)))
        XCTAssertGreaterThan(green.tint, 0)
        XCTAssertNil(WhiteBalance.correction(SIMD3(1,1,1)))
        XCTAssertNil(WhiteBalance.correction(SIMD3(0.9,0.2,0.2)))
        XCTAssertEqual(PreviewEngine.levelAngle(CGAffineTransform(rotationAngle: .pi/18)), -10)
        XCTAssertNil(PreviewEngine.levelAngle(CGAffineTransform(rotationAngle: .pi/3)))
    }

    func testSelectiveColorAndQuickFixes() throws {
        let red = SIMD3<Double>(0.98,0.1,0.15)
        let blue = SIMD3<Double>(0.1,0.3,0.87)
        let neutralized = ColorLab.selective(blue, [], isolate: .red)
        XCTAssertEqual(neutralized.x, neutralized.y, accuracy: 0.001)
        XCTAssertEqual(neutralized.z, neutralized.y, accuracy: 0.001)
        XCTAssertEqual(ColorLab.selective(red, [], isolate: .red).x, red.x, accuracy: 0.001)
        let scene = try Images.load(XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png")), maxSide: 410)
        let meter = PhotoMeter.analyze(scene)
        var edit = Edit()
        edit.isolate = .red
        let isolated = try render(scene, meter, edit)
        edit.colorMix = 50
        let half = try render(scene, meter, edit)
        XCTAssertLessThan(PhotoMeter.read(isolated).chroma, PhotoMeter.read(half).chroma)
        XCTAssertLessThan(PhotoMeter.read(half).chroma, meter.chroma)
        edit.colorMix = 0
        XCTAssertNil(ColorLab.cube(edit))
        try attach([scene, half, isolated], names: ["Original", "Red · 50%", "Red · 100%"], columns: 3, title: "Mix-Red")
        let portrait = try Images.load(photo("astronaut"), maxSide: 410)
        let reading = PhotoMeter.analyze(portrait)
        var photos = [portrait], labels = ["Original"]
        for fix in QuickFix.allCases {
            let next = fix.applying(to: Edit(), meter: reading)
            XCTAssertNotEqual(next[fix.dial], 0)
            XCTAssertEqual(fix.applying(to: next, meter: reading), next)
            photos.append(try render(portrait, reading, next))
            labels.append(fix.rawValue)
        }
        try attach(photos, names: labels, columns: 3, title: "Quick-fixes")
    }

    func testLookSuggestionsOnPhotographs() throws {
        var sheets = [CIImage](), labels = [String]()
        var first = Set<String>()
        for name in names {
            let src = try Images.load(photo(name), maxSide: 380)
            let meter = PhotoMeter.analyze(src)
            let picks = LookPicks(meter)
            XCTAssertEqual(Set(picks.looks.map(\.name)).count, 6)
            XCTAssertTrue(picks.looks.allSatisfy { Look.all.contains($0) })
            if meter.scene?.focus == .face { XCTAssertEqual(picks.looks.first?.name, "Apricot") }
            first.insert(try XCTUnwrap(picks.looks.first).name)
            sheets.append(src)
            labels.append("Original")
            for look in picks.looks.prefix(2) {
                let amount = picks.amount(look)
                XCTAssertTrue((42...87).contains(amount))
                let edit = Edit(look: look.name, amount: amount)
                sheets.append(try render(src, meter, edit))
                labels.append("\(look.name) · \(Int(amount))%")
            }
        }
        XCTAssertGreaterThanOrEqual(first.count, 2)
        try attach(sheets, names: labels, columns: 3, title: "Picks-photographs")
    }

    func testPreviewLevelsAndWarnings() throws {
        let area = CGRect(x: 0, y: 0, width: 100, height: 100)
        let base = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: area)
        let dark = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 20))
        let light = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 75, width: 100, height: 25))
        let original = try Images.bitmap(dark.composited(over: light.composited(over: base)))
        let subject = try PreviewLevels(original)
        XCTAssertEqual(subject.count, 10000)
        XCTAssertEqual(subject.shadows, 2000)
        XCTAssertEqual(subject.highlights, 2500)
        XCTAssertEqual(subject.bins.reduce(0,+), 10000)
        let low = CGPoint(x: 0.5, y: 0.10), high = CGPoint(x: 0.5, y: 0.90)
        XCTAssertNil(Channel.sample(original, at: low))
        XCTAssertNil(Channel.sample(original, at: high))
        XCTAssertEqual(Channel.sample(subject.warning, at: low), .blue)
        XCTAssertEqual(Channel.sample(subject.warning, at: high), .red)
    }

    func testMatchPhotoStrengthAndColorOnly() throws {
        let source = try Images.load(photo("astronaut"), maxSide: 420)
        let start = PaletteReading(source)
        let meter = PhotoMeter.analyze(source)
        let matchSelf = ReferenceGrade(source: start, reference: start)
        let base = Edit(look: "Capri", crop: Crop(aspect: .square), design: Design(text: "Keep"))
        XCTAssertEqual(matchSelf.apply(base, meter: meter, percent: 100, includeLight: true), base)
        var examples = [CIImage](), labels = [String]()
        for referenceName in ["coffee", "rocket"] {
            let target = try Images.load(photo(referenceName), maxSide: 420)
            let reference = PaletteReading(target)
            let grade = ReferenceGrade(source: start, reference: reference)
            XCTAssertEqual(grade.apply(base, meter: meter, percent: 0, includeLight: true), base)
            let color = grade.apply(base, meter: meter, percent: 100, includeLight: false)
            XCTAssertEqual(color[.exposure], 0)
            XCTAssertEqual(color[.shadows], 0)
            XCTAssertEqual(color.crop, base.crop)
            XCTAssertEqual(color.design, base.design)
            XCTAssertEqual(color.look, base.look)
            let full = grade.apply(Edit(), meter: meter, percent: 100, includeLight: true)
            let half = grade.apply(Edit(), meter: meter, percent: 50, includeLight: true)
            XCTAssertEqual(full[.warmth], 2 * half[.warmth], accuracy: 1)
            XCTAssertLessThanOrEqual(abs(full[.warmth]), 28)
            XCTAssertGreaterThan(full[.warmth] * (reference.temperature - start.temperature), 0)
            XCTAssertLessThanOrEqual(abs(full[.orange].hue), meter.scene?.focus == .face ? 5 : 22)
            let matched = try render(source, meter, full)
            let result = PaletteReading(matched)
            XCTAssertLessThan(abs(result.temperature - reference.temperature), abs(start.temperature - reference.temperature))
            examples.append(contentsOf: [target, source, matched])
            labels.append(contentsOf: ["Reference", "Original", "Match · 100%"])
        }
        try attach(examples, names: labels, columns: 3, title: "Match-examples")
    }

    func testGraduatedLightZonesAndLegacySettings() throws {
        let full = CGRect(x: 0, y: 0, width: 160, height: 240)
        let sky = CIImage(color: CIColor(red: 0.55, green: 0.76, blue: 0.95))
            .cropped(to: CGRect(x: 0, y: 160, width: 160, height: 80))
        let base = CIImage(color: CIColor(red: 0.26, green: 0.23, blue: 0.20)).cropped(to: full)
        let src = sky.composited(over: base)
        let reading = Daylight.read(src)
        XCTAssertEqual(reading.position, 33, accuracy: 2)
        XCTAssertGreaterThan(reading.gap, 0.35)
        var meter = PhotoMeter.read(src)
        meter.scene = SceneReading(focus: .center, box: SceneReading.middle, subject: 0.3,
                                    sky: 0.24, shadows: 0.2, colors: [.blue: 0.3], daylight: reading)
        var edit = Edit(autoTone: AutoTone())
        let automatic = edit.resolved(using: meter)
        XCTAssertLessThan(automatic[.sky], 0)
        XCTAssertGreaterThan(automatic[.foreground], 0)
        XCTAssertEqual(automatic.splitHeight, reading.position)
        edit[.sky] = 0
        XCTAssertEqual(edit.resolved(using: meter)[.sky], 0)
        let old = try JSONDecoder().decode(AutoTone.self, from: Data(#"{"light":"Balanced","character":"Natural","manual":{"dials":[],"colors":[]}}"#.utf8))
        XCTAssertNil(old.landscape)
        XCTAssertEqual(Edit(autoTone: old).resolved(using: meter)[.foreground], 0)

        var adjusted = Edit(values: [.sky: -40], splitHeight: 33, feather: 12)
        let upper = try render(src, meter, adjusted)
        let upperReading = Daylight.read(upper)
        XCTAssertLessThan(upperReading.upper, reading.upper - 0.06)
        XCTAssertEqual(upperReading.lower, reading.lower, accuracy: 0.012)
        adjusted[.foreground] = 50
        let both = Daylight.read(try render(src, meter, adjusted))
        XCTAssertGreaterThan(both.lower, upperReading.lower + 0.04)
        let recipe = Recipe(name: "Coast", style: adjusted)
        let code = try XCTUnwrap(LookCode(recipe).encode())
        XCTAssertEqual(LookCode.decode(code)?.style, adjusted)
        XCTAssertEqual(Edit().applyingStyle(adjusted), adjusted)
        adjusted.feather = 180
        let invalid = try XCTUnwrap(LookCode(Recipe(name: "Coast", style: adjusted)).encode())
        XCTAssertNil(LookCode.decode(invalid))
    }

    func testGraduatedLightPhotographs() throws {
        let beach = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        var images = [CIImage](), labels = [String]()
        for source in [beach, try photo("rocket")] {
            let input = try Images.load(source, maxSide: 460)
            let meter = PhotoMeter.read(input)
            let split = source == beach ? 28.0 : 58.0
            let sky = Edit(values: [.sky: -45], splitHeight: split, feather: 52)
            var both = sky
            both[.foreground] = 42
            images.append(input)
            images.append(try render(input, meter, sky))
            images.append(try render(input, meter, both))
            labels.append(contentsOf: ["Original", "Sky –45", "Foreground +42"])
        }
        try attach(images, names: labels, columns: 3, title: "Daylight-zones")
    }

    func testRegionalMeterAndSubjectLightUseImageCoordinates() throws {
        let pixels = [Double](repeating: 0.4, count: 72 * 72)
        XCTAssertEqual(SceneReading.refine(SceneReading.middle, luminance: pixels, side: 72), SceneReading.middle)
        for start in [12, 44] {
            var textured = pixels
            for y in 24..<48 {
                for x in start..<(start+16) { textured[y*72+x] = x.isMultiple(of: 2) ? 0.7 : 0.15 }
            }
            let target = SceneReading.refine(SceneReading.middle, luminance: textured, side: 72)
            if start == 12 { XCTAssertLessThan(target.midX, 0.42) }
            else { XCTAssertGreaterThan(target.midX, 0.58) }
        }
        let all = CGRect(x: 0, y: 0, width: 180, height: 180)
        let top = CGRect(x: 0, y: 90, width: 180, height: 90)
        let base = CIImage(color: CIColor(red: 0.44, green: 0.44, blue: 0.44)).cropped(to: all)
        let blue = CIImage(color: CIColor(red: 0.21, green: 0.42, blue: 0.82)).cropped(to: top)
        let sky = blue.composited(over: base)
        XCTAssertGreaterThan(PhotoMeter.analyze(sky).scene?.sky ?? 0, 0.3)
        XCTAssertLessThan(PhotoMeter.analyze(sky.oriented(.down)).scene?.sky ?? 1, 0.03)
        var meter = PhotoMeter.read(base)
        meter.scene = SceneReading(focus: .face, box: CGRect(x: 0.42, y: 0.67, width: 0.16, height: 0.16),
                                   subject: 0.2, sky: 0, shadows: 0.12, colors: [:])
        let lit = try render(base, meter, Edit(autoTone: AutoTone()))
        let upper = lit.cropped(to: CGRect(x: 88, y: 133, width: 4, height: 4))
        let lower = lit.cropped(to: CGRect(x: 88, y: 43, width: 4, height: 4))
        XCTAssertGreaterThan(PhotoMeter.read(upper).key, PhotoMeter.read(lower).key + 0.02)
    }
}
