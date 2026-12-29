import XCTest
import UIKit
import CoreImage
import UniformTypeIdentifiers
@testable import LumaRoll

final class ShareBatchTests: XCTestCase {
    private let crop = Crop(content: CGRect(x: 0.05, y: 0.25, width: 0.9, height: 0.5))
    private var profile: EditProfile { EditProfile(name: "Framed", scope: .crop, source: Edit(crop: crop)) }

    private func provider(_ file: URL) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, fileOptions: [], visibility: .all) { give in
            give(file, false, nil)
            return nil
        }
        return provider
    }

    func testShareProfilesSyncRenameDeleteAndCropPastePrivacy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let privateID = UUID()
        let source = Edit(look: "Roma", crop: crop, design: Design(text: "Private caption", extraID: privateID))
        let full = EditProfile(name: "Portrait", scope: .full, source: source)
        var linked = full
        linked.edit.design.layout = .spread
        try ShareProfiles.write([full, profile, linked], to: folder)
        let profiles = ShareProfiles.read(from: folder)
        XCTAssertEqual(profiles.count, 2)
        XCTAssertNil(profiles.first?.edit.design.extraID)
        XCTAssertEqual(profiles.first?.edit.look, "Roma")
        XCTAssertEqual(ShareProfiles.preferred(profiles), profiles.last?.id)
        let code = try ShareProfiles.code(full)
        let pasted = try XCTUnwrap(ShareProfiles.decode(code))
        XCTAssertEqual(pasted.edit, Edit(crop: crop))
        XCTAssertNil(ShareProfiles.decode("not a profile"))
        var invalid = profile
        invalid.edit.crop.turns = -1
        XCTAssertNil(ShareProfiles.decode(try ShareProfiles.code(invalid)))
        var renamed = profile
        renamed.name = "Phone"
        try ShareProfiles.write([renamed], to: folder)
        XCTAssertEqual(ShareProfiles.read(from: folder), [renamed])
        try ShareProfiles.write([], to: folder)
        XCTAssertTrue(ShareProfiles.read(from: folder).isEmpty)
    }

    func testMultipleShareItemsAndFiftyPhotoLimit() throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        let a = NSExtensionItem(), b = NSExtensionItem()
        let providers = (0..<50).map { _ in provider(file) }
        a.attachments = Array(providers.prefix(23))
        b.attachments = Array(providers.dropFirst(23))
        let result = try PhotoShareJob.providers(in: [a,b])
        XCTAssertEqual(result.count, 50)
        XCTAssertTrue(zip(result, providers).allSatisfy { $0.0 === $0.1 })
        XCTAssertThrowsError(try PhotoShareJob.providers(in: []))
        XCTAssertThrowsError(try PhotoShareJob.providers(in: [a,b,a]))
        b.attachments = [NSItemProvider(object: "text" as NSString)]
        XCTAssertThrowsError(try PhotoShareJob.providers(in: [a,b]))
    }

    func testFramedShareBatchCropsEveryScreenshotInOrder() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = PhotoShareJob()
        var files = [URL]()
        let widths = [600, 400, 1200]
        for (i, width) in widths.enumerated() {
            let rect = CGRect(x: 0, y: 0, width: width, height: width * 2)
            let base = CIImage(color: .black).cropped(to: rect)
            let color = [CIColor.red, .green, .blue][i]
            let screen = CIImage(color: color).cropped(to: crop.sourceRect(rect.size)).composited(over: base)
            let file = folder.appendingPathComponent("screen\(i).png")
            try Images.context.writePNGRepresentation(of: screen, to: file, format: .RGBA8, colorSpace: ColorLab.space)
            files.append(file)
        }
        let originals = try files.map { try Data(contentsOf: $0) }
        let inputs = try await job.stage(files.map(provider)) { _ in }
        let preview = try await job.preview(inputs[0], profile: profile)
        XCTAssertEqual(preview.width, 360)
        XCTAssertEqual(preview.height, 400)
        let results = try await job.render(inputs, profile: profile) { _ in }
        XCTAssertEqual(results.count, widths.count)
        for (i, result) in results.enumerated() {
            let output = try Images.load(result)
            XCTAssertEqual(output.extent.width, CGFloat(widths[i]) * 0.9, accuracy: 0.01)
            XCTAssertEqual(output.extent.height, CGFloat(widths[i]))
            XCTAssertNil(BlackBars.content(in: output))
            let rgb = try XCTUnwrap(Channel.average(try Images.bitmap(output), at: CGPoint(x: 0.5,y: 0.5)))
            XCTAssertGreaterThan(rgb[i], 0.95)
        }
        job.cleanUp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: job.directory.path))
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, originals)
    }

    func testBrokenOrCancelledBatchCannotReturnPartialResults() async throws {
        let job = PhotoShareJob()
        let file = try XCTUnwrap(Bundle.main.url(forResource: "Amalfi", withExtension: "png"))
        let item = provider(file)
        let inputs = try await job.stage([item, provider(file)]) { _ in }
        try FileManager.default.removeItem(at: inputs[1])
        do {
            _ = try await job.render(inputs, profile: profile) { _ in }
            XCTFail("Failed second image returned a partial batch")
        } catch ShareIssue.render(2) {}
        let contents = try FileManager.default.contentsOfDirectory(atPath: job.directory.path)
        XCTAssertEqual(contents, [inputs[0].lastPathComponent])
        let cancelled = Task {
            try await job.render([inputs[0]], profile: profile) { _ in }
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("Cancelled operation returned a batch")
        } catch is CancellationError {}
        job.cleanUp()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}
