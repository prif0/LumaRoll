import Foundation
import CoreGraphics

enum Panel: String, CaseIterable, Identifiable {
    case looks = "Looks", adjust = "Adjust", color = "HSL", texture = "Effects"
    case crop = "Crop", pro = "Pro", design = "Studio", motion = "Video"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .looks: return "camera.filters"
        case .adjust: return "slider.horizontal.3"
        case .color: return "circle.lefthalf.filled"
        case .texture: return "sparkles"
        case .crop: return "crop"
        case .pro: return "square.3.layers.3d"
        case .design: return "square.on.square"
        case .motion: return "film"
        }
    }
}

enum Dial: String, Codable, CaseIterable, Identifiable {
    case exposure, subject, sky, foreground, brightness, contrast, highlights, shadows, whites, blacks, warmth, tint
    case saturation, vibrance, fade, clarity, sharpen, vignette, blur
    case grain, dust, scratches, halation, leak, paper, blinds, prism, pixelate, scanlines
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .exposure: return "plusminus.circle"
        case .subject: return "person.crop.rectangle"
        case .sky: return "cloud.sun"
        case .foreground: return "mountain.2"
        case .brightness: return "sun.max"
        case .contrast: return "circle.lefthalf.filled"
        case .highlights: return "sun.max.fill"
        case .shadows: return "moon.fill"
        case .whites: return "circle.fill"
        case .blacks: return "circle"
        case .warmth: return "thermometer.medium"
        case .tint: return "eyedropper"
        case .saturation: return "drop"
        case .vibrance: return "paintpalette"
        case .fade: return "sun.haze"
        case .clarity: return "viewfinder"
        case .sharpen: return "triangle"
        case .vignette: return "camera.aperture"
        case .blur: return "aqi.medium"
        case .grain: return "circle.dotted"
        case .dust: return "sparkles"
        case .scratches: return "line.diagonal"
        case .halation: return "sun.min"
        case .leak: return "sunrise"
        case .paper: return "doc"
        case .blinds: return "blinds.horizontal.closed"
        case .prism: return "triangle.lefthalf.filled"
        case .pixelate: return "squareshape.split.3x3"
        case .scanlines: return "tv"
        }
    }
    var positive: Bool {
        switch self {
        case .exposure, .subject, .sky, .foreground, .brightness, .contrast, .highlights, .shadows, .whites, .blacks,
             .warmth, .tint, .saturation, .vibrance: return false
        default: return true
        }
    }
    var range: ClosedRange<Double> { positive ? 0...100 : -100...100 }
    static let adjustments = Array(allCases.prefix { $0 != .grain })
    static let effects = Array(allCases.dropFirst(adjustments.count))
}

enum Channel: String, CaseIterable, Codable, Identifiable {
    case red, orange, yellow, green, aqua, blue, purple, pink
    var id: String { rawValue }
    var center: Double {
        switch self {
        case .red: return 0
        case .orange: return 30
        case .yellow: return 60
        case .green: return 120
        case .aqua: return 180
        case .blue: return 225
        case .purple: return 275
        case .pink: return 325
        }
    }
}

struct HSL: Equatable, Codable {
    var hue = 0.0
    var saturation = 0.0
    var lightness = 0.0
}

enum Aspect: String, CaseIterable, Codable, Identifiable {
    case original = "Original", square = "1:1", portrait = "4:5", story = "9:16"
    case print = "3:4", landscape = "4:3", wide = "16:9", film = "3:2", cinema = "2.39:1"
    var id: String { rawValue }
    var ratio: Double? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .portrait: return 0.8
        case .story: return 9.0 / 16
        case .print: return 0.75
        case .landscape: return 4.0 / 3
        case .wide: return 16.0 / 9
        case .film: return 1.5
        case .cinema: return 2.39
        }
    }
}

struct Crop: Codable, Equatable {
    var aspect: Aspect = .original
    var turns = 0
    var mirrored = false
    var zoom = 1.0
    var x = 0.0
    var y = 0.0
    var angle = 0.0
    var content: CGRect?

    func sourceRect(_ size: CGSize) -> CGRect {
        let full = CGRect(origin: .zero, size: size)
        guard let content else { return full }
        let box = content.applying(CGAffineTransform(scaleX: size.width, y: size.height))
        let area = CGRect(x: box.minX.rounded(), y: box.minY.rounded(),
                          width: box.maxX.rounded() - box.minX.rounded(),
                          height: box.maxY.rounded() - box.minY.rounded()).intersection(full)
        return area.isEmpty ? full : area
    }

    func rotatedSize(_ input: CGSize) -> CGSize {
        turns % 2 == 0 ? input : CGSize(width: input.height, height: input.width)
    }

    // An inscribed rectangle at the chosen angle prevents black wedges at the edges.
    func window(_ size: CGSize) -> CGRect {
        let ratio = aspect.ratio ?? size.width / max(1, size.height)
        let radians = angle * .pi / 180
        let a = abs(cos(radians)), b = abs(sin(radians))
        let height = min(size.width / (a * ratio + b), size.height / (a + b * ratio)) / max(1, zoom)
        let width = height * ratio
        let marginX = max(0, size.width - a * width - b * height) / 2
        let marginY = max(0, size.height - a * height - b * width) / 2
        let offset = CGPoint(x: min(1, max(-1, x)) * marginX, y: -min(1, max(-1, y)) * marginY)
            .applying(CGAffineTransform(rotationAngle: radians))
        return CGRect(x: (size.width - width) / 2 + offset.x, y: (size.height - height) / 2 + offset.y,
                      width: width, height: height)
    }

    func outputSize(for input: CGSize, movie: Bool = false) -> CGSize {
        let size = window(rotatedSize(sourceRect(input).size)).size
        let factor = movie ? min(1, 3840 / max(1, size.width, size.height)) : 1
        func align(_ n: CGFloat) -> CGFloat {
            movie ? max(2, floor(n * factor / 2) * 2) : max(1, round(n * factor))
        }
        return CGSize(width: align(size.width), height: align(size.height))
    }
}

enum Layout: String, Codable, CaseIterable, Identifiable {
    case plain = "Clean", white = "Mat", instant = "Instant", negative = "35 mm", film = "8 mm"
    case cinema = "Cinema", viewfinder = "Finder", stamp = "Postcard", cover = "Cover"
    case spread = "Diptych", triptych = "Triptych", contact = "Contact", polaroids = "Stack"
    case circle = "Porthole", arch = "Arch", torn = "Torn", tape = "Tape"
    case subtitles = "Subtitles", vhs = "VHS", date = "Datestamp", gallery = "Gallery"
    var id: String { rawValue }
    var canCombine: Bool { [.spread, .triptych, .contact, .polaroids].contains(self) }
}

enum Ink: String, Codable, CaseIterable, Identifiable {
    case cream, charcoal, poppy, butter, olive, blush, blue, lilac, white, mint
    var id: String { rawValue }
    var hex: UInt32 {
        switch self {
        case .cream: return 0xfff4d8
        case .charcoal: return 0x19181a
        case .poppy: return 0xe03821
        case .butter: return 0xffda73
        case .olive: return 0x4d5534
        case .blush: return 0xf8c0bb
        case .blue: return 0x253e87
        case .lilac: return 0xd1bdef
        case .white: return 0xffffff
        case .mint: return 0xb3d7c9
        }
    }
}

enum Lettering: String, Codable, CaseIterable, Identifiable {
    case serif = "Serif", italic = "Italic", sans = "Modern", mono = "Mono", bold = "Poster", script = "Script"
    var id: String { rawValue }
}

struct Design: Codable, Equatable {
    var layout: Layout = .plain
    var mat: Ink = .cream
    var text = ""
    var face: Lettering = .serif
    var ink: Ink = .white
    var size = 6.0
    var x = 0.5
    var y = 0.82
    var shadow = true
    var extraID: UUID?
    var thirdID: UUID?
    var series: StorySeries?
    var fourthID: UUID?
}

struct Motion: Codable, Equatable {
    var start = 0.0
    var end = 1.0
    var speed = 1.0
    var muted = false
    var fps = 0
    func seconds(for duration: Double) -> Double {
        duration * (end - start) / speed
    }
}

struct Edit: Codable, Equatable {
    var look = "Original"
    var amount = 100.0
    var values: [Dial: Double] = [:]
    var channels: [Channel: HSL] = [:]
    var crop = Crop()
    var design = Design()
    var motion = Motion()
    var autoTone: AutoTone?
    var lightPoint: CGPoint?
    var colorMix: Double?
    var isolate: Channel?
    var splitHeight: Double?
    var feather: Double?
    var strokes: [PaintStroke]?
    var masks: [LocalMask]?

    subscript(dial: Dial) -> Double {
        get { values[dial] ?? 0 }
        set {
            autoTone?.manual?.dials.insert(dial)
            let clamped = min(dial.range.upperBound, max(dial.range.lowerBound, newValue))
            values[dial] = clamped == 0 ? nil : clamped
        }
    }
    subscript(channel: Channel) -> HSL {
        get { channels[channel] ?? HSL() }
        set {
            autoTone?.manual?.colors.insert(channel)
            channels[channel] = newValue == HSL() ? nil : newValue
        }
    }
    func applyingStyle(_ source: Edit) -> Edit {
        var copy = self
        copy.look = source.look
        copy.amount = source.amount
        copy.values = source.values
        copy.channels = source.channels
        copy.autoTone = source.autoTone
        copy.colorMix = source.colorMix
        copy.isolate = source.isolate
        copy.splitHeight = source.splitHeight
        copy.feather = source.feather
        return copy
    }
}

struct EditVersion: Identifiable, Codable, Equatable {
    var id = UUID()
    var created = Date()
    var edit: Edit
}

struct Project: Identifiable, Codable, Equatable {
    var id = UUID()
    var file: String
    var isVideo = false
    var edit = Edit()
    var created = Date()
    var meter: PhotoMeter?
    var versions: [EditVersion]?
    mutating func bookmarkEdit() {
        guard versions?.first?.edit != edit else { return }
        versions = [EditVersion(edit: edit)] + (versions ?? [])
    }
    var sample: Bool { file == "Amalfi.png" }
    var name: String {
        if sample { return "Amalfi" }
        return String(file.prefix(5)).uppercased()
    }
}

struct Recipe: Codable, Identifiable {
    var id = UUID()
    var name: String
    var style: Edit
}

struct Roll: Identifiable, Codable {
    var id = UUID()
    var name: String
    var projects = [Project]()
    var photoProfileID: UUID?
}

struct Library: Codable {
    var profiles: [EditProfile]?
    var favorites: Set<String>?
    var rolls = [Roll(name: "Camera roll", projects: [Project(file: "Amalfi.png", edit: Edit(look: "Riviera", amount: 80))])]
    var recipes = [Recipe]()
    var importRecipeID: UUID?
    var importRecipe: Recipe? { recipes.first { $0.id == importRecipeID } }
    var activeRoll: UUID?
    var activeProject: UUID?
    var rollIndex: Int { rolls.firstIndex { $0.id == activeRoll } ?? 0 }
    var projects: [Project] {
        get { rolls[rollIndex].projects }
        set { rolls[rollIndex].projects = newValue }
    }
    var current: Project? { projects.first { $0.id == activeProject } ?? projects.first }
    var allProjects: [Project] { rolls.flatMap(\.projects) }

    mutating func reorder(_ source: UUID, before target: UUID) {
        guard source != target, let i = projects.firstIndex(where: { $0.id == source }),
              let j = projects.firstIndex(where: { $0.id == target }) else { return }
        let item = projects.remove(at: i)
        projects.insert(item, at: j)
    }
}

struct Timeline {
    private var past = [Edit]()
    private var future = [Edit]()
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    mutating func record(_ old: Edit, _ next: Edit) {
        guard old != next else { return }
        past.append(old)
        if past.count > 80 { past.removeFirst() }
        future.removeAll()
    }
    mutating func undo(_ current: Edit) -> Edit {
        guard let previous = past.popLast() else { return current }
        future.append(current)
        return previous
    }
    mutating func redo(_ current: Edit) -> Edit {
        guard let next = future.popLast() else { return current }
        past.append(current)
        return next
    }
}

enum StudioError: LocalizedError {
    case unreadable, badMovie, noPhotosAccess, output, missingFile, invalidLibrary
    var errorDescription: String? {
        switch self {
        case .unreadable: return "This file couldn’t be opened. Try a different photo or video."
        case .badMovie: return "This clip couldn’t be processed. Try an MP4 or MOV with a video track."
        case .noPhotosAccess: return "Allow LumaRoll to add to Photos in Settings, or choose Share to save to Files."
        case .output: return "The export didn’t finish. Check available space and try again."
        case .missingFile: return "The original file isn’t available. Import it again to continue."
        case .invalidLibrary: return "The library couldn’t be read. Its files have been kept intact."
        }
    }
}
