import Foundation
import UniformTypeIdentifiers
import ImageIO

// Publish one completed directory, never a partially received batch.
enum PhotoDelivery {
    static func publish(_ sources: [URL], in folder: URL) throws {
        guard (1...PhotoShareJob.limit).contains(sources.count) else { throw ShareIssue.selection }
        let fm = FileManager.default
        let name = UUID().uuidString + ".batch"
        let staging = folder.appendingPathComponent("." + name, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.complete])
        defer { try? fm.removeItem(at: staging) }
        for (index, file) in sources.enumerated() {
            try Task.checkCancellation()
            guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  (1...160_000_000).contains(size),
                  let image = CGImageSourceCreateWithURL(file as CFURL, nil),
                  CGImageSourceGetCount(image) > 0, let key = CGImageSourceGetType(image),
                  let type = UTType(key as String), type.conforms(to: .image),
                  let suffix = type.preferredFilenameExtension else { throw ShareIssue.unreadable(index + 1) }
            let target = staging.appendingPathComponent(String(format: "%02d-", index) + UUID().uuidString)
                .appendingPathExtension(suffix)
            try fm.copyItem(at: file, to: target)
            try fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
        }
        try Task.checkCancellation()
        try fm.moveItem(at: staging, to: folder.appendingPathComponent(name, isDirectory: true))
    }

    static func read(_ folder: URL) throws -> [(URL, UUID)] {
        let props = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard props.isDirectory == true, props.isSymbolicLink != true else { throw ShareIssue.selection }
        let list = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles).sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard (1...PhotoShareJob.limit).contains(list.count) else { throw ShareIssue.selection }
        return try list.enumerated().map { i, file in
            let name = file.deletingPathExtension().lastPathComponent
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard name.hasPrefix(String(format: "%02d-", i)), let id = UUID(uuidString: String(name.dropFirst(3))),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, (1...160_000_000).contains(size),
                  UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true
            else { throw ShareIssue.unreadable(i + 1) }
            return (file, id)
        }
    }
}
