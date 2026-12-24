import CoreImage
import UIKit

/// Where an animated layer is at a moment of the video.
struct ElementPose: Equatable { var opacity = 1.0, scale = 1.0, dx = 0.0, dy = 0.0, rotation = 0.0, typed = 1.0 }

enum ElementAnimator {
    /// Entrance over the first 0.6 s, matching exit over the last 0.35 s; pulse, spin and wiggle loop.
    static func pose(_ e: CanvasElement, at time: Double, total: Double) -> ElementPose? {
        let end = e.end ?? total
        guard time >= e.start - 0.0001, time <= end + 0.0001 else { return nil }
        var p = ElementPose(); let t = time - e.start, left = end - time
        let i = min(max(t / 0.6, 0), 1), ease = 1 - pow(1 - i, 3), out = min(max(left / 0.35, 0), 1)
        switch e.animation {
        case .none: break
        case .fade: p.opacity = min(ease, out)
        case .pop: p.scale = i < 1 ? max(0.01, ease * (1 + 0.35 * sin(i * .pi))) : 1; p.opacity = out
        case .slideUp: p.dy = (1 - ease) * 0.35; p.opacity = min(ease, out)
        case .slideLeft: p.dx = (1 - ease) * 0.6; p.opacity = min(ease, out)
        case .bounce: p.dy = -abs(sin(t * 4)) * 0.05 * exp(-t * 0.25) - (1 - ease) * 0.4; p.opacity = out
        case .pulse: p.scale = 1 + 0.08 * sin(t * 5)
        case .spin: p.rotation = t * 90
        case .wiggle: p.rotation = 8 * sin(t * 9)
        case .typewriter: let n = Double(e.text?.string.count ?? 10); p.typed = min(1, t / max(n * 0.06, 0.3)); p.opacity = out
        }
        return p
    }
}

/// Turns one canvas element into a placed Core Image layer. Used by photos, collages, templates and video alike.
enum ElementRenderer {
    static func layer(_ e: CanvasElement, canvas: CGSize, media: MediaStore, pose: ElementPose = .init(), faces: [FaceGeometry] = [], video: CIImage? = nil) -> CIImage? {
        guard !e.hidden, e.opacity > 0, pose.opacity > 0 else { return nil }
        var box = CGSize(width: max(e.w * canvas.width, 1), height: max(e.h * canvas.height, 1))
        var centre = CGPoint(x: (e.x + pose.dx) * canvas.width, y: (1 - e.y - pose.dy) * canvas.height), turn = -(e.rotation + pose.rotation) * .pi / 180
        if let anchor = e.faceAnchor, let f = faces.first?.inPixels(CGRect(origin: .zero, size: canvas)) {
            let w = f.faceWidth, scale = w * (anchor == .eyes ? 1.15 : anchor == .forehead ? 1.25 : 0.5) / box.width
            box = CGSize(width: box.width * scale, height: box.height * scale)
            switch anchor {
            case .eyes: centre = f.eyeMid
            case .forehead: centre = f.eyeMid + f.up * (w * 0.62 + box.height * 0.2)
            case .nose: centre = f.nose.isEmpty ? f.eyeMid.lerp(f.mouth, 0.5) : f.nose.centroid
            case .mouth: centre = f.mouth
            }
            turn += f.roll
        }
        guard var img = content(e, box: box, canvas: canvas, media: media, typed: pose.typed, video: video) else { return nil }
        let s = pose.scale
        // `content` is centred on the origin.
        img = img.transformed(by: CGAffineTransform(translationX: centre.x, y: centre.y).rotated(by: turn).scaledBy(x: e.flipped ? -s : s, y: s))
        return img.opacity(e.opacity * pose.opacity)
    }

    private static func centred(_ i: CIImage) -> CIImage { i.transformed(by: .init(translationX: -i.extent.midX, y: -i.extent.midY)) }

    private static func content(_ e: CanvasElement, box: CGSize, canvas: CGSize, media: MediaStore, typed: Double, video: CIImage?) -> CIImage? {
        switch e.kind {
        case .text:
            guard let t = e.text, let (img, _) = TextRenderer.image(t, box: box, fontSize: t.size * canvas.width, visible: typed), let cg = img.cgImage else { return nil }
            return centred(CIImage(cgImage: cg))
        case .sticker:
            guard let id = e.sticker, let u = StickerLibrary.url(id), let img = CIImage(contentsOf: u) else { return nil }
            return centred(img.fitting(CGRect(origin: .zero, size: box)))
        case .shape: return shapeImage(e, box: box)
        case .photo, .image:
            guard var img = video ?? media.image(e.file) ?? media.image(e.sample.map { "sample:" + $0 }) else { return placeholder(e, box) }
            if e.kind == .image { return centred(FilterLibrary.shared.apply(e.filterID, intensity: 1, to: img.fitting(CGRect(origin: .zero, size: box)))) }
            let rect = CGRect(origin: .zero, size: box), scale = max(box.width / img.extent.width, box.height / img.extent.height) * max(e.zoom, 1)
            img = img.scaled(scale).atOrigin()
            let spare = CGSize(width: max(img.extent.width - box.width, 0) / 2, height: max(img.extent.height - box.height, 0) / 2)
            img = img.transformed(by: .init(translationX: -spare.width + e.panX * spare.width, y: -spare.height - e.panY * spare.height)).cropped(to: rect)
            img = FilterLibrary.shared.apply(e.filterID, intensity: 1, to: img)
            return centred(shaped(img, e, box, canvas))
        }
    }

    private static func placeholder(_ e: CanvasElement, _ box: CGSize) -> CIImage? {
        let rect = CGRect(origin: .zero, size: box)
        return centred(shaped(CIImage.gradient(["D9D6F5", "F6D3E6"], angle: 60, in: rect), e, box, box))
    }

    private static func bitmap(_ size: CGSize, _ draw: (CGContext) -> Void) -> CIImage? {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { draw($0.cgContext) }.cgImage.map { CIImage(cgImage: $0) }
    }

    private static func shaped(_ img: CIImage, _ e: CanvasElement, _ box: CGSize, _ canvas: CGSize) -> CIImage {
        guard e.shape != .rect || e.corner > 0 || e.borderWidth > 0 else { return img }
        let size = CGSize(width: ceil(box.width), height: ceil(box.height)), line = e.borderWidth * canvas.width, inset = CGRect(origin: .zero, size: size).insetBy(dx: line, dy: line)
        guard inset.width > 1, inset.height > 1, let mask = bitmap(size, { _ in UIColor.white.setFill(); Shapes.path(e.shape, in: inset, corner: e.corner).fill() }) else { return img }
        let f = CIFilter.sourceInCompositing(); f.inputImage = img; f.backgroundImage = mask
        let cut = f.outputImage ?? img
        guard line > 0, let plate = bitmap(size, { _ in UIColor(hex: e.borderColour).setFill(); Shapes.path(e.shape, in: CGRect(origin: .zero, size: size), corner: e.corner).fill() }) else { return cut }
        return cut.composited(over: plate)
    }

    private static func shapeImage(_ e: CanvasElement, box: CGSize) -> CIImage? {
        let size = CGSize(width: ceil(box.width), height: ceil(box.height))
        guard size.width < 9000, size.height < 9000 else { return nil }
        return bitmap(size) { c in
            let r = CGRect(origin: .zero, size: size)
            let path = Shapes.path(e.shape, in: e.borderWidth > 0 ? r.insetBy(dx: size.width * e.borderWidth / 2, dy: size.width * e.borderWidth / 2) : r, corner: e.corner)
            if e.borderWidth > 0 { UIColor(hex: e.colours.first ?? "FFFFFF").setStroke(); path.lineWidth = size.width * e.borderWidth; path.stroke(); return }
            if e.colours.count > 1, let g = CGGradient(colorsSpace: RenderContext.sRGB, colors: e.colours.map { UIColor(hex: $0).cgColor } as CFArray, locations: nil) {
                // See-through scrims fade straight down; anything else runs corner to corner.
                let scrim = e.colours[0].count == 8
                path.addClip(); c.drawLinearGradient(g, start: .zero, end: CGPoint(x: scrim ? 0 : r.maxX, y: r.maxY), options: [])
            } else { UIColor(hex: e.colours.first ?? "FFFFFF").setFill(); path.fill() }
        }.map(centred)
    }
}

/// Renders a whole collage or template at any size.
enum CanvasRenderer {
    static func background(_ b: CanvasBackground, size: CGSize, media: MediaStore) -> CIImage {
        let r = CGRect(origin: .zero, size: size)
        switch b.kind {
        case .colour: return .solid(b.colours.first ?? "FFFFFF", r)
        case .gradient: return .gradient(b.colours, angle: b.angle, in: r)
        case .image: return media.image(b.imageFile)?.filling(r) ?? .solid("FFFFFF", r)
        case .clear: return CIImage(color: .clear).cropped(to: r)
        }
    }
    static func render(_ d: CanvasDocument, longSide: CGFloat? = nil, media: MediaStore, videos: [UUID: CIImage] = [:]) -> CIImage {
        let k: Double = longSide.map { Double($0) / max(d.width, d.height) } ?? 1
        let size = CGSize(width: (d.width * k).rounded(), height: (d.height * k).rounded()), rect = CGRect(origin: .zero, size: size)
        var out = background(d.background, size: size, media: media)
        for e in d.elements { if let l = ElementRenderer.layer(e, canvas: size, media: media, video: videos[e.id]) { out = l.composited(over: out).cropped(to: rect) } }
        return FilterLibrary.shared.apply(d.filterID, intensity: d.filterIntensity / 100, to: out)
    }
}
