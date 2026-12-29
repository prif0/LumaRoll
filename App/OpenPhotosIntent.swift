import AppIntents
import Foundation
import UniformTypeIdentifiers

struct OpenPhotosIntent: AppIntent {
    static var title: LocalizedStringResource = "Edit Photos in LumaRoll"
    static var description = IntentDescription("Import up to 50 images and show editing choices.")
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Images", supportedTypeIdentifiers: ["public.image"])
    var images: [IntentFile]

    func perform() async throws -> some IntentResult {
        guard (1...PhotoShareJob.limit).contains(images.count) else { throw ShareIssue.selection }
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.complete])
        defer { try? fm.removeItem(at: scratch) }
        var inputs = [URL]()
        for (index, image) in images.enumerated() {
            try Task.checkCancellation()
            let file = scratch.appendingPathComponent(String(index))
            if let url = image.fileURL {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try fm.copyItem(at: url, to: file)
            } else {
                try image.data.write(to: file, options: .completeFileProtection)
            }
            inputs.append(file)
        }
        try PhotoDelivery.publish(inputs, in: PhotoInbox.local)
        await MainActor.run { NotificationCenter.default.post(name: PhotoInbox.changed, object: nil) }
        return .result()
    }
}
