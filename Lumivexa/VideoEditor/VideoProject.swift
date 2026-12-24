import Foundation
import CoreGraphics

enum TransitionKind: String, Codable, CaseIterable, Identifiable {
    case none, crossfade, dissolve, slideLeft, slideRight, slideUp, slideDown, zoomIn, zoomOut, flash, fadeBlack, fadeWhite, blur, spin, swipe, push
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "None"); case .crossfade: String(localized: "Crossfade"); case .dissolve: String(localized: "Dissolve"); case .slideLeft: String(localized: "Slide Left")
        case .slideRight: String(localized: "Slide Right"); case .slideUp: String(localized: "Slide Up"); case .slideDown: String(localized: "Slide Down"); case .zoomIn: String(localized: "Zoom In")
        case .zoomOut: String(localized: "Zoom Out"); case .flash: String(localized: "Flash"); case .fadeBlack: String(localized: "Fade to Black"); case .fadeWhite: String(localized: "Fade to White")
        case .blur: String(localized: "Blur"); case .spin: String(localized: "Spin"); case .swipe: String(localized: "Swipe"); case .push: String(localized: "Push")
        }
    }
    var symbol: String {
        switch self {
        case .none: "minus"; case .crossfade: "square.on.square"; case .dissolve: "circle.dotted"; case .slideLeft: "arrow.left.square"; case .slideRight: "arrow.right.square"; case .slideUp: "arrow.up.square"; case .slideDown: "arrow.down.square"
        case .zoomIn: "plus.magnifyingglass"; case .zoomOut: "minus.magnifyingglass"; case .flash: "bolt.fill"; case .fadeBlack: "moon.fill"; case .fadeWhite: "sun.max.fill"; case .blur: "drop.fill"; case .spin: "arrow.clockwise"; case .swipe: "hand.draw"; case .push: "arrow.left.to.line"
        }
    }
}
struct ClipTransition: Codable, Equatable { var kind = TransitionKind.none; var duration = 0.6 }

struct VideoClip: Codable, Equatable, Identifiable {
    var id = UUID()
    var file: String
    var reversedFile: String?
    var isReversed = false
    var length: Double                 // seconds in the source file
    var trimStart = 0.0
    var trimEnd: Double
    var speed = 1.0                    // 0.25…4
    var volume = 1.0                   // 0…1
    var hasAudio = true
    var width = 1920.0, height = 1080.0   // upright pixel size
    // look
    var geometry = GeometryState()
    var filterID: String?
    var filterIntensity = 100.0
    var adjustments: [String: Double] = [:]
    var beauty: [String: Double] = [:]
    var makeup: [String: MakeupLayer] = [:]
    var effects: [String: EffectLayer] = [:]
    var backgroundBlur = 0.0           // person-aware blur, 0…100
    /// Transition into the next clip.
    var transition = ClipTransition()

    init(file: String, length: Double) { self.file = file; self.length = length; trimEnd = length }
    var activeFile: String { isReversed ? reversedFile ?? file : file }
    var isMuted: Bool { volume <= 0.001 || !hasAudio }
    var sourceDuration: Double { max(trimEnd - trimStart, 0.04) }
    var duration: Double { sourceDuration / speed }
    /// Where in the active file playback starts; mirrored when reversed.
    var activeStart: Double { isReversed ? max(length - trimEnd, 0) : trimStart }
    var look: EditState { var s = EditState(); s.geometry = geometry; s.filterID = filterID; s.filterIntensity = filterIntensity; s.adjustments = adjustments; s.beauty = beauty; s.makeup = makeup; s.effects = effects; return s }
}

struct AudioItem: Codable, Equatable, Identifiable {
    enum Source: String, Codable { case voice, imported, extracted }
    var id = UUID(); var file: String; var name: String; var source = Source.imported
    var length: Double; var trimStart = 0.0; var duration: Double; var start = 0.0
    var volume = 1.0; var fadeIn = 0.0; var fadeOut = 0.0
    var end: Double { start + duration }
}

struct VideoProject: Codable, Equatable {
    var clips: [VideoClip] = []
    var audio: [AudioItem] = []
    /// Text, stickers and picture-in-picture (`isVideo` / `.image` elements), timed by `start`/`end`.
    var overlays: [CanvasElement] = []
    var aspect: Double?                // nil follows the first clip
    var fill = false                   // fill the frame instead of fitting inside it
    var canvasColour = "000000"
    var canvasBlur = true
    var fadeIn = 0.0, fadeOut = 0.0

    struct Segment: Equatable { var index: Int; var start: Double; var duration: Double; var overlap: Double; var end: Double { start + duration } }

    /// Transition length that both neighbours can really carry.
    func overlap(after i: Int) -> Double {
        guard clips.indices.contains(i), clips.indices.contains(i + 1), clips[i].transition.kind != .none else { return 0 }
        return max(0, min(clips[i].transition.duration, clips[i].duration * 0.45, clips[i + 1].duration * 0.45))
    }
    var segments: [Segment] {
        var t = 0.0; return clips.indices.map { i in let o = overlap(after: i), s = Segment(index: i, start: t, duration: clips[i].duration, overlap: o); t += clips[i].duration - o; return s }
    }
    var duration: Double { segments.last?.end ?? 0 }
    var naturalAspect: Double { guard let c = clips.first else { return 9.0 / 16 }; let s = GeometryTransform(c.geometry, source: CGSize(width: c.width, height: c.height)).output; return s.width / s.height }
    var frameAspect: Double { aspect ?? naturalAspect }
    /// Even pixel size whose shorter side is `short`.
    func renderSize(short: Int) -> CGSize {
        let a = frameAspect, s = Double(short), w = a >= 1 ? s * a : s, h = a >= 1 ? s : s / a
        func even(_ v: Double) -> Double { max((v / 2).rounded() * 2, 16) }
        return CGSize(width: even(w), height: even(h))
    }
    func segment(at time: Double) -> Segment? { segments.last { time >= $0.start - 0.0005 } }

    // MARK: Edits
    mutating func split(at time: Double) -> Bool {
        guard let s = segment(at: time) else { return false }
        let local = (time - s.start) * clips[s.index].speed
        guard local > 0.1, clips[s.index].sourceDuration - local > 0.1 else { return false }
        var a = clips[s.index], b = a; b.id = UUID(); a.transition = .init()
        if a.isReversed { a.trimStart = a.trimEnd - local; b.trimEnd = a.trimStart } else { a.trimEnd = a.trimStart + local; b.trimStart = a.trimEnd }
        clips.replaceSubrange(s.index...s.index, with: [a, b]); return true
    }
    /// Cuts out everything between two moments.
    mutating func remove(from a: Double, to b: Double) {
        guard b > a else { return }
        _ = split(at: b); _ = split(at: a)
        let doomed = Set(segments.filter { $0.start >= a - 0.02 && $0.end <= b + 0.02 }.map { clips[$0.index].id })
        if doomed.count < clips.count { clips.removeAll { doomed.contains($0.id) } }
    }
    mutating func move(_ id: UUID, before target: UUID?) {
        guard let i = clips.firstIndex(where: { $0.id == id }), id != target else { return }
        let c = clips.remove(at: i); let j = target.flatMap { t in clips.firstIndex { $0.id == t } } ?? clips.count; clips.insert(c, at: j)
    }
}
