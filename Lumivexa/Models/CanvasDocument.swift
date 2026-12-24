import Foundation
import CoreGraphics

/// Shared document model for collages, templates and overlay layers.
/// Positions are fractions of the canvas with a top-left origin, so one document renders at any size.
struct CanvasDocument: Codable, Equatable {
    var width = 1080.0
    var height = 1350.0
    var background = CanvasBackground()
    var elements: [CanvasElement] = []
    var filterID: String?
    var filterIntensity = 100.0
    /// Set for grid collages so the layout can be re-applied when spacing changes.
    var collage: CollageSettings?

    var size: CGSize { CGSize(width: width, height: height) }
    var photoSlots: [CanvasElement] { elements.filter { $0.kind == .photo } }

    init(width: Double = 1080, height: Double = 1350, background: CanvasBackground = .init(), elements: [CanvasElement] = []) {
        self.width = width; self.height = height; self.background = background; self.elements = elements
    }

    enum CodingKeys: String, CodingKey { case width, height, background, elements, filterID, filterIntensity, collage }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 1080
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 1350
        background = try c.decodeIfPresent(CanvasBackground.self, forKey: .background) ?? .init()
        elements = try c.decodeIfPresent([CanvasElement].self, forKey: .elements) ?? []
        filterID = try c.decodeIfPresent(String.self, forKey: .filterID)
        filterIntensity = try c.decodeIfPresent(Double.self, forKey: .filterIntensity) ?? 100
        collage = try c.decodeIfPresent(CollageSettings.self, forKey: .collage)
    }
}

struct CollageSettings: Codable, Equatable {
    var layoutID: String?
    var spacing = 0.02     // fraction of the shorter side
    var corner = 0.0       // 0…1
    var freestyle = false
}

struct CanvasBackground: Codable, Equatable {
    enum Kind: String, Codable { case colour, gradient, image, clear }
    var kind = Kind.colour
    var colours = ["FFFFFF"]
    var angle = 90.0
    var imageFile: String?

    init(kind: Kind = .colour, colours: [String] = ["FFFFFF"], angle: Double = 90, imageFile: String? = nil) {
        self.kind = kind; self.colours = colours; self.angle = angle; self.imageFile = imageFile
    }
    enum CodingKeys: String, CodingKey { case kind, colours, angle, imageFile }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colours = try c.decodeIfPresent([String].self, forKey: .colours) ?? ["FFFFFF"]
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? (colours.count > 1 ? .gradient : .colour)
        angle = try c.decodeIfPresent(Double.self, forKey: .angle) ?? 90
        imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
    }
}

enum ElementShape: String, Codable, CaseIterable { case rect, circle, heart, arch, hexagon, star, blob, line }
enum FaceAnchor: String, Codable, CaseIterable { case eyes, forehead, nose, mouth }
enum ElementAnimation: String, Codable, CaseIterable, Identifiable {
    case none, fade, pop, slideUp, slideLeft, bounce, pulse, spin, wiggle, typewriter
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "None"); case .fade: String(localized: "Fade"); case .pop: String(localized: "Pop")
        case .slideUp: String(localized: "Slide Up"); case .slideLeft: String(localized: "Slide Left"); case .bounce: String(localized: "Bounce")
        case .pulse: String(localized: "Pulse"); case .spin: String(localized: "Spin"); case .wiggle: String(localized: "Wiggle")
        case .typewriter: String(localized: "Typewriter")
        }
    }
}

struct TextStyle: Codable, Equatable {
    enum Align: String, Codable, CaseIterable { case left, center, right }
    var string = "Your text"
    var font = "SF Rounded"
    var size = 0.08                 // fraction of canvas width
    var colours = ["FFFFFF"]        // two colours make a gradient
    var bold = false
    var italic = false
    var align = Align.center
    var tracking = 0.0              // fraction of the font size
    var lineSpacing = 0.0
    var curve = 0.0                 // −1…1
    var outlineWidth = 0.0          // 0…1
    var outlineColour = "000000"
    var shadow = 0.0                // 0…1
    var background: String?

    init() {}
    enum CodingKeys: String, CodingKey { case string, font, size, colours, bold, italic, align, tracking, lineSpacing, curve, outlineWidth, outlineColour, shadow, background }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TextStyle()
        string = try c.decodeIfPresent(String.self, forKey: .string) ?? d.string
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? d.font
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? d.size
        colours = try c.decodeIfPresent([String].self, forKey: .colours) ?? d.colours
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        align = try c.decodeIfPresent(Align.self, forKey: .align) ?? .center
        tracking = try c.decodeIfPresent(Double.self, forKey: .tracking) ?? 0
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 0
        curve = try c.decodeIfPresent(Double.self, forKey: .curve) ?? 0
        outlineWidth = try c.decodeIfPresent(Double.self, forKey: .outlineWidth) ?? 0
        outlineColour = try c.decodeIfPresent(String.self, forKey: .outlineColour) ?? "000000"
        shadow = try c.decodeIfPresent(Double.self, forKey: .shadow) ?? 0
        background = try c.decodeIfPresent(String.self, forKey: .background)
    }
}

struct CanvasElement: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case photo, text, sticker, image, shape }
    var id = UUID()
    var kind: Kind
    var x = 0.5, y = 0.5            // centre
    var w = 0.3, h = 0.3            // fraction of canvas width / height
    var rotation = 0.0              // degrees, clockwise
    var opacity = 1.0
    var flipped = false
    var hidden = false
    // photo & image
    var file: String?
    var isVideo = false
    var zoom = 1.0
    var panX = 0.0, panY = 0.0      // −1…1 of the spare area
    var shape = ElementShape.rect
    var corner = 0.0                // 0…1 of half the shorter side
    var borderWidth = 0.0           // fraction of canvas width
    var borderColour = "FFFFFF"
    var filterID: String?
    var sample: String?             // bundled preview picture for templates
    // text, sticker, shape
    var text: TextStyle?
    var sticker: String?
    var colours: [String] = []
    var faceAnchor: FaceAnchor?
    // video timing, in seconds. end nil = until the end
    var start = 0.0
    var end: Double?
    var animation = ElementAnimation.none

    init(kind: Kind) { self.kind = kind }

    static func text(_ string: String, font: String = "SF Rounded") -> CanvasElement {
        var e = CanvasElement(kind: .text); var t = TextStyle(); t.string = string; t.font = font; t.bold = true; t.shadow = 0.3
        e.text = t; e.w = 0.8; e.h = 0.2; return e
    }
    static func sticker(_ id: String, canvas: CGSize) -> CanvasElement {
        var e = CanvasElement(kind: .sticker); e.sticker = id
        let side = min(canvas.width, canvas.height) * 0.3
        e.w = side / canvas.width; e.h = side / canvas.height; return e
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, x, y, w, h, rotation, opacity, flipped, hidden, file, isVideo, zoom, panX, panY, shape, corner
        case borderWidth, borderColour, filterID, sample, text, sticker, colours, faceAnchor, start, end, animation
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func d(_ k: CodingKeys, _ v: Double) throws -> Double { try c.decodeIfPresent(Double.self, forKey: k) ?? v }
        func b(_ k: CodingKeys) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: k) ?? false }
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(Kind.self, forKey: .kind)
        x = try d(.x, 0.5); y = try d(.y, 0.5); w = try d(.w, 0.3); h = try d(.h, 0.3)
        rotation = try d(.rotation, 0); opacity = try d(.opacity, 1)
        flipped = try b(.flipped); hidden = try b(.hidden); isVideo = try b(.isVideo)
        file = try c.decodeIfPresent(String.self, forKey: .file)
        zoom = try d(.zoom, 1); panX = try d(.panX, 0); panY = try d(.panY, 0)
        shape = try c.decodeIfPresent(ElementShape.self, forKey: .shape) ?? .rect
        corner = try d(.corner, 0); borderWidth = try d(.borderWidth, 0)
        borderColour = try c.decodeIfPresent(String.self, forKey: .borderColour) ?? "FFFFFF"
        filterID = try c.decodeIfPresent(String.self, forKey: .filterID)
        sample = try c.decodeIfPresent(String.self, forKey: .sample)
        text = try c.decodeIfPresent(TextStyle.self, forKey: .text)
        sticker = try c.decodeIfPresent(String.self, forKey: .sticker)
        colours = try c.decodeIfPresent([String].self, forKey: .colours) ?? []
        faceAnchor = try c.decodeIfPresent(FaceAnchor.self, forKey: .faceAnchor)
        start = try d(.start, 0); end = try c.decodeIfPresent(Double.self, forKey: .end)
        animation = try c.decodeIfPresent(ElementAnimation.self, forKey: .animation) ?? .none
    }
}
