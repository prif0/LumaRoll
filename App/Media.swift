import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import CoreImage
import ImageIO

struct PickedMedia: Transferable {
    let url: URL
    let movie: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { file in
            try copy(file.file, movie: true)
        }
        FileRepresentation(importedContentType: .image) { file in
            try copy(file.file, movie: false)
        }
    }

    static func copy(_ original: URL, movie: Bool) throws -> PickedMedia {
        let name = UUID().uuidString
        let ext = original.pathExtension.isEmpty ? (movie ? "mov" : "jpg") : original.pathExtension
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name).appendingPathExtension(ext)
        try FileManager.default.copyItem(at: original, to: target)
        return PickedMedia(url: target, movie: movie)
    }
}

enum PhotoFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG", png = "PNG"
    var id: String { rawValue }
    var fileExtension: String { self == .jpeg ? "jpg" : "png" }
}

enum PhotoSize: String, CaseIterable {
    case full = "Full resolution", large = "2048 px", small = "1080 px"
    func apply(_ image: CIImage) -> CIImage {
        let width = image.extent.width, height = image.extent.height
        guard self != .full else { return image }
        let scale = (self == .large ? 2048.0 : 1080.0) / max(width, height)
        guard scale < 1 else { return image }
        let box = CGRect(x: 0, y: 0, width: max(1, (width * scale).rounded()),
                         height: max(1, (height * scale).rounded()))
        return image.clampedToExtent().applyingFilter("CILanczosScaleTransform",
            parameters: [kCIInputScaleKey: scale, "inputAspectRatio": 1]).cropped(to: box)
    }
}

struct MediaStore {
    let root: URL
    let sampleURL: URL?
    private var manifest: URL { root.appendingPathComponent("library.json") }
    private var originals: URL { root.appendingPathComponent("Originals", isDirectory: true) }

    init(root: URL? = nil, sampleURL: URL? = Bundle.main.url(forResource: "Amalfi", withExtension: "png")) {
        self.root = root ?? URL.applicationSupportDirectory.appendingPathComponent("LumaRoll", isDirectory: true)
        self.sampleURL = sampleURL
    }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return Library() }
        let saved = try JSONDecoder().decode(Library.self, from: Data(contentsOf: manifest))
        guard !saved.rolls.isEmpty, saved.allProjects.allSatisfy({ safeFileName($0.file) }) else {
            throw StudioError.invalidLibrary
        }
        return saved
    }

    func write(_ library: Library) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(library)
        try data.write(to: manifest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func safeFileName(_ name: String) -> Bool {
        !name.isEmpty && ![".", ".."].contains(name) && !name.contains("/") && !name.contains("\\")
    }

    func url(_ project: Project) throws -> URL {
        guard safeFileName(project.file) else { throw StudioError.missingFile }
        let result = project.sample ? sampleURL : originals.appendingPathComponent(project.file)
        guard let result, FileManager.default.fileExists(atPath: result.path) else { throw StudioError.missingFile }
        return result
    }

    func importFile(_ media: PickedMedia) async throws -> Project {
        defer { try? FileManager.default.removeItem(at: media.url) }
        let preview: CIImage
        if media.movie {
            _ = try await MovieInfo.read(media.url)
            preview = try await MovieInfo.frame(media.url, at: 0, maxSide: 320)
        } else {
            preview = try Images.load(media.url, maxSide: 320)
        }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        let filename = UUID().uuidString + "." + media.url.pathExtension
        let target = originals.appendingPathComponent(filename)
        try FileManager.default.moveItem(at: media.url, to: target)
        return Project(file: filename, isVideo: media.movie, meter: PhotoMeter.analyze(preview))
    }

    func meter(for project: Project) async throws -> PhotoMeter {
        if let saved = project.meter, saved.scene?.daylight != nil { return saved }
        let reference = try await still(project, side: 320, second: 0)
        if var saved = project.meter, saved.scene != nil {
            saved.scene?.daylight = Daylight.read(reference)
            return saved
        }
        return PhotoMeter.analyze(reference)
    }

    func remove(_ project: Project) throws {
        guard !project.sample, safeFileName(project.file) else { return }
        let target = originals.appendingPathComponent(project.file)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }

    func companions(for project: Project, in all: [Project], side: Int = 2200) throws -> [UUID: CIImage] {
        let d = project.edit.design
        guard d.layout.canCombine else { return [:] }
        var photos = [UUID: CIImage]()
        for key in Set([d.extraID, d.thirdID, d.fourthID].compactMap({ $0 })) {
            guard let companion = all.first(where: { $0.id == key && !$0.isVideo }) else { continue }
            photos[key] = try Images.load(url(companion), maxSide: side)
        }
        return photos
    }

    func still(_ project: Project, side: Int, second: Double? = nil) async throws -> CIImage {
        let input = try url(project)
        if project.isVideo {
            let point: Double
            if let second { point = second }
            else { point = try await MovieInfo.read(input).seconds * project.edit.motion.start }
            return try await MovieInfo.frame(input, at: point, maxSide: side)
        }
        return try Images.load(input, maxSide: side)
    }

    func thumbnail(_ project: Project, all: [Project], side: Int = 430, decoded: CIImage? = nil) async throws -> CGImage {
        let source: CIImage
        if let decoded { source = decoded } else { source = try await still(project, side: side) }
        try Task.checkCancellation()
        let extras = try companions(for: project, in: all, side: side)
        let reading = project.edit.needsMeter ? try await meter(for: project) : nil
        let plan = RenderPlan(edit: project.edit, input: source.extent.size, date: project.created,
                              companions: extras, meter: reading, maskID: project.id)
        return try Images.bitmap(plan.render(source))
    }

    func export(_ project: Project, all: [Project], to folder: URL, format: PhotoFormat,
                index: Int = 1, photoSize: PhotoSize = .full, detail: Double? = nil, mode: DetailMode = .restore,
                progress: @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        var project = project
        if project.edit.needsMeter { project.meter = try await meter(for: project) }
        let sourceURL = try url(project)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = project.isVideo ? "mp4" : format.fileExtension
        let output = folder.appendingPathComponent("LumaRoll-\(String(format: "%03d", index)).\(ext)")
        let extras = try companions(for: project, in: all, side: 4096)
        try Task.checkCancellation()
        if project.isVideo {
            let movie = try await Movie.build(url: sourceURL, project: project, companions: extras)
            try await movie.write(to: output)
        } else {
            try autoreleasepool {
                let source = try Images.load(sourceURL)
                let plan = RenderPlan(edit: project.edit, input: source.extent.size, date: project.created,
                                      companions: extras, meter: project.meter, maskID: project.id)
                // Re-encoding must not carry camera IDs, original GPS or EXIF orientation
                // into a shared file. Orientation has already been applied to the pixels.
                let rendered = plan.render(source)
                let image: CIImage
                if let detail {
                    image = try PhotoUpscaler.render(rendered, amount: detail, mode: mode, progress: progress).settingProperties([:])
                } else {
                    image = photoSize.apply(rendered).settingProperties([:])
                }
                try Task.checkCancellation()
                switch format {
                case .jpeg:
                    let q = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
                    try Images.context.writeJPEGRepresentation(of: image, to: output,
                                                               colorSpace: ColorLab.space, options: [q: 0.98])
                case .png:
                    try Images.context.writePNGRepresentation(of: image, to: output, format: .RGBA8,
                                                              colorSpace: ColorLab.space)
                }
            }
        }
        let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 else { throw StudioError.output }
        return output
    }

    static func authorizeSaving() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw StudioError.noPhotosAccess }
    }

    static func addToPhotos(_ urls: [URL]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let request = PHAssetCreationRequest.forAsset()
                let type: PHAssetResourceType = url.pathExtension == "mp4" ? .video : .photo
                request.addResource(with: type, fileURL: url, options: nil)
            }
        }
    }
}

struct ShareFiles: UIViewControllerRepresentable {
    let files: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PlayerSurface: UIViewRepresentable {
    var player: AVPlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }
    func updateUIView(_ uiView: Surface, context: Context) {
        uiView.playerLayer.player = player
    }
    static func dismantleUIView(_ uiView: Surface, coordinator: ()) { uiView.playerLayer.player = nil }
}
