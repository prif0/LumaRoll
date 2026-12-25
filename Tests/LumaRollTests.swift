import XCTest
import CoreImage
import AVFoundation
import UIKit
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

    func testPresetBankIsDistinctAndAmountZeroIsNeutral() throws {
        let source = try input(130)
        let original = try signature(source)
        XCTAssertEqual(Look.all.count, 48)
        XCTAssertEqual(Set(Look.all.map(\.name)).count, 48)
        var prints = Set<Data>()
        for look in Look.all {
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
        XCTAssertEqual(prints.count, 48)
    }

    func testAllDialsChangePixelsAndClamp() throws {
        let src = try input(210)
        let neutral = try signature(RenderPlan(edit: Edit(), input: src.extent.size).render(src))
        XCTAssertEqual(Dial.adjustments.count, 16)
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
                        motion: Motion(start: 0.15, end: 0.85, speed: 1.5, fps: 8))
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
