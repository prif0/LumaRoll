import XCTest
import CoreImage
import UniformTypeIdentifiers
@testable import LumaRoll

final class ProTests: XCTestCase {
    private let size = CGSize(width: 240, height: 160)
    private func brightness(_ image: CIImage, x: Double, y: Double) throws -> Double {
        let pixel = try XCTUnwrap(Channel.average(try Images.bitmap(image), at: CGPoint(x: x, y: y)))
        return pixel[0]
    }

    func testManualShapesAndFeather() throws {
        var linear = LocalMask(.linear, start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5))
        let ramp = linear.field(size: size, vision: nil)
        XCTAssertGreaterThan(try brightness(ramp, x: 0.1, y: 0.5), try brightness(ramp, x: 0.9, y: 0.5))
        linear.inverted = true
        let flipped = linear.field(size: size, vision: nil)
        XCTAssertGreaterThan(try brightness(flipped, x: 0.9, y: 0.5), try brightness(flipped, x: 0.1, y: 0.5))
        var radial = LocalMask(.radial)
        let base = radial.field(size: size, vision: nil)
        XCTAssertGreaterThan(try brightness(base, x: 0.5, y: 0.5), 0.95)
        XCTAssertLessThan(try brightness(base, x: 0.98, y: 0.5), 0.05)
        radial.strokes = [MaskStroke(path: [radial.start], diameter: 0.25, erase: true)]
        XCTAssertLessThan(try brightness(radial.field(size: size, vision: nil), x: 0.5, y: 0.5), 0.05)
        var brush = LocalMask(.brush)
        brush.strokes = [MaskStroke(path: [radial.start], diameter: 0.25, erase: false)]
        XCTAssertGreaterThan(try brightness(brush.field(size: size, vision: nil), x: 0.5, y: 0.5), 0.95)
    }

    func testSubjectBackgroundAndEyeIsolation() throws {
        let box = CGRect(origin: .zero, size: size)
        let matte = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 120, height: 160))
            .composited(over: CIImage(color: .black).cropped(to: box))
        let vision = MaskVision(matte: matte, method: .outline,
            eyes: [EyeSpot(point: CGPoint(x: 0.2, y: 0.5), radius: 0.12)])
        for kind in [MaskKind.subject, .background, .eyes] {
            let field = LocalMask(kind).field(size: size, vision: vision)
            let left = try brightness(field, x: 0.2, y: 0.5)
            let right = try brightness(field, x: 0.8, y: 0.5)
            XCTAssertTrue(kind == .background ? right > left + 0.8 : left > right + 0.8)
        }
    }

    func testProfilesAndLegacyLibrary() throws {
        var edit = Edit(look: "Roma")
        edit.masks = LocalMask.canopy(crop: edit.crop, size: size)
        XCTAssertEqual(edit.masks?.count, 5)
        let full = EditProfile(name: "Wildlife", scope: .full, source: edit)
        let recovered = try JSONDecoder().decode(EditProfile.self, from: JSONEncoder().encode(full))
        XCTAssertEqual(recovered.apply(to: Edit()), edit)
        XCTAssertNil(EditScope.look.apply(edit, to: Edit()).masks)
        XCTAssertEqual(EditScope.look.apply(Edit(), to: edit).masks, edit.masks)
        let prior = try JSONEncoder().encode(Edit())
        XCTAssertNil(try JSONDecoder().decode(Edit.self, from: prior).masks)
    }

    @MainActor func testDataOnlyClipboardImportsInOrder() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let studio = Studio(store: MediaStore(root: root))
        let source = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        let bytes = try Data(contentsOf: source)
        let providers = (0...1).map { _ -> NSItemProvider in
            let item = NSItemProvider()
            item.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { callback in
                callback(bytes, nil)
                return nil
            }
            return item
        }
        studio.receivePaste(providers)
        for _ in 0..<300 where studio.importMessage != nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(studio.error)
        XCTAssertEqual(studio.receivedIDs.count, 2)
        XCTAssertEqual(studio.projects.count, 3)
        for item in studio.projects.prefix(2) {
            XCTAssertEqual(try Data(contentsOf: studio.store.url(item)), bytes)
        }
    }

    func testMaskedPNGExport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "coffee", withExtension: "png"))
        let store = MediaStore(root: root, sampleURL: source)
        var photo = Project(file: "Amalfi.png")
        photo.edit.masks = [LocalMask(.radial, values: [.exposure: 60])]
        let url = try await store.export(photo, all: [photo], to: root, format: .png)
        let input = try Images.load(source)
        let output = try Images.load(url)
        XCTAssertEqual(output.extent, input.extent)
        XCTAssertGreaterThan(try brightness(output, x: 0.5, y: 0.5), try brightness(input, x: 0.5, y: 0.5))
        XCTAssertEqual(try brightness(output, x: 0.04, y: 0.04), try brightness(input, x: 0.04, y: 0.04), accuracy: 0.04)
    }
}
