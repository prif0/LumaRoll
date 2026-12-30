import Foundation
import UIKit
import UniformTypeIdentifiers
import ImageIO

// Use the system paste control when a sideloading signature cannot provision
// the same App Group for both processes. Only the type is checked at launch.
enum PhotoTransfer {
    static let marker = "app.prif0.lumaroll.photo-transfer"
    static let maximumBytes = 24 * 1024 * 1024
    static let lastHandled = "lastHandledPhotoTransfer"

    @MainActor static func copy(_ files: [URL]) throws {
        guard (1...50).contains(files.count) else { throw ShareIssue.selection }
        var remaining = maximumBytes
        var items: [[String: Any]] = []
        for url in files {
            try Task.checkCancellation()
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= remaining,
                  let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image)
            else { throw TransferError.tooLarge }
            remaining -= size
            // Keep bytes alive independently of the extension's temporary input.
            var item: [String: Any] = [type.identifier: try Data(contentsOf: url)]
            if items.isEmpty { item[marker] = Data("LumaRoll".utf8) }
            items.append(item)
        }
        let board = UIPasteboard.general
        board.setItems(items, options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 600)])
        guard board.contains(pasteboardTypes: [marker]) else { throw TransferError.unavailable }
    }

    @MainActor static func pending() -> Int? {
        let board = UIPasteboard.general
        guard board.contains(pasteboardTypes: [marker]),
              UserDefaults.standard.object(forKey: lastHandled) as? Int != board.changeCount else { return nil }
        return board.changeCount
    }

    // Clipboard providers often vend image data only, with no file URL.
    static func stage(_ providers: [NSItemProvider], directory: URL) async throws -> [URL] {
        guard (1...50).contains(providers.count) else { throw ShareIssue.selection }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var urls: [URL] = []
        for (i, item) in providers.enumerated() {
            try Task.checkCancellation()
            guard let type = item.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true })
            else { throw ShareIssue.unreadable(i + 1) }
            let dest = directory.appendingPathComponent("received-\(i)")
            let file: URL = try await withCheckedThrowingContinuation { continuation in
                item.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                    do {
                        guard let data, (1...160_000_000).contains(data.count) else { throw ShareIssue.unreadable(i + 1) }
                        try data.write(to: dest, options: .completeFileProtection)
                        continuation.resume(returning: dest)
                    } catch { continuation.resume(throwing: error) }
                }
            }
            urls.append(file)
        }
        return urls
    }
}

enum TransferError: LocalizedError {
    case tooLarge, unavailable
    var errorDescription: String? {
        switch self {
        case .tooLarge: return "Over 24 MB. Choose fewer photos or use Edit Photos in LumaRoll from Shortcuts."
        case .unavailable: return "Couldn’t prepare this transfer. Import with + in LumaRoll."
        }
    }
}
