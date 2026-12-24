import Foundation
import CoreGraphics

enum AdjustmentKind: String, CaseIterable, Codable, Identifiable {
    case exposure, brightness, contrast, highlights, shadows, blackPoint, saturation, vibrance
    case temperature, tint, whiteBalance, sharpness, clarity, noiseReduction, fade, grain, vignette, blur
    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: String(localized: "Exposure"); case .brightness: String(localized: "Brightness")
        case .contrast: String(localized: "Contrast"); case .highlights: String(localized: "Highlights")
        case .shadows: String(localized: "Shadows"); case .blackPoint: String(localized: "Black Point")
        case .saturation: String(localized: "Saturation"); case .vibrance: String(localized: "Vibrance")
        case .temperature: String(localized: "Temperature"); case .tint: String(localized: "Tint")
        case .whiteBalance: String(localized: "White Balance"); case .sharpness: String(localized: "Sharpness")
        case .clarity: String(localized: "Clarity"); case .noiseReduction: String(localized: "Noise Reduction")
        case .fade: String(localized: "Fade"); case .grain: String(localized: "Grain")
        case .vignette: String(localized: "Vignette"); case .blur: String(localized: "Blur")
        }
    }

    var symbol: String {
        switch self {
        case .exposure: "plusminus.circle"; case .brightness: "sun.max"; case .contrast: "circle.lefthalf.filled"
        case .highlights: "sun.min"; case .shadows: "moon"; case .blackPoint: "circle.fill"
        case .saturation: "drop.fill"; case .vibrance: "drop.halffull"; case .temperature: "thermometer.medium"
        case .tint: "eyedropper.halffull"; case .whiteBalance: "scalemass"; case .sharpness: "triangle"
        case .clarity: "aqi.medium"; case .noiseReduction: "waveform.path"; case .fade: "cloud.fog"
        case .grain: "circle.dotted"; case .vignette: "circle.dashed"; case .blur: "drop.circle"
        }
    }

    /// One-sided controls run 0…100, the rest −100…100.
    var range: ClosedRange<Double> {
        switch self {
        case .whiteBalance, .sharpness, .noiseReduction, .fade, .grain, .blur: 0...100
        default: -100...100
        }
    }
}

struct UnitPoint2: Codable, Equatable, Hashable {
    var x: Double, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    init(_ p: CGPoint) { x = p.x; y = p.y }
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

struct UnitRect: Codable, Equatable {
    var x = 0.0, y = 0.0, w = 1.0, h = 1.0
    static let full = UnitRect()
    var cg: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// Crop is measured in the rotated, straightened frame with a top-left origin.
struct GeometryState: Codable, Equatable {
    var crop = UnitRect.full
    var quarterTurns = 0          // clockwise
    var straighten = 0.0          // degrees, clockwise
    var flipH = false
    var flipV = false
    var perspectiveH = 0.0        // −1…1
    var perspectiveV = 0.0
    var isIdentity: Bool { self == GeometryState() }
}

struct CurveSet: Codable, Equatable {
    /// Output values at x = 0, .25, .5, .75, 1.
    static let line = [0, 0.25, 0.5, 0.75, 1.0]
    var master = CurveSet.line, red = CurveSet.line, green = CurveSet.line, blue = CurveSet.line
}

struct HSLBand: Codable, Equatable { var hue = 0.0, saturation = 0.0, luminance = 0.0 }   // −1…1

struct ColourBalance: Codable, Equatable {
    var shadows = [0.0, 0, 0], midtones = [0.0, 0, 0], highlights = [0.0, 0, 0]           // −1…1 RGB
}

enum BackgroundMode: String, Codable, CaseIterable, Identifiable {
    case original, transparent, colour, gradient, image, blur
    var id: String { rawValue }
}

struct BackgroundState: Codable, Equatable {
    var mode = BackgroundMode.original
    var colours = ["FFFFFF", "EC4899"]
    var imageFile: String?
    var blur = 50.0
    var feather = 20.0
    /// false: people only, true: any foreground subject
    var anySubject = true
}

enum RetouchKind: String, Codable { case remove, heal, clone }

struct RetouchOp: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: RetouchKind
    var points: [UnitPoint2]        // source space, top-left origin
    var radius: Double              // fraction of the source's longer side
    var offset = UnitPoint2(0, 0)   // clone source offset
    var patchRect = UnitRect.full   // where the generated patch sits
    var patchFile: String { "patch-\(id.uuidString).png" }
}

enum BrushKind: String, Codable, CaseIterable { case erase, restore, mosaic, pixelate, blur, splash, light, dark, warm, cool, vivid, draw, neon }

struct BrushStroke: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: BrushKind
    var points: [UnitPoint2]
    var radius: Double
    var colour = "EC4899"
    var strength = 0.6
}

struct OverlayState: Codable, Equatable {
    var gradientColours: [String] = []
    var gradientOpacity = 0.4
    var gradientAngle = 90.0
    var doubleExposureFile: String?
    var doubleExposureOpacity = 0.5
}

enum FrameStyle: String, Codable, CaseIterable, Identifiable {
    case none, solid, rounded, polaroid, film, double, gradient, shadow, circle, torn
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "None"); case .solid: String(localized: "Border"); case .rounded: String(localized: "Rounded")
        case .polaroid: String(localized: "Instant"); case .film: String(localized: "Film"); case .double: String(localized: "Double")
        case .gradient: String(localized: "Gradient"); case .shadow: String(localized: "Floating"); case .circle: String(localized: "Circle")
        case .torn: String(localized: "Torn")
        }
    }
}

struct FrameState: Codable, Equatable {
    var style = FrameStyle.none
    var width = 40.0                 // 0…100
    var colour = "FFFFFF"
    var secondColour = "EC4899"
    /// Canvas aspect (w/h). nil keeps the photo's own shape.
    var canvasAspect: Double?
    var canvasColour = "FFFFFF"
    var canvasBlur = false
}

struct MakeupLayer: Codable, Equatable {
    var colour: String
    var opacity = 0.7     // how opaque the pigment is
    var intensity = 0.0   // 0 = off … 1
}

struct EffectLayer: Codable, Equatable { var intensity = 0.7 }

/// The full non-destructive recipe for one photo. Nothing here touches the original file.
struct EditState: Codable, Equatable {
    var baseFile: String?                       // AI-restored/upscaled variant of the source, if any
    var geometry = GeometryState()
    var adjustments: [String: Double] = [:]
    var curves = CurveSet()
    var hsl = Array(repeating: HSLBand(), count: 8)
    var balance = ColourBalance()
    var lowLight = 0.0
    var filterID: String?
    var filterIntensity = 100.0
    var effects: [String: EffectLayer] = [:]
    var beauty: [String: Double] = [:]
    var makeup: [String: MakeupLayer] = [:]
    var background = BackgroundState()
    var retouch: [RetouchOp] = []
    var strokes: [BrushStroke] = []
    var overlay = OverlayState()
    var frame = FrameState()
    var elements: [CanvasElement] = []
    /// Longest output side in pixels; nil keeps full resolution.
    var resizeLongSide: Int?

    subscript(_ kind: AdjustmentKind) -> Double {
        get { adjustments[kind.rawValue] ?? 0 }
        set { adjustments[kind.rawValue] = newValue == 0 ? nil : newValue }
    }
    subscript(_ tool: BeautyTool) -> Double {
        get { beauty[tool.rawValue] ?? 0 }
        set { beauty[tool.rawValue] = newValue == 0 ? nil : newValue }
    }
    subscript(_ tool: MakeupTool) -> MakeupLayer {
        get { makeup[tool.rawValue] ?? MakeupLayer(colour: tool.palette[0]) }
        set { makeup[tool.rawValue] = newValue.intensity == 0 ? nil : newValue }
    }
    var needsFaces: Bool { !beauty.isEmpty || !makeup.isEmpty || elements.contains { $0.faceAnchor != nil } }
    var needsMask: Bool { background.mode != .original }
}
