import XCTest
import CoreImage
import AVFoundation
import UIKit
import SwiftUI
import UniformTypeIdentifiers
@testable import LumaRoll

final class LumaRollTests: XCTestCase {
    private var temp: URL!
    private var store: MediaStore!
    private var sample: Project!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        store = MediaStore(root: temp)
        sample = Project(file: "Amalfi.png")
    }
    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temp)
    }

    private func input(_ size: Int = 204) throws -> CIImage {
        try Images.load(store.url(sample), maxSide: size)
    }

    private func signature(_ image: CIImage) throws -> Data {
        let small = image.sized(CGSize(width: 37, height: 41))
        return try XCTUnwrap(try Images.bitmap(small).dataProvider?.data) as Data
    }

    @MainActor
    func testSharedPhotoUsesRollProfileAndDoesNotDuplicate() async throws {
        var library = Library()
        let crop = Crop(aspect: .square, zoom: 1.3)
        let profile = EditProfile(name: "Framed", scope: .crop, source: Edit(crop: crop))
        library.profiles = [profile]
        library.rolls[0].photoProfileID = profile.id
        try store.write(library)
        let app = Studio(store: store)
        let original = try store.url(sample)
        let id = UUID()
        let staging = temp.appendingPathComponent(id.uuidString).appendingPathExtension("png")
        try FileManager.default.copyItem(at: original, to: staging)
        app.receivePhoto(staging, pending: true)
        app.receivePhoto(staging, pending: true)
        for _ in 0..<240 where app.current?.id != id {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(app.current?.id, id)
        XCTAssertEqual(app.edit.crop, crop)
        XCTAssertEqual(try store.read().projects.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
    }

    func testScreenshotInsetsAcrossResolutions() throws {
        var edges = ScreenshotInsets(nil)
        XCTAssertNil(edges.rect)
        edges[.top] = 0.12
        edges[.bottom] = 0.31
        edges[.left] = 0.04
        edges[.right] = 0.08
        let crop = Crop(content: edges.rect)
        let frame = CGSize(width: 1000, height: 2000)
        XCTAssertEqual(crop.sourceRect(frame), CGRect(x: 40, y: 620, width: 880, height: 1140))
        XCTAssertEqual(crop.outputSize(for: CGSize(width: 500, height: 1000)), CGSize(width: 440, height: 570))
        edges[.bottom] = 2
        XCTAssertEqual(try XCTUnwrap(edges.rect).height, 0.05, accuracy: 0.0001)
        edges[.right] = -1
        XCTAssertEqual(edges[.right], 0)
    }

    @MainActor
    func testRollDefaultsProfilesAndLegacyLibrary() throws {
        var library = Library()
        library.rolls.append(Roll(name: "Framed"))
        library.activeRoll = library.rolls[1].id
        try store.write(library)
        let app = Studio(store: store)
        XCTAssertNil(app.library.profiles)
        let edit = Edit(look: "Roma", crop: Crop(aspect: .square, zoom: 1.2), design: Design(text: "Caption"))
        let profile = EditProfile(name: "Framed", scope: .crop, source: edit)
        XCTAssertTrue(app.saveProfile(profile))
        app.setPhotoProfile(profile.id)
        var saved = try store.read()
        XCTAssertEqual(saved.initialEdit(video: false), Edit(crop: edit.crop))
        XCTAssertEqual(saved.initialEdit(video: true), Edit())
        saved.activeRoll = saved.rolls[0].id
        XCTAssertEqual(saved.initialEdit(video: false), Edit())
        app.removeProfile(profile.id)
        XCTAssertNil(try store.read().rolls[1].photoProfileID)
    }

    @MainActor
    func testBatchScopesPreserveDestinationsAndVersions() throws {
        var source = Edit(look: "Roma", amount: 54, values: [.grain: 33],
                          crop: Crop(aspect: .story, turns: 1, mirrored: true, zoom: 1.5),
                          design: Design(layout: .film, text: "Photo"), lightPoint: CGPoint(x: 0.3, y: 0.7))
        source.strokes = [PaintStroke(tool: .brighten, strength: 44, sizePercent: 10, path: [.zero],
                                      crop: source.crop, sourceSize: CGSize(width: 400, height: 800))]
        let target = Edit(look: "Apricot", crop: Crop(aspect: .square), design: Design(text: "Other"),
                          motion: Motion(start: 0.15, end: 0.8, muted: true))
        XCTAssertEqual(EditScope.look.apply(source, to: target).crop, target.crop)
        XCTAssertEqual(EditScope.crop.apply(source, to: target).look, target.look)
        let both = EditScope.lookCrop.apply(source, to: target)
        XCTAssertEqual(both.crop, source.crop)
        XCTAssertEqual(both.look, source.look)
        XCTAssertEqual(both.design, target.design)
        XCTAssertNil(both.strokes)
        let full = EditProfile(name: "All", scope: .full, source: source)
        let applied = full.apply(to: target)
        XCTAssertEqual(applied.motion, target.motion)
        XCTAssertEqual(applied.strokes, source.strokes)
        XCTAssertEqual(applied.design, source.design)
        XCTAssertEqual(applied.lightPoint, source.lightPoint)
        var library = Library()
        library.profiles = [full]
        let items = (0..<50).map { _ in Project(file: "Amalfi.png", edit: target) }
        library.projects.append(contentsOf: items)
        try store.write(library)
        let studio = Studio(store: store)
        let ids = Set(items.map(\.id))
        let plan = BatchPlan(source: .copied(source))
        XCTAssertTrue(studio.batchChange(ids, plan.apply))
        XCTAssertTrue(studio.batchChange(ids, plan.apply))
        let saved = try store.read()
        XCTAssertEqual(saved.profiles?.first, full)
        XCTAssertEqual(saved.projects.first, library.projects.first)
        for item in saved.projects.dropFirst() {
            XCTAssertEqual(item.edit, both)
            XCTAssertEqual(item.versions?.count, 1)
            XCTAssertEqual(item.versions?.first?.edit, target)
        }
    }

    func testFramedBatchPreviewAndExport() async throws {
        let photo = try input(360)
        var projects = [Project]()
        let edges = CGRect(x: 0.05, y: 0.20, width: 0.9, height: 0.65)
        for width in [300, 500] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 2 * width)
            let box = Crop(content: edges).sourceRect(bounds.size)
            let content = photo.fill(box)
            let screen = content.composited(over: CIImage(color: .black).cropped(to: bounds))
            let url = temp.appendingPathComponent("screen-\(width).png")
            try Images.context.writePNGRepresentation(of: screen, to: url, format: .RGBA8, colorSpace: ColorLab.space)
            projects.append(try await store.importFile(PickedMedia(url: url, movie: false)))
        }
        let scan = try await store.detectBars(projects[0], second: 0)
        let box = try XCTUnwrap(scan)
        let preset = EditProfile(name: "Framed", scope: .lookCrop, source: Edit(look: "Roma", crop: Crop(content: box)))
        let plan = BatchPlan(source: .profile(preset))
        let selected = Set(projects.map(\.id))
        let items = plan.snapshots(projects + [Project(file: "skip.jpg")], selected: selected)
        XCTAssertEqual(items.count, 2)
        let files = try await store.renderBatch(items, all: projects, folder: temp) { _ in }
        XCTAssertEqual(files.count, 2)
        for (i, file) in files.enumerated() {
            let result = try Images.load(file)
            let source = try Images.load(store.url(projects[i]))
            XCTAssertEqual(result.extent.size, Crop(content: edges).outputSize(for: source.extent.size))
            XCTAssertEqual(items[i].edit, plan.preview(projects[i]).edit)
            XCTAssertEqual(items[i].edit.look, "Roma")
            XCTAssertEqual(projects[i].edit, Edit())
            XCTAssertNil(BlackBars.content(in: result))
        }
    }

    func testPresetBankIsDistinctAndAmountZeroIsNeutral() throws {
        let source = try input(130)
        let original = try signature(source)
        XCTAssertEqual(Look.all.count, 24)
        XCTAssertEqual(Set(Look.all.map(\.name)).count, 24)
        for retired in ["Ember", "Citrus", "Mist", "Nocturne", "Neon", "Ice", "Lagoon", "Sepia"] {
            XCTAssertFalse(Look.all.contains(Look.named(retired)))
            XCTAssertNotEqual(Look.named(retired), .neutral)
        }
        XCTAssertEqual(Look.all.prefix(3).map(\.name), ["Riviera", "Roma", "Apricot"])
        XCTAssertTrue(Look.all.allSatisfy { $0 != .neutral })
        XCTAssertEqual(Look.profiles.count, 60)
        XCTAssertFalse(Look.all.contains(Look.named("Sole")))
        XCTAssertNotEqual(Look.named("Sole"), .neutral)
        var prints = Set<Data>()
        for look in Look.profiles {
            try autoreleasepool {
                let e = Edit(look: look.name)
                let plan = RenderPlan(edit: e, input: source.extent.size)
                let applied = try signature(plan.render(source))
                XCTAssertNotEqual(applied, original, look.name)
                prints.insert(applied)
                var neutral = e
                neutral.amount = 0
                XCTAssertNil(ColorLab.cube(neutral))
            }
        }
        XCTAssertEqual(prints.count, 60)
    }

    func testAllDialsChangePixelsAndClamp() throws {
        let src = try input(210)
        let neutral = try signature(RenderPlan(edit: Edit(), input: src.extent.size).render(src))
        XCTAssertEqual(Dial.adjustments.count, 19)
        XCTAssertEqual(Dial.effects.count, 10)
        for tool in Dial.allCases {
            try autoreleasepool {
                var e = Edit()
                e[tool] = -500
                XCTAssertEqual(e[tool], tool.range.lowerBound)
                e[tool] = 500
                XCTAssertEqual(e[tool], tool.range.upperBound)
                e[tool] = 77
                let output = RenderPlan(edit: e, input: src.extent.size).render(src)
                XCTAssertEqual(output.extent, src.extent)
                XCTAssertNotEqual(try signature(output), neutral, tool.title)
                e[tool] = 0
                XCTAssertEqual(e, Edit())
            }
        }
    }

    func testHSLSelectivityAndWrapAround() {
        let red = SIMD3<Double>(0.84, 0.21, 0.23)
        let blue = SIMD3<Double>(0.17, 0.25, 0.93)
        let gray = SIMD3<Double>(repeating: 0.4)
        let adjustments = [(0.0, HSL(hue: 54, saturation: -44, lightness: 13))]
        XCTAssertGreaterThan(ColorLab.selective(red, adjustments).y, red.y)
        XCTAssertEqual(ColorLab.selective(gray, adjustments), gray)
        let untouched = ColorLab.selective(blue, adjustments)
        for i in 0...2 { XCTAssertEqual(untouched[i], blue[i], accuracy: 0.00001) }
        for channel in Channel.allCases {
            var e = Edit()
            e[channel] = HSL(hue: -22, saturation: 43, lightness: 30)
            XCTAssertNotNil(ColorLab.cube(e))
            e[channel] = HSL()
            XCTAssertEqual(e, Edit())
        }
    }

    func testCropAnglesPanAndMovieAlignment() throws {
        let src = try input()
        for aspect in Aspect.allCases {
            for turn in 0..<4 {
                let crop = Crop(aspect: aspect, turns: turn, mirrored: turn % 2 == 1,
                                zoom: 1.33, x: -0.91, y: 0.94, angle: turn % 2 == 0 ? 17 : -24)
                let edit = Edit(crop: crop)
                let plan = RenderPlan(edit: edit, input: src.extent.size)
                let result = plan.render(src)
                let aspectRatio = aspect.ratio ?? crop.rotatedSize(src.extent.size).width / crop.rotatedSize(src.extent.size).height
                XCTAssertEqual(result.extent.width / result.extent.height, aspectRatio, accuracy: 0.055)
                XCTAssertEqual(result.extent.origin, .zero)
                let movie = crop.outputSize(for: src.extent.size, movie: true)
                XCTAssertEqual(Int(movie.width) % 2, 0)
                XCTAssertEqual(Int(movie.height) % 2, 0)
                let cg = try Images.bitmap(result)
                XCTAssertGreaterThan(cg.width, 0)
            }
        }
    }

    func testLayoutsAndCompanionUse() throws {
        let source = try input(280)
        let original = try signature(RenderPlan(edit: Edit(), input: source.extent.size).render(source))
        for layout in Layout.allCases {
            try autoreleasepool {
                let recipe = Edit(design: Design.template(layout, keeping: ""))
                let plan = RenderPlan(edit: recipe, input: source.extent.size)
                let image = plan.render(source)
                XCTAssertEqual(image.extent, source.extent, layout.rawValue)
                if layout != .plain { XCTAssertNotEqual(try signature(image), original, layout.rawValue) }
            }
        }
        let extra = UUID()
        let e = Edit(design: Design(layout: .spread, extraID: extra))
        let fill = CIImage(color: .red).cropped(to: source.extent)
        let alone = RenderPlan(edit: e, input: source.extent.size).render(source)
        let joined = RenderPlan(edit: e, input: source.extent.size, companions: [extra: fill]).render(source)
        XCTAssertNotEqual(try signature(alone), try signature(joined))
    }

    func testHistoryGroupsAndRedoBranch() {
        var history = Timeline()
        var e = Edit()
        for i in 1...92 {
            let old = e
            e[.grain] = Double(i)
            history.record(old, e)
        }
        XCTAssertEqual(history.undo(e)[.grain], 91)
        XCTAssertTrue(history.canRedo)
        XCTAssertEqual(history.redo(Edit(values: [.grain: 91]))[.grain], 92)
        let previous = history.undo(e)
        history.record(previous, Edit(look: "Cove"))
        XCTAssertFalse(history.canRedo)
    }

    func testAllStoryTemplatesRenderUniquePrintsAndRetainCustomCaptions() throws {
        let src = try input(286)
        var seen = Set<Data>()
        let epoch = Date(timeIntervalSince1970: 1_700_000_000)
        for series in StorySeries.allCases {
            XCTAssertEqual(series.setting.captions.count, Story.layouts.count)
            for slot in Story.layouts.indices {
                try autoreleasepool {
                    let template = Story(series: series, slot: slot)
                    let edit = template.apply(to: Edit(), ratio: .portrait)
                    let plan = RenderPlan(edit: edit, input: src.extent.size, date: epoch)
                    let frame = plan.render(src)
                    XCTAssertEqual(frame.extent.width / frame.extent.height, 0.8, accuracy: 0.01)
                    let print = try signature(frame)
                    XCTAssertTrue(seen.insert(print).inserted, "Duplicate print \(template.id)")
                    let other = Edit(look: "Ink", design: Design(text: "Custom title"))
                    let changed = template.apply(to: other, ratio: .story)
                    XCTAssertEqual(changed.look, "Ink")
                    XCTAssertEqual(changed.design.text, "Custom title")
                    XCTAssertEqual(changed.crop.aspect, .story)
                    let roundTrip = try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(changed))
                    XCTAssertEqual(roundTrip, changed)
                }
            }
        }
        XCTAssertEqual(seen.count, 160)
    }

    func testPersistenceRollsAndPastePreserveFraming() throws {
        var model = try store.read()
        var e = Edit(look: "Milk", amount: 72)
        e[.dust] = 32
        e[.blue] = HSL(hue: 25, saturation: -16, lightness: -12)
        e.design.text = "Café 🌞"
        e.crop.aspect = .portrait
        e.motion.speed = 1.5
        model.projects.append(Project(file: "new.mov", isVideo: true, edit: e))
        let one = model.projects[0], two = model.projects[1]
        model.reorder(one.id, before: two.id)
        XCTAssertEqual(model.projects.first?.id, two.id)
        model.rolls.append(Roll(name: "Second"))
        model.recipes.append(Recipe(name: "Film", style: e))
        try store.write(model)
        let restored = try store.read()
        XCTAssertEqual(restored.projects, model.projects)
        XCTAssertEqual(restored.recipes.first?.style, e)
        XCTAssertEqual(restored.rolls.count, 2)
        let applied = e.applyingStyle(Edit(look: "Nocturne", values: [.brightness: 10]))
        XCTAssertEqual(applied.design, e.design)
        XCTAssertEqual(applied.motion, e.motion)
        XCTAssertEqual(applied.crop, e.crop)
        XCTAssertEqual(applied.look, "Nocturne")
        XCTAssertEqual(applied[.brightness], 10)
    }

    func testBrokenFileAndUnsafePathFailSafely() async throws {
        let bad = temp.appendingPathComponent("bad.jpg")
        try Data([0, 1, 2, 3]).write(to: bad)
        XCTAssertThrowsError(try Images.load(bad))
        XCTAssertThrowsError(try store.url(Project(file: "../bad.jpg")))
        XCTAssertThrowsError(try store.url(Project(file: "missing.png")))
        let corrupt = Data("invalid".utf8)
        let path = temp.appendingPathComponent("library.json")
        try corrupt.write(to: path)
        XCTAssertThrowsError(try store.read())
        XCTAssertEqual(try Data(contentsOf: path), corrupt)
        do {
            _ = try await store.importFile(PickedMedia.copy(bad, movie: false))
            XCTFail("Invalid asset imported")
        } catch { XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path)) }
    }

    func testImportExportJPEGPNGAndNonDestructiveDelete() async throws {
        let original = try store.url(sample)
        let sourceData = try Data(contentsOf: original)
        var project = try await store.importFile(PickedMedia.copy(original, movie: false))
        let local = try store.url(project)
        project.edit.look = "Riviera"
        project.edit.crop = Crop(aspect: .square, turns: 1)
        project.edit.design = Design(layout: .instant, text: "Amalfi", ink: .charcoal, y: 0.91)
        project.edit[.grain] = 20
        let source = try Images.load(original)
        let expected = min(source.extent.width, source.extent.height)
        for kind in PhotoFormat.allCases {
            let file = try await store.export(project, all: [project], to: temp, format: kind)
            let image = try Images.load(file)
            XCTAssertEqual(image.extent.size, CGSize(width: expected, height: expected))
            let actual = try signature(image)
            let plan = RenderPlan(edit: project.edit, input: source.extent.size, date: project.created)
            let predicted = try signature(plan.render(source))
            let diff = zip(actual, predicted).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(diff) / Double(actual.count), 6)
        }
        XCTAssertEqual(try Data(contentsOf: local), sourceData)
        try store.remove(project)
        try store.remove(sample)
        XCTAssertFalse(FileManager.default.fileExists(atPath: local.path))
        XCTAssertEqual(try Data(contentsOf: original), sourceData)
    }

    func testTwelveMegapixelOrientationAndExportPrivacy() async throws {
        Images.context.clearCaches()
        Images.cpu.clearCaches()
        let size = CGSize(width: 4032, height: 3024)
        let original = temp.appendingPathComponent("camera.jpg")
        try autoreleasepool {
            let chart = try input(900).fill(CGRect(origin: .zero, size: size))
            let cg = try Images.bitmap(chart)
            let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(original as CFURL,
                UTType.jpeg.identifier as CFString, 1, nil))
            let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 20.0, kCGImagePropertyGPSLatitudeRef: "N",
                                          kCGImagePropertyGPSLongitude: 40.0, kCGImagePropertyGPSLongitudeRef: "W"]
            let tags: [CFString: Any] = [kCGImagePropertyOrientation: 6, kCGImagePropertyGPSDictionary: gps,
                                       kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "Unit Test"]]
            CGImageDestinationAddImage(writer, cg, tags as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(writer))
        }
        func properties(_ url: URL) throws -> [CFString: Any] {
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        }
        let before = try properties(original)
        XCTAssertNotNil(before[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(before[kCGImagePropertyOrientation] as? Int, 6)
        var shot = try await store.importFile(PickedMedia.copy(original, movie: false))
        shot.edit = Edit(look: "Honey", amount: 70, values: [.contrast: 10, .vignette: 18, .grain: 24])
        let preview = try await store.still(shot, side: 1000)
        XCTAssertEqual(preview.extent.width, 750, accuracy: 1)
        XCTAssertEqual(preview.extent.height, 1000, accuracy: 1)
        let file = try await store.export(shot, all: [shot], to: temp, format: .jpeg)
        let result = try properties(file)
        XCTAssertEqual(result[kCGImagePropertyPixelWidth] as? Int, 3024)
        XCTAssertEqual(result[kCGImagePropertyPixelHeight] as? Int, 4032)
        XCTAssertEqual(result[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertNil(result[kCGImagePropertyGPSDictionary])
        let tiff = result[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        XCTAssertNil(tiff?[kCGImagePropertyTIFFArtist])
        XCTAssertNotNil(try properties(store.url(shot))[kCGImagePropertyGPSDictionary])
        let small = try Images.load(file, maxSide: 1000)
        let predicted = RenderPlan(edit: shot.edit, input: preview.extent.size).render(preview)
        let pixels = try signature(small)
        let diff = zip(pixels, try signature(predicted)).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        XCTAssertLessThan(Double(diff) / Double(pixels.count), 14.0)
    }

    func testMovieSizeCapAndAspectRoundTrip() throws {
        let sizes = [CGSize(width: 7680, height: 4320), CGSize(width: 1080, height: 1920),
                     CGSize(width: 3861, height: 2171)]
        for size in sizes {
            for ratio in Aspect.allCases {
                for turn in 0...3 {
                    let crop = Crop(aspect: ratio, turns: turn)
                    let actual = crop.outputSize(for: size, movie: true)
                    XCTAssertLessThanOrEqual(max(actual.width, actual.height), 3840)
                    XCTAssertEqual(Int(actual.width) % 2, 0)
                    XCTAssertEqual(Int(actual.height) % 2, 0)
                    let wanted = crop.window(crop.rotatedSize(size)).size
                    XCTAssertEqual(actual.width / actual.height, wanted.width / wanted.height, accuracy: 0.015)
                }
            }
        }
    }

    @MainActor
    func testFavoritesPersistWithoutChangingTheEdit() throws {
        let app = Studio(store: store)
        let before = app.edit
        app.toggleFavorite()
        XCTAssertTrue(Studio(store: store).favorite("Riviera"))
        XCTAssertEqual(app.edit, before)
        app.toggleFavorite()
        XCTAssertFalse(Studio(store: store).favorite("Riviera"))
        XCTAssertEqual(app.edit, before)
    }

    @MainActor
    func testSharedLooksArePrivateValidatedAndReusable() throws {
        var style = Edit(look: "Apricot", amount: 62, crop: Crop(aspect: .portrait),
                         design: Design(text: "PRIVATE PHOTO CAPTION"),
                         motion: Motion(start: 0.1, end: 0.8), autoTone: AutoTone(light: .lighter))
        style[.blue] = HSL(hue: 10, saturation: 12)
        style[.shadows] = 19
        style.colorMix = 77
        style.lightPoint = CGPoint(x: 0.2, y: 0.7)
        let recipe = Recipe(name: "Morning", style: style)
        let code = try XCTUnwrap(LookCode(recipe).encode())
        let json = try XCTUnwrap(Data(base64Encoded: String(code.dropFirst(LookCode.prefix.count))))
        let string = String(decoding: json, as: UTF8.self)
        for privateValue in [recipe.id.uuidString, "PRIVATE PHOTO CAPTION", "lightPoint", "design", "crop", "motion", "file"] {
            XCTAssertFalse(string.contains(privateValue))
        }
        let received = try XCTUnwrap(LookCode.decode(code))
        XCTAssertNotEqual(recipe.id, received.id)
        XCTAssertEqual(received.style, Edit().applyingStyle(style))
        XCTAssertNil(LookCode.decode("not a look"))
        XCTAssertNil(LookCode.decode(LookCode.prefix + String(repeating: "A", count: 17000)))
        var invalid = recipe
        invalid.style.amount = 400
        XCTAssertNil(LookCode.decode(try XCTUnwrap(LookCode(invalid).encode())))
        invalid.style = Edit(look: "fake")
        XCTAssertNil(LookCode.decode(try XCTUnwrap(LookCode(invalid).encode())))
        invalid.style = Edit(channels: [.orange: HSL(lightness: -101)])
        XCTAssertNil(LookCode.decode(try XCTUnwrap(LookCode(invalid).encode())))
        let app = Studio(store: store)
        XCTAssertTrue(app.acceptRecipe(code))
        XCTAssertNil(app.library.importRecipe)
        let saved = try XCTUnwrap(app.library.recipes.first)
        app.setImportRecipe(saved.id)
        app.renameRecipe(saved.id, "Apricot glow")
        XCTAssertEqual(try store.read().importRecipe?.name, "Apricot glow")
        app.batchChange(Set(app.library.projects.map(\.id))) { $0.applyingStyle(saved.style) }
        XCTAssertEqual(app.current?.edit, received.style)
        XCTAssertEqual(app.current?.versions?.count, 1)
        app.removeRecipe(saved.id)
        XCTAssertNil(try store.read().importRecipeID)
        XCTAssertEqual(app.current?.edit, received.style)
    }

    @MainActor
    func testSmartBatchBalancesEachPhotoAndPreservesEdits() throws {
        var library = Library()
        var dark = Project(file: "Amalfi.png", meter: PhotoMeter(key: 0.12, range: 0.4, chroma: 0.1, highlights: 0.5))
        dark.edit.crop = Crop(aspect: .square)
        dark.edit.autoTone = AutoTone()
        dark.edit[.contrast] = 7
        let bright = Project(file: "Amalfi.png", meter: PhotoMeter(key: 0.8, range: 0.9, chroma: 0.2, highlights: 0.97))
        library.projects += [dark, bright]
        try store.write(library)
        let app = Studio(store: store)
        let choice = AutoTone(character: .bold, lowLight: true)
        app.batchChange([dark.id, bright.id]) { $0.smartEdit(choice) }
        let saved = try store.read().projects
        XCTAssertEqual(saved[0], library.projects[0])
        XCTAssertEqual(saved[1].versions?.first?.edit, dark.edit)
        XCTAssertEqual(saved[1].edit.crop, dark.edit.crop)
        let first = saved[1].edit.resolved(using: saved[1].meter)
        let second = saved[2].edit.resolved(using: saved[2].meter)
        XCTAssertEqual(first[.contrast], 7)
        XCTAssertGreaterThan(first[.exposure], 0)
        XCTAssertLessThan(second[.exposure], 0)
        XCTAssertEqual(saved[2].edit.autoTone?.character, .bold)
        XCTAssertEqual(saved[2].versions?.first?.edit, bright.edit)
    }

    @MainActor
    func testBatchAutoVersionsAndRestore() throws {
        var library = Library()
        var second = Project(file: "Amalfi.png")
        second.edit.crop = Crop(aspect: .square, mirrored: true)
        second.edit[.grain] = 18
        library.projects.append(second)
        try store.write(library)
        let app = Studio(store: store)
        app.batchAuto(Set(library.projects.map(\.id)), lowLight: true)
        let saved = try store.read()
        XCTAssertTrue(saved.projects.allSatisfy { $0.edit.autoTone?.lowLight == true })
        XCTAssertEqual(saved.projects.last?.edit.crop, second.edit.crop)
        XCTAssertEqual(saved.projects.last?.edit[.grain], 18)
        XCTAssertEqual(saved.projects.last?.versions?.first?.edit, second.edit)
        app.saveVersion()
        app.saveVersion()
        XCTAssertEqual(app.current?.versions?.count, 2)
        let version = try XCTUnwrap(app.current?.versions?.first)
        app.removeVersion(version.id)
        XCTAssertEqual(try store.read().current?.versions?.first?.edit, library.current?.edit)
    }

    func testExportEdgeLimits() async throws {
        let file = try await store.export(sample, all: [sample], to: temp, format: .png, photoSize: .small)
        let image = try Images.load(file)
        XCTAssertEqual(max(image.extent.width, image.extent.height), 1080)
        XCTAssertEqual(PhotoSize.large.apply(image).extent, image.extent)
        let wide = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 4096, height: 1536))
        XCTAssertEqual(PhotoSize.large.apply(wide).extent.size, CGSize(width: 2048, height: 768))
        XCTAssertEqual(PhotoSize.full.apply(wide).extent.size, wide.extent.size)
    }

    @MainActor
    func testBatchPasteAndRollbackState() throws {
        var library = Library()
        var second = Project(file: "Amalfi.png")
        second.edit.crop.aspect = .story
        second.edit.motion.muted = true
        library.projects.append(second)
        try store.write(library)
        let app = Studio(store: store)
        app.clipboard = Edit(look: "Honey", design: Design(layout: .film))
        let ids = Set(library.projects.map(\.id))
        app.paste(ids)
        XCTAssertEqual(app.library.projects.last?.edit.crop.aspect, .story)
        XCTAssertEqual(app.library.projects.last?.edit.look, "Honey")
        app.paste(ids, exact: true)
        XCTAssertEqual(app.library.projects.last?.edit.design.layout, .film)
        XCTAssertTrue(app.library.projects.last?.edit.motion.muted == true)
        XCTAssertEqual(try store.read().projects, app.library.projects)
        app.delete([second.id])
        XCTAssertEqual(try store.read().projects.count, 1)
    }

    @MainActor
    func testRapidPreviewEndsAtFullQualityAndUndoesOnce() async throws {
        let app = Studio(store: store)
        app.load()
        for _ in 0..<100 where app.source == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let source = try XCTUnwrap(app.source)
        let original = app.edit
        app.startChange()
        for step in 1...50 {
            app.change { $0[.contrast] = Double(step) }
            if step.isMultiple(of: 10) { try await Task.sleep(for: .milliseconds(20)) }
        }
        app.finishChange()
        let final = try XCTUnwrap(app.current)
        XCTAssertEqual(final.edit[.contrast], 50)
        XCTAssertEqual(try store.read().current?.edit, final.edit)
        let expected = try await PreviewEngine.shared.preview(source, project: final, store: store,
                                                               projects: app.projects, time: 0)
        let wanted = try signature(CIImage(cgImage: expected))
        var match = false
        for _ in 0..<100 {
            if let frame = app.preview, frame.width == expected.width, frame.height == expected.height,
               try signature(CIImage(cgImage: frame)) == wanted { match = true; break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(match, "A stale or low resolution preview survived the gesture")
        XCTAssertNil(app.error)
        app.undo()
        XCTAssertEqual(app.edit, original)
        XCTAssertFalse(app.history.canUndo)
        app.redo()
        XCTAssertEqual(app.edit, final.edit)
    }

    @MainActor
    func testRollLifecyclePreservesOriginalsAndActiveProject() throws {
        let app = Studio(store: store)
        let original = try XCTUnwrap(app.current)
        app.removeEmptyRoll()
        XCTAssertEqual(app.library.rolls.count, 1)
        app.addRoll(" Travel ")
        XCTAssertNil(app.current)
        XCTAssertEqual(app.library.rolls.last?.name, "Travel")
        app.renameRoll("  Summer  ")
        XCTAssertEqual(try store.read().rolls.last?.name, "Summer")
        app.addSample()
        app.removeEmptyRoll()
        XCTAssertEqual(app.library.rolls.count, 2, "A non-empty roll must never be silently removed")
        let second = try XCTUnwrap(app.current)
        XCTAssertNotEqual(original.id, second.id)
        app.delete([second.id])
        app.removeEmptyRoll()
        XCTAssertEqual(try store.read().current, original)
        XCTAssertNoThrow(try store.url(original))
    }

    @MainActor
    func testContrastAndFallbackRenderer() throws {
        func luminance(_ color: Color) -> Double {
            var r = CGFloat(0), g = CGFloat(0), b = CGFloat(0), a = CGFloat(0)
            XCTAssertTrue(UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a))
            func linear(_ c: CGFloat) -> Double {
                let s = Double(c)
                return s < 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
            }
            return linear(r) * 0.2126 + linear(g) * 0.7152 + linear(b) * 0.0722
        }
        for theme in WorkspaceTheme.allCases {
            for background in [theme.base, theme.surface, theme.tile] {
                for text in [Palette.ink, theme.muted, Palette.gold] {
                    XCTAssertGreaterThanOrEqual((luminance(text) + 0.05) / (luminance(background) + 0.05), 4.5)
                }
            }
        }
        let frame = try input(260)
        let recipe = Edit(look: "Honey", values: [.vignette: 20, .grain: 46, .dust: 19],
                          design: Design(layout: .instant, text: "Fallback"))
        let rendered = RenderPlan(edit: recipe, input: frame.extent.size).render(frame)
        let cpu = try XCTUnwrap(Images.cpu.createCGImage(rendered, from: rendered.extent, format: .RGBA8,
                                                        colorSpace: ColorLab.space))
        XCTAssertEqual(cpu.width, Int(frame.extent.width))
        XCTAssertGreaterThan(Set(try signature(CIImage(cgImage: cpu))).count, 60)
    }

    func testFourthPhotoFeedsTheContactSheet() throws {
        let frame = try input(240)
        let token = UUID()
        let extra = CIImage(color: .green).cropped(to: frame.extent)
        let edit = Edit(design: Design(layout: .contact, fourthID: token))
        let base = RenderPlan(edit: edit, input: frame.extent.size).render(frame)
        let plan = RenderPlan(edit: edit, input: frame.extent.size, companions: [token: extra])
        let composed = plan.render(frame)
        let corner = CGRect(x: frame.extent.width * 0.6, y: frame.extent.height * 0.1,
                            width: 22, height: 22)
        XCTAssertNotEqual(try signature(base.cropped(to: corner)), try signature(composed.cropped(to: corner)))
    }

    func testVideoImportPortraitPlaybackAndExportWithAudio() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Portrait", withExtension: "mp4"))
        var clip = try await store.importFile(PickedMedia.copy(url, movie: true))
        let local = try store.url(clip)
        let info = try await MovieInfo.read(local)
        XCTAssertEqual(info.size.width, 192, accuracy: 1)
        XCTAssertEqual(info.size.height, 320, accuracy: 1)
        XCTAssertEqual(info.seconds, 3, accuracy: 0.05)
        let videoFrame = try await store.still(clip, side: 500, second: 0)
        let originalGeometry = try await Movie.build(url: local, project: clip, preview: true)
        XCTAssertEqual(originalGeometry.composition.renderSize, info.size)
        XCTAssertNotNil(originalGeometry.playerItem().videoComposition)
        let referenceFile = try await store.export(clip, all: [clip], to: temp, format: .jpeg, index: 1)
        let roundtrip = try await MovieInfo.frame(referenceFile, at: 0, maxSide: 500)
        XCTAssertEqual(roundtrip.extent, videoFrame.extent)
        let before = try signature(videoFrame), after = try signature(roundtrip)
        let diff = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        XCTAssertLessThan(Double(diff) / Double(before.count), 17, "Portrait output must match the source orientation")
        clip.edit = Edit(look: "Siena", crop: Crop(aspect: .square, turns: 1),
                        design: Design(layout: .negative, mat: .charcoal, text: "Test"),
                        motion: Motion(start: 0.15, end: 0.85, speed: 1.5, fps: 8),
                        autoTone: AutoTone(light: .lighter, character: .bold))
        for muted in [false, true] {
            clip.edit.motion.muted = muted
            let url = try await store.export(clip, all: [clip], to: temp, format: .png, index: muted ? 2 : 3)
            let output = try await MovieInfo.read(url)
            XCTAssertEqual(output.size, CGSize(width: 192, height: 192))
            XCTAssertEqual(output.seconds, 1.4, accuracy: 0.17)
            let asset = AVURLAsset(url: url)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(audio.count, muted ? 0 : 1)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let rate = try await XCTUnwrap(tracks.first).load(.nominalFrameRate)
            XCTAssertLessThanOrEqual(rate, 9)
            let frame = try await MovieInfo.frame(url, at: 0.5, maxSide: 512)
            XCTAssertGreaterThan(Set(try signature(frame)).count, 35, "Video output is blank")
        }
        XCTAssertEqual(try Data(contentsOf: local), try Data(contentsOf: url))
    }
}
