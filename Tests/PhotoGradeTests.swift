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

    func testItaliaPresetsOnPhotographs() throws {
        let looks = Look.all.filter { $0.family == "Italia" }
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
            let meter = PhotoMeter.read(src)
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
            let tuning = AdaptiveGrade(try XCTUnwrap(recipe.autoTone), meter: meter,
                                       look: Look.named(recipe.look), mix: 0.81)
            corrections.insert(tuning.exposure)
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
}
