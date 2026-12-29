import Foundation
import CoreGraphics

// The extension never reads the library manifest or any project photos.
enum ShareProfiles {
    static var group: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.prif0.lumaroll")
    }

    static func write(_ profiles: [EditProfile], to folder: URL) throws {
        // Compositions depending on other originals can only render in the editor.
        let supported = profiles.compactMap { profile -> EditProfile? in
            var p = profile
            let design = p.edit.design
            if design.layout.canCombine && [design.extraID, design.thirdID, design.fourthID].contains(where: { $0 != nil }) {
                return nil
            }
            p.edit.design.extraID = nil
            p.edit.design.thirdID = nil
            p.edit.design.fourthID = nil
            return p
        }
        try JSONEncoder().encode(supported).write(to: folder.appendingPathComponent("ShareProfiles.json"),
                                                  options: [.atomic, .completeFileProtection])
    }

    static func read(from folder: URL?) -> [EditProfile] {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("ShareProfiles.json")),
              let profiles = try? JSONDecoder().decode([EditProfile].self, from: data) else { return [] }
        return profiles.filter { !$0.name.isEmpty && valid($0.edit.crop) }
    }

    static func preferred(_ profiles: [EditProfile]) -> UUID? {
        let framed = profiles.filter { $0.name.caseInsensitiveCompare("Framed") == .orderedSame }
        if framed.count == 1 { return framed.first?.id }
        return profiles.count == 1 ? profiles.first?.id : nil
    }

    // Optional manual transfer for a locally signed phone without a shared container.
    // The clipboard format deliberately cannot represent a caption, photo or other edits.
    private struct CropCard: Codable {
        let name: String
        let crop: Crop
    }

    static func code(_ profile: EditProfile) throws -> String {
        let card = CropCard(name: profile.name, crop: profile.edit.crop)
        return "LumaCrop1." + (try JSONEncoder().encode(card)).base64EncodedString()
    }

    static func decode(_ string: String) -> EditProfile? {
        guard string.utf8.count <= 4096, string.hasPrefix("LumaCrop1."),
              let data = Data(base64Encoded: String(string.dropFirst("LumaCrop1.".count))),
              let card = try? JSONDecoder().decode(CropCard.self, from: data),
              !card.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              card.name.count <= 40, valid(card.crop) else { return nil }
        return EditProfile(name: card.name, scope: .crop, source: Edit(crop: card.crop))
    }

    private static func valid(_ crop: Crop) -> Bool {
        guard (0...3).contains(crop.turns), (1...5).contains(crop.zoom),
              (-25...25).contains(crop.angle), abs(crop.x) <= 1, abs(crop.y) <= 1 else { return false }
        guard let rect = crop.content else { return true }
        return rect.origin.x >= 0 && rect.origin.y >= 0 && rect.size.width >= 0.001
            && rect.size.height >= 0.001 && rect.maxX <= 1.000001 && rect.maxY <= 1.000001
    }
}
