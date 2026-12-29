import Foundation
import Photos
import CoreImage
import UniformTypeIdentifiers
import ImageIO

enum ShareIssue: LocalizedError {
    case selection, unreadable(Int), render(Int), permission, invalidProfile
    var errorDescription: String? {
        switch self {
        case .selection: return "Choose between 1 and 50 still images in Photos."
        case .unreadable(let i): return "Couldn’t load photo \(i). Download it in Photos or remove it and share again."
        case .render(let i): return "Couldn’t edit photo \(i). Check free space or try a smaller batch."
        case .permission: return "Allow LumaRoll to add to Photos in Settings, then try again."
        case .invalidProfile: return "Copy a crop from LumaRoll → Edit profiles first."
        }
    }
}

final class PhotoShareJob {
    static let limit = 50
    let directory: URL
    let date = Date()

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumaShare-" + UUID().uuidString, isDirectory: true)
    }

    deinit { cleanUp() }
    func cleanUp() { try? FileManager.default.removeItem(at: directory) }

    static func providers(in items: [NSExtensionItem]) throws -> [NSItemProvider] {
        let providers = items.flatMap { $0.attachments ?? [] }
        guard (1...limit).contains(providers.count),
              providers.allSatisfy({ $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else {
            throw ShareIssue.selection
        }
        return providers
    }

    private func load(_ provider: NSItemProvider, index: Int) async throws -> URL {
        let typeID = provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
            ?? UTType.image.identifier
        return try await withCheckedThrowingContinuation { continuation in
            // Providers revoke this file when the callback returns.
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { [directory] url, _ in
                do {
                    guard let url, url.isFileURL,
                          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                          (1...160_000_000).contains(size),
                          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                          let uti = CGImageSourceGetType(source), let type = UTType(uti as String),
                          type.conforms(to: .image), let suffix = type.preferredFilenameExtension,
                          CGImageSourceGetCount(source) > 0 else { throw StudioError.unreadable }
                    let target = directory.appendingPathComponent("input-\(index)").appendingPathExtension(suffix)
                    try FileManager.default.copyItem(at: url, to: target)
                    continuation.resume(returning: target)
                } catch { continuation.resume(throwing: ShareIssue.unreadable(index + 1)) }
            }
        }
    }

    func stage(_ providers: [NSItemProvider], progress: @MainActor (Int) -> Void) async throws -> [URL] {
        guard (1...Self.limit).contains(providers.count) else { throw ShareIssue.selection }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        var urls: [URL] = []
        do {
            for (i, provider) in providers.enumerated() {
                try Task.checkCancellation()
                await progress(i + 1)
                urls.append(try await load(provider, index: i))
            }
            try Task.checkCancellation()
            return urls
        } catch {
            cleanUp()
            throw error
        }
    }

    private func image(_ url: URL, profile: EditProfile?, preview: Bool) throws -> CIImage {
        let input = try Images.load(url, maxSide: preview ? 800 : nil)
        guard let profile else { return input }
        let edit = profile.apply(to: Edit())
        let reading = edit.needsMeter ? PhotoMeter.analyze(try Images.load(url, maxSide: 320)) : nil
        let plan = RenderPlan(edit: edit, input: input.extent.size, date: date, meter: reading)
        return plan.render(input)
    }

    func preview(_ url: URL, profile: EditProfile?) async throws -> CGImage {
        try Task.checkCancellation()
        return try autoreleasepool { try Images.bitmap(image(url, profile: profile, preview: true)) }
    }

    func render(_ inputs: [URL], profile: EditProfile, progress: @MainActor (Int) -> Void) async throws -> [URL] {
        guard (1...Self.limit).contains(inputs.count) else { throw ShareIssue.selection }
        var results: [URL] = []
        do {
            for (i, source) in inputs.enumerated() {
                try Task.checkCancellation()
                await progress(i + 1)
                let url = directory.appendingPathComponent(String(format: "LumaRoll-%03d.png", i + 1))
                results.append(url)
                do {
                    try autoreleasepool {
                        let output = try image(source, profile: profile, preview: false).settingProperties([:])
                        try Images.context.writePNGRepresentation(of: output, to: url, format: .RGBA8,
                                                                  colorSpace: ColorLab.space)
                    }
                } catch { throw ShareIssue.render(i + 1) }
            }
            try Task.checkCancellation()
            return results
        } catch {
            for url in results { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    static func authorize() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ShareIssue.permission }
    }

    static func save(_ files: [URL]) async throws {
        guard !files.isEmpty else { throw ShareIssue.selection }
        try await PHPhotoLibrary.shared().performChanges {
            for file in files {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: file, options: nil)
            }
        }
    }

    static func sendToInbox(_ source: URL, folder: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString + "." + source.pathExtension
        let stage = folder.appendingPathComponent("." + name)
        defer { try? fm.removeItem(at: stage) }
        try fm.copyItem(at: source, to: stage)
        try fm.moveItem(at: stage, to: folder.appendingPathComponent(name))
    }
}
