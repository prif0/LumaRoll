import Foundation
import CoreGraphics

enum EditScope: String, Codable, CaseIterable, Identifiable {
    case lookCrop = "Look + crop"
    case crop = "Crop only"
    case look = "Look only"
    case full = "Entire edit"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .crop: return "crop"
        case .look: return "camera.filters"
        case .lookCrop: return "crop.rotate"
        case .full: return "square.stack.3d.up"
        }
    }

    func apply(_ source: Edit, to target: Edit) -> Edit {
        var result = target
        switch self {
        case .look: result = target.applyingStyle(source)
        case .crop: result.crop = source.crop
        case .lookCrop:
            result = target.applyingStyle(source)
            result.crop = source.crop
        case .full:
            result = source
            result.motion = target.motion
        }
        return result
    }
}

struct EditProfile: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var scope: EditScope
    var edit: Edit

    init(name: String, scope: EditScope, source: Edit) {
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        self.scope = scope
        edit = scope.apply(source, to: Edit())
    }
    func apply(to target: Edit) -> Edit { scope.apply(edit, to: target) }
}
