import Foundation
import CoreGraphics

extension Library {
    var photoProfile: EditProfile? {
        profiles?.first { $0.id == rolls[rollIndex].photoProfileID }
    }
    func initialEdit(video: Bool) -> Edit {
        let base = importRecipe?.style ?? Edit()
        guard !video, let photoProfile else { return base }
        return photoProfile.apply(to: base)
    }
}

extension Studio {
    @discardableResult
    func saveProfile(_ profile: EditProfile) -> Bool {
        guard !profile.name.isEmpty else { return false }
        var next = library
        var list = next.profiles ?? []
        list.removeAll { $0.id == profile.id }
        list.insert(profile, at: 0)
        next.profiles = list
        guard commit(next) else { return false }
        flash("Saved \(profile.name)")
        return true
    }

    func setPhotoProfile(_ id: UUID?) {
        var next = library
        guard id == nil || next.profiles?.contains(where: { $0.id == id }) == true else { return }
        let i = next.rollIndex
        next.rolls[i].photoProfileID = id
        commit(next)
    }

    func removeProfile(_ id: UUID) {
        var next = library
        next.profiles?.removeAll { $0.id == id }
        for i in next.rolls.indices where next.rolls[i].photoProfileID == id {
            next.rolls[i].photoProfileID = nil
        }
        commit(next)
    }
}

enum BatchSource: Equatable {
    case smart
    case current(Edit)
    case copied(Edit)
    case profile(EditProfile)
    case look(String, Edit)

    var title: String {
        switch self {
        case .smart: return "Smart Auto"
        case .current: return "This photo’s edits"
        case .copied: return "Copied edits"
        case .profile(let value): return value.name
        case .look(let name, _): return name
        }
    }

    var adjustable: Bool {
        switch self {
        case .current, .copied: return true
        default: return false
        }
    }
}

struct BatchPlan: Equatable {
    var source: BatchSource
    var scope: EditScope = .lookCrop
    var tone = AutoTone()

    func apply(_ target: Edit) -> Edit {
        switch source {
        case .smart: return target.smartEdit(tone)
        case .current(let edit), .copied(let edit): return scope.apply(edit, to: target)
        case .profile(let profile): return profile.apply(to: target)
        case .look(_, let style): return target.applyingStyle(style)
        }
    }

    func preview(_ project: Project) -> Project {
        var item = project
        item.edit = apply(project.edit)
        return item
    }

    func snapshots(_ projects: [Project], selected: Set<UUID>) -> [Project] {
        projects.filter { !$0.isVideo && selected.contains($0.id) }.map(preview)
    }
}

extension MediaStore {
    // Finish all renders before making one Photos change request. No partial
    // album is created on a render error or cancellation.
    func renderBatch(_ items: [Project], all: [Project], folder: URL,
                     progress: @MainActor (Int) -> Void) async throws -> [URL] {
        var files = [URL]()
        for (index, item) in items.enumerated() {
            try Task.checkCancellation()
            await progress(index + 1)
            files.append(try await export(item, all: all, to: folder, format: .jpeg, index: index + 1))
        }
        try Task.checkCancellation()
        return files
    }
}
