import XCTest
import CoreImage
import UIKit
@testable import LumaRoll

final class StageElevenTests: XCTestCase {
    func testEffectsKeepCropColorAndAdjustment() {
        var edit = Edit(look: "Roma", crop: Crop(aspect: .square))
        edit[.exposure] = 12
        edit[.blue] = HSL(hue: 15)
        let baseline = edit
        for item in EffectPreset.allCases {
            edit[.pixelate] = 82
            item.apply(to: &edit)
            XCTAssertTrue(item.matches(edit))
            XCTAssertEqual(EffectPreset.allCases.filter { $0.matches(edit) }.count, 1)
            for dial in Dial.effects { edit[dial] = 0 }
            XCTAssertEqual(edit, baseline)
        }
    }

    @MainActor
    func testDeliveryOrderAtomicityAndReactivation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MediaStore(root: root)
        let app = Studio(store: store)
        let inbox = root.appendingPathComponent("Inbox")
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        XCTAssertThrowsError(try PhotoDelivery.publish([source, root.appendingPathComponent("missing")], in: inbox))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty)
        try PhotoDelivery.publish([source, source], in: inbox)
        let ready = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil).first)
        let ids = try PhotoDelivery.read(ready).map { $0.1 }
        app.checkDeliveries(in: inbox)
        app.checkDeliveries(in: inbox)
        for _ in 0..<250 where app.receivedIDs.count < 2 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(app.receivedIDs, Set(ids))
        XCTAssertEqual(try store.read().projects.prefix(2).map(\.id), ids)
        XCTAssertEqual(app.current?.id, ids.first)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testModelOnPhotoAndAcrossTileEdge() throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        let photo = try Images.load(file, maxSide: 420)
        let crop = photo.cropped(to: CGRect(x: 0, y: 0, width: 193, height: 95))
        let output = try PhotoUpscaler.render(crop, amount: 1)
        XCTAssertEqual(output.extent.size, CGSize(width: 386, height: 190))
        let result = try Images.bitmap(output)
        let ordinary = try Images.bitmap(crop.sized(output.extent.size))
        let pixels = try XCTUnwrap(result.dataProvider?.data) as Data
        let baseline = try XCTUnwrap(ordinary.dataProvider?.data) as Data
        XCTAssertFalse(pixels == baseline)
        let shifted = crop.cropped(to: CGRect(x: 80, y: 0, width: 113, height: 95)).atOrigin()
        let alternate = try PhotoUpscaler.render(shifted, amount: 1)
        let edge = CGRect(x: PhotoUpscaler.step * 2 - 8, y: 0, width: 16, height: 190)
        func bytes(_ image: CIImage, _ rect: CGRect) throws -> [UInt8] {
            let pixels = try Images.bitmap(image.cropped(to: rect).atOrigin())
            return Array(try XCTUnwrap(pixels.dataProvider?.data) as Data)
        }
        let a = try bytes(output, edge)
        let b = try bytes(alternate, edge.offsetBy(dx: -160, dy: 0))
        let difference = zip(a, b).map { abs(Int($0.0) - Int($0.1)) }
        XCTAssertLessThanOrEqual(difference.max() ?? 999, 3)
        for point in [CGPoint(x: 0.14, y: 0.2), CGPoint(x: 0.87, y: 0.7)] {
            let sample = try XCTUnwrap(Channel.average(result, at: point))
            let reference = try XCTUnwrap(Channel.average(ordinary, at: point))
            for channel in 0..<3 { XCTAssertEqual(sample[channel], reference[channel], accuracy: 0.24) }
        }
    }

    func testNaturalModelPNGExport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let original = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        let sample = try Images.load(original, maxSide: 300)
        let url = root.appendingPathComponent("small.png")
        try Images.context.writePNGRepresentation(of: sample, to: url, format: .RGBA8, colorSpace: ColorLab.space)
        let store = MediaStore(root: root, sampleURL: url)
        let project = Project(file: "Amalfi.png")
        let result = try await store.export(project, all: [project], to: root, format: .png,
                                            detail: 1, mode: .natural)
        let photo = try Images.load(result)
        let plan = RenderPlan(edit: project.edit, input: sample.extent.size, date: project.created)
        XCTAssertEqual(photo.extent.width, plan.size.width * 2)
        XCTAssertEqual(photo.extent.height, plan.size.height * 2)
        let bitmap = try Images.bitmap(photo)
        let standard = try Images.bitmap(plan.render(sample).sized(photo.extent.size))
        for pt in [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.84, y: 0.8)] {
            let a = try XCTUnwrap(Channel.average(bitmap, at: pt))
            let b = try XCTUnwrap(Channel.average(standard, at: pt))
            for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: 0.22) }
        }
    }

    func testRejectOversizedOutputBeforePrediction() {
        XCTAssertTrue(PhotoUpscaler.accepts(CGSize(width: 4032, height: 3024)))
        XCTAssertFalse(PhotoUpscaler.accepts(CGSize(width: 4096, height: 4096)))
        XCTAssertFalse(PhotoUpscaler.accepts(CGSize(width: 5000, height: 1200)))
    }
}
