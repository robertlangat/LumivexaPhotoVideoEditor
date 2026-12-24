import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// What the recipe needs besides the pixels. Computed once per picture, reused for every slider move.
struct RenderInputs {
    var faces: [FaceGeometry] = []        // unit space of the original picture
    var mask: CIImage?                    // subject mask, any size, full-frame
    var stats = ImageStats(rgba: [])
    var media: MediaStore
}

/// source + recipe → picture. Pure, so the preview and the full-resolution export run the same code.
enum PhotoRenderer {
    static func render(_ original: CIImage, _ s: EditState, _ inputs: RenderInputs, time: Double = 0, includeElements: Bool = true, live: Bool = false) -> CIImage {
        let source = original.atOrigin()
        var img = RetouchEngine.apply(s.retouch, to: source, media: inputs.media)
        img = BeautyEngine.apply(s.beauty, faces: inputs.faces, to: img, live: live)
        img = MakeupEngine.apply(s.makeup, faces: inputs.faces, to: img, live: live)
        img = tone(img, s, inputs.stats, live: live)
        img = brushes(img, s)
        img = background(img, s, inputs)
        if !s.geometry.isIdentity { img = GeometryTransform(s.geometry, source: source.extent.size).apply(to: img) }
        img = finish(img, s, inputs, time: time)
        if includeElements { img = elements(img, s.elements, inputs, s.geometry, source.extent.size) }
        if let long = s.resizeLongSide {
            // Only meaningful at full size; previews are already smaller.
            let now = max(img.extent.width, img.extent.height)
            if CGFloat(long) < now { img = img.fitted(longSide: CGFloat(long)) }
        }
        return img
    }

    static func gradeParameters(_ s: EditState, _ stats: ImageStats) -> GradeParameters {
        var p = GradeParameters(); func v(_ k: AdjustmentKind) -> Double { s[k] / 100 }
        p.exposure = v(.exposure); p.brightness = v(.brightness); p.contrast = v(.contrast); p.highlights = v(.highlights); p.shadows = v(.shadows)
        p.blackPoint = v(.blackPoint); p.saturation = v(.saturation); p.vibrance = v(.vibrance); p.temperature = v(.temperature); p.tint = v(.tint); p.fade = v(.fade)
        if v(.whiteBalance) > 0 { p.gain = stats.whiteBalanceGain(v(.whiteBalance)) }
        if s.curves != CurveSet() { p.curves = [s.curves.master, s.curves.red, s.curves.green, s.curves.blue] }
        if s.hsl.contains(where: { $0 != HSLBand() }) { p.hsl = s.hsl.map { SIMD3($0.hue, $0.saturation, $0.luminance) } }
        if s.balance != ColourBalance() { p.balance = [s.balance.shadows, s.balance.midtones, s.balance.highlights].map { SIMD3($0[0], $0[1], $0[2]) } }
        if let f = FilterLibrary.shared[s.filterID], s.filterIntensity > 0 { p.filter = f; p.filterIntensity = s.filterIntensity / 100 }
        return p
    }

    private static func tone(_ image: CIImage, _ s: EditState, _ stats: ImageStats, live: Bool) -> CIImage {
        var img = image; let side = max(img.extent.width, img.extent.height)
        func v(_ k: AdjustmentKind) -> CGFloat { CGFloat(s[k] / 100) }
        if s.lowLight > 0 {
            // Lift by local darkness, so lamps and sky keep their shape while shadows open up.
            let dark = img.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0]).blurred(side * 0.03).applyingFilter("CIColorInvert").applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1.6])
            let clean = img.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.03 * s.lowLight / 100, "inputSharpness": 0.4])
            let lifted = clean.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 - 0.55 * s.lowLight / 100])
            img = lifted.blended(over: img, mask: dark)
        }
        if v(.noiseReduction) > 0 {
            let r = side * 0.0022 + 1.5
            img = img.mixed(with: img.generalKernel(Kernels.bilateral, reach: r + 2, r, 0.10), amount: v(.noiseReduction))
        }
        img = FilterLibrary.shared.grade(img, gradeParameters(s, stats))
        if v(.clarity) != 0 {
            if v(.clarity) > 0 { img = img.applyingFilter("CIUnsharpMask", parameters: ["inputRadius": side * 0.02, "inputIntensity": v(.clarity) * 0.55]).cropped(to: image.extent) }
            else { img = img.mixed(with: img.blurred(side * 0.01), amount: -v(.clarity) * 0.45) }
        }
        if v(.sharpness) > 0 { img = img.applyingFilter("CIUnsharpMask", parameters: ["inputRadius": max(side * 0.0009, 0.8), "inputIntensity": v(.sharpness) * 1.5]).cropped(to: image.extent) }
        if v(.blur) > 0 { img = img.blurred(side * 0.018 * v(.blur)) }
        return img
    }

    private static func brushes(_ image: CIImage, _ s: EditState) -> CIImage {
        guard !s.strokes.isEmpty else { return image }
        var img = image; let e = image.extent, side = max(e.width, e.height)
        let splash = s.strokes.filter { $0.kind == .splash }
        if !splash.isEmpty {
            let grey = img.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
            img = splash.reduce(grey) { img.blended(over: $0, mask: RetouchEngine.strokeMask($1.points, radius: $1.radius, extent: e)) }
        }
        for k in s.strokes {
            func mask(_ feather: Double = 0.6) -> CIImage { RetouchEngine.strokeMask(k.points, radius: k.radius, extent: e, feather: feather) }
            func lay(_ changed: CIImage, _ feather: Double = 0.6) { img = changed.cropped(to: e).blended(over: img, mask: mask(feather)) }
            let a = CGFloat(k.strength)
            switch k.kind {
            case .erase, .restore, .splash: break
            case .mosaic:
                let f = CIFilter.hexagonalPixellate(); f.inputImage = img.clampedToExtent(); f.scale = Float(side * 0.018); f.center = CGPoint(x: e.midX, y: e.midY); lay(f.outputImage ?? img, 0.1)
            case .pixelate:
                let f = CIFilter.pixellate(); f.inputImage = img.clampedToExtent(); f.scale = Float(side * 0.02); f.center = CGPoint(x: e.midX, y: e.midY); lay(f.outputImage ?? img, 0.1)
            case .blur: lay(img.blurred(side * 0.014 * a + 1))
            case .light: lay(img.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 - 0.45 * a]))
            case .dark: lay(img.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 + 0.9 * a]))
            case .warm: lay(img.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1 + 0.18 * a, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 1 - 0.25 * a, w: 0)]))
            case .cool: lay(img.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1 - 0.2 * a, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 1 + 0.2 * a, w: 0)]))
            case .vivid: lay(img.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1 + a, "inputContrast": 1 + 0.12 * a]))
            case .draw: lay(CIImage.solid(k.colour, e).opacity(1), 0.12)
            case .neon:
                let glow = RetouchEngine.strokeMask(k.points, radius: k.radius * 1.4, extent: e, feather: 0.9).blurred(side * k.radius * 1.4)
                let tint = CIFilter.multiplyCompositing(); tint.inputImage = glow; tint.backgroundImage = .solid(k.colour, e)
                img = (tint.outputImage ?? glow).cropped(to: e).screened(over: img)
                img = CIImage.solid("FFFFFF", e).blended(over: img, mask: RetouchEngine.strokeMask(k.points, radius: k.radius * 0.45, extent: e, feather: 0.3))
            }
        }
        return img.keepingAlpha(of: image)
    }

    private static func background(_ image: CIImage, _ s: EditState, _ inputs: RenderInputs) -> CIImage {
        let cuts = s.strokes.filter { $0.kind == .erase || $0.kind == .restore }
        guard s.background.mode != .original || !cuts.isEmpty else { return image }
        let e = image.extent, side = max(e.width, e.height)
        var mask = CIImage.solid("FFFFFF", e)
        if s.background.mode != .original {
            guard let m = inputs.mask else { return image }
            mask = m.atOrigin().transformed(by: .init(scaleX: e.width / m.extent.width, y: e.height / m.extent.height)).cropped(to: e).blurred(side * 0.0035 * s.background.feather / 100)
        }
        for c in cuts { mask = CIImage.solid(c.kind == .erase ? "000000" : "FFFFFF", e).blended(over: mask, mask: RetouchEngine.strokeMask(c.points, radius: c.radius, extent: e, feather: 0.25)) }
        let b = s.background, plate: CIImage
        switch b.mode {
        case .original, .transparent: plate = CIImage(color: .clear).cropped(to: e)
        case .colour: plate = .solid(b.colours.first ?? "FFFFFF", e)
        case .gradient: plate = .gradient(b.colours, angle: 90, in: e)
        case .image: plate = inputs.media.image(b.imageFile)?.filling(e) ?? .solid("FFFFFF", e)
        case .blur:
            // Blur only what is behind the subject; otherwise the person bleeds into a halo.
            let f = CIFilter.maskedVariableBlur(); f.inputImage = image.clampedToExtent(); f.mask = mask.applyingFilter("CIColorInvert").clampedToExtent(); f.radius = Float(side * 0.03 * b.blur / 100 + 1)
            plate = (f.outputImage ?? image).cropped(to: e)
        }
        return image.blended(over: plate, mask: mask)
    }

    private static func finish(_ image: CIImage, _ s: EditState, _ inputs: RenderInputs, time: Double) -> CIImage {
        var img = EffectsEngine.apply(s.effects, to: image, time: time); let e = img.extent, o = s.overlay
        if let f = FilterLibrary.shared[s.filterID] { img = FilterLibrary.shared.finish(img, f, s.filterIntensity / 100, seed: time) }
        if let file = o.doubleExposureFile, let second = inputs.media.image(file)?.filling(e) { img = second.opacity(o.doubleExposureOpacity).screened(over: img).keepingAlpha(of: img) }
        if !o.gradientColours.isEmpty {
            let f = CIFilter.softLightBlendMode(); f.inputImage = .gradient(o.gradientColours, angle: o.gradientAngle, in: e); f.backgroundImage = img
            img = img.mixed(with: (f.outputImage ?? img).cropped(to: e).keepingAlpha(of: img), amount: o.gradientOpacity)
        }
        if s[.vignette] != 0 { img = Texture.vignette(img, amount: s[.vignette] / 100).keepingAlpha(of: img) }
        if s[.grain] > 0 { img = Texture.grain(img, amount: s[.grain] / 100, seed: time) }
        return FrameRenderer.apply(s.frame, to: img)
    }

    static func elements(_ image: CIImage, _ list: [CanvasElement], _ inputs: RenderInputs, _ g: GeometryState = .init(), _ source: CGSize = .zero) -> CIImage {
        guard !list.isEmpty else { return image }
        let size = image.extent.size, base = image.atOrigin()
        var faces = inputs.faces
        if !g.isIdentity, source.width > 0 {
            let t = GeometryTransform(g, source: source)
            faces = faces.map { $0.mapped { p in let q = t.toOutput(CGPoint(x: p.x, y: 1 - p.y)); return CGPoint(x: q.x, y: 1 - q.y) } }
        }
        return list.reduce(base) { out, e in ElementRenderer.layer(e, canvas: size, media: inputs.media, faces: faces).map { $0.composited(over: out).cropped(to: base.extent) } ?? out }
    }
}

enum FrameRenderer {
    static func apply(_ f: FrameState, to image: CIImage) -> CIImage {
        var img = image.atOrigin(); let short = min(img.extent.width, img.extent.height), w = (short * 0.16 * f.width / 100).rounded()
        func pad(_ l: CGFloat, _ b: CGFloat, _ r: CGFloat, _ t: CGFloat, _ plate: (CGRect) -> CIImage) {
            let size = CGRect(x: 0, y: 0, width: img.extent.width + l + r, height: img.extent.height + b + t)
            img = img.transformed(by: .init(translationX: l, y: b)).composited(over: plate(size)).cropped(to: size)
        }
        func cut(_ shape: ElementShape, _ corner: Double) {
            let e = img.extent, k = min(1, 2000 / max(e.width, e.height)), fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = false
            let r = CGRect(x: 0, y: 0, width: e.width * k, height: e.height * k)
            let shapeRect = shape == .circle ? CGRect(x: r.midX - min(r.width, r.height) / 2, y: r.midY - min(r.width, r.height) / 2, width: min(r.width, r.height), height: min(r.width, r.height)) : r
            guard let cg = UIGraphicsImageRenderer(size: r.size, format: fmt).image(actions: { _ in UIColor.white.setFill(); Shapes.path(shape, in: shapeRect, corner: corner).fill() }).cgImage else { return }
            let m = CIImage(cgImage: cg); let mask = m.transformed(by: .init(scaleX: e.width / m.extent.width, y: e.height / m.extent.height))
            let c = CIFilter.sourceInCompositing(); c.inputImage = img; c.backgroundImage = mask; img = (c.outputImage ?? img).cropped(to: e)
        }
        switch f.style {
        case .none: break
        case .solid: pad(w, w, w, w) { .solid(f.colour, $0) }
        case .rounded: cut(.rect, 0.12 + 0.3 * f.width / 100); pad(w, w, w, w) { .solid(f.colour, $0) }
        case .polaroid: pad(w, w * 3.4, w, w) { .solid(f.colour, $0) }
        case .gradient: pad(w, w, w, w) { .gradient([f.colour, f.secondColour], angle: 45, in: $0) }
        case .double: pad(w * 0.3, w * 0.3, w * 0.3, w * 0.3) { .solid(f.secondColour, $0) }; pad(w, w, w, w) { .solid(f.colour, $0) }
        case .circle: cut(.circle, 1); let c = f.colour; img = img.composited(over: .solid(c, img.extent))
        case .shadow:
            let shade = CIImage.solid("000000", img.extent, alpha: 0.45), e = img.extent, big = CGRect(x: 0, y: 0, width: e.width + w * 3, height: e.height + w * 3)
            let soft = shade.transformed(by: .init(translationX: w * 1.5, y: w * 1.1)).applyingGaussianBlur(sigma: w * 0.4)
            img = img.transformed(by: .init(translationX: w * 1.5, y: w * 1.5)).composited(over: soft.composited(over: .solid(f.colour, big))).cropped(to: big)
        case .film:
            let bar = max(w * 1.4, short * 0.05); pad(0, bar, 0, bar) { .solid("0B0B0E", $0) }
            let e = img.extent, hole = bar * 0.42, step = hole * 1.9; var x = step * 0.5
            while x < e.width { for y in [bar * 0.29, e.height - bar * 0.71] { img = CIImage.solid("F2EFE6", CGRect(x: x, y: y, width: hole, height: hole)).composited(over: img) }; x += step }
            img = img.cropped(to: e)
        case .torn:
            let e = img.extent, k = min(1, 1600 / max(e.width, e.height)), fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = false
            let r = CGRect(x: 0, y: 0, width: e.width * k, height: e.height * k); var rng = SeededRandom(seed: 41); let d = max(min(r.width, r.height) * 0.02, 2)
            let p = UIBezierPath(); let n = 60
            for i in 0..<(n * 4) { let t = CGFloat(i % n) / CGFloat(n), j = rng.next() * d
                let q: CGPoint = switch i / n { case 0: CGPoint(x: t * r.width, y: j); case 1: CGPoint(x: r.width - j, y: t * r.height); case 2: CGPoint(x: (1 - t) * r.width, y: r.height - j); default: CGPoint(x: j, y: (1 - t) * r.height) }
                i == 0 ? p.move(to: q) : p.addLine(to: q) }
            p.close()
            if let cg = UIGraphicsImageRenderer(size: r.size, format: fmt).image(actions: { _ in UIColor.white.setFill(); p.fill() }).cgImage {
                let m = CIImage(cgImage: cg); let c = CIFilter.sourceInCompositing(); c.inputImage = img; c.backgroundImage = m.transformed(by: .init(scaleX: e.width / m.extent.width, y: e.height / m.extent.height)); img = (c.outputImage ?? img).cropped(to: e)
            }
            pad(w, w, w, w) { .solid(f.colour, $0) }
        }
        if let aspect = f.canvasAspect {
            let e = img.extent, now = e.width / e.height
            let size = now > aspect ? CGSize(width: e.width, height: (e.width / aspect).rounded()) : CGSize(width: (e.height * aspect).rounded(), height: e.height), r = CGRect(origin: .zero, size: size)
            let plate = f.canvasBlur ? img.filling(r).blurred(max(size.width, size.height) * 0.03) : CIImage.solid(f.canvasColour, r)
            img = img.transformed(by: .init(translationX: ((size.width - e.width) / 2).rounded(), y: ((size.height - e.height) / 2).rounded())).composited(over: plate).cropped(to: r)
        }
        return img
    }
}
