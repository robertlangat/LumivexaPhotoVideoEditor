import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

enum CreativeEffect: String, CaseIterable, Codable, Identifiable {
    case lightLeak, bokeh, lensFlare, sparkles, glitch, vhs, filmGrain, neon, rainbow, motionBlur
    case snow, rain, dust, reflection, dreamy, mirror, artistic, cartoon, sketch, painting
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lightLeak: String(localized: "Light Leak"); case .bokeh: String(localized: "Bokeh"); case .lensFlare: String(localized: "Lens Flare")
        case .sparkles: String(localized: "Sparkles"); case .glitch: String(localized: "Glitch"); case .vhs: String(localized: "VHS")
        case .filmGrain: String(localized: "Film Grain"); case .neon: String(localized: "Neon Glow"); case .rainbow: String(localized: "Rainbow")
        case .motionBlur: String(localized: "Motion Blur"); case .snow: String(localized: "Snow"); case .rain: String(localized: "Rain")
        case .dust: String(localized: "Dust"); case .reflection: String(localized: "Reflection"); case .dreamy: String(localized: "Dreamy")
        case .mirror: String(localized: "Mirror"); case .artistic: String(localized: "Mosaic Art"); case .cartoon: String(localized: "Cartoon")
        case .sketch: String(localized: "Sketch"); case .painting: String(localized: "Painting")
        }
    }
}

/// Procedural effects. `time` animates them in video; photos use time 0.
enum EffectsEngine {
    static func apply(_ effects: [String: EffectLayer], to image: CIImage, time: Double = 0) -> CIImage {
        CreativeEffect.allCases.reduce(image) { img, e in effects[e.rawValue].map { apply(e, intensity: $0.intensity, to: img, time: time) } ?? img }
    }

    static func apply(_ effect: CreativeEffect, intensity k: Double, to image: CIImage, time: Double = 0) -> CIImage {
        guard k > 0.001 else { return image }
        let e = image.extent, side = max(e.width, e.height), short = min(e.width, e.height), a = CGFloat(k)
        func overlay(_ layer: CIImage) -> CIImage { layer.cropped(to: e).screened(over: image).keepingAlpha(of: image) }
        switch effect {
        case .lightLeak:
            let drift = CGFloat(sin(time * 0.7)) * 0.05
            let one = CIImage.radial(centre: CGPoint(x: e.minX, y: e.minY + e.height * (0.72 + drift)), r0: 0, r1: side * 0.62, CIColor(red: 1, green: 0.42, blue: 0.12, alpha: 0.95 * a), CIColor(red: 1, green: 0.1, blue: 0.3, alpha: 0))
            let two = CIImage.radial(centre: CGPoint(x: e.maxX, y: e.minY + e.height * (0.12 - drift)), r0: 0, r1: side * 0.42, CIColor(red: 1, green: 0.75, blue: 0.25, alpha: 0.75 * a), CIColor(red: 1, green: 0.3, blue: 0.2, alpha: 0))
            return two.cropped(to: e).screened(over: overlay(one)).keepingAlpha(of: image)
        case .bokeh:
            return overlay(particles(e, count: 34, seed: 3, time: time, drift: CGPoint(x: 0.01, y: 0.015)) { c, r, p, i in
                let radius = short * (0.02 + 0.06 * r), hue = [0.08, 0.93, 0.75, 0.52][i % 4]
                c.setFillColor(UIColor(hue: hue, saturation: 0.45, brightness: 1, alpha: 0.30 * a).cgColor); c.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                c.setStrokeColor(UIColor(hue: hue, saturation: 0.3, brightness: 1, alpha: 0.5 * a).cgColor); c.setLineWidth(short * 0.002); c.strokeEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            }.blurred(short * 0.003))
        case .lensFlare:
            let c = CGPoint(x: e.minX + e.width * (0.78 + 0.03 * sin(time * 0.5)), y: e.minY + e.height * 0.8), mid = CGPoint(x: e.midX, y: e.midY)
            var out = overlay(CIImage.radial(centre: c, r0: 0, r1: side * 0.5, CIColor(red: 1, green: 0.95, blue: 0.82, alpha: a), CIColor(red: 1, green: 0.6, blue: 0.3, alpha: 0)))
            for (t, r, col) in [(0.5, 0.05, CIColor(red: 0.4, green: 0.8, blue: 1, alpha: 0.35 * a)), (1.25, 0.09, CIColor(red: 0.8, green: 0.5, blue: 1, alpha: 0.28 * a)), (1.6, 0.04, CIColor(red: 1, green: 0.8, blue: 0.4, alpha: 0.4 * a))] {
                let p = c.lerp(mid, t), rad = side * r
                out = CIImage.radial(centre: p, r0: rad * 0.82, r1: rad, col, CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: e).screened(over: out)
            }
            return out.keepingAlpha(of: image)
        case .sparkles:
            return overlay(particles(e, count: 46, seed: 8, time: 0, drift: .zero) { c, r, p, i in
                let twinkle = time == 0 ? 1 : 0.35 + 0.65 * abs(sin(time * 2.2 + Double(i)))
                let s = short * (0.008 + 0.034 * r * r) * twinkle
                c.setFillColor(gray: 1, alpha: a); c.addPath(Shapes.sparkle(centre: p, radius: s)); c.fillPath()
            }.glowing(short * 0.006))
        case .glitch:
            let seed = floor(time * 9) + 3
            return image.generalKernel(Kernels.glitch, reach: short * 0.08, short * 0.013 * a, seed, max(short * 0.035, 2))
        case .vhs:
            let jitter = CGFloat(sin(time * 30)) * short * 0.001
            var out = image.generalKernel(Kernels.glitch, reach: short * 0.04, short * 0.005 * a + jitter, 1.0 + floor(time * 4), short * 0.4)
            out = out.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1 + 0.25 * a, "inputContrast": 1 - 0.1 * a, "inputBrightness": 0.02 * a])
            out = out.colourKernel(Kernels.scanlines, out, short / 180, 0.16 * a)
            return Texture.grain(out, amount: k * 0.45, seed: time)
        case .filmGrain: return Texture.grain(image, amount: k * 1.1, seed: time)
        case .neon:
            let edges = image.applyingFilter("CIEdges", parameters: ["inputIntensity": 6]).blurred(short * 0.0016)
            let tint = CIImage.gradient(["06B6D4", "EC4899"], angle: 60, in: e)
            let f = CIFilter.multiplyBlendMode(); f.inputImage = edges; f.backgroundImage = tint
            let lines = (f.outputImage ?? edges).cropped(to: e)
            let dark = image.applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.18, "inputSaturation": 0.7])
            let lit = lines.blurred(short * 0.012).screened(over: lines.screened(over: dark))
            return image.mixed(with: lit, amount: a).keepingAlpha(of: image)
        case .rainbow:
            guard let cg = Shapes.rainbowStrip() else { return image }
            let strip = CIImage(cgImage: cg)
            let band = strip.transformed(by: .init(scaleX: e.width * 0.55 / strip.extent.width, y: side * 1.9 / strip.extent.height))
            let turned = band.transformed(by: CGAffineTransform(rotationAngle: -0.6)).atOrigin()
            let placed = turned.transformed(by: .init(translationX: e.midX - turned.extent.width / 2, y: e.midY - turned.extent.height / 2))
            return overlay(placed.blurred(short * 0.03).opacity(0.5 * a))
        case .motionBlur:
            let f = CIFilter.motionBlur(); f.inputImage = image.clampedToExtent(); f.radius = Float(short * 0.045 * a); f.angle = 0
            let m = CIImage.radial(centre: CGPoint(x: e.midX, y: e.midY), r0: short * 0.2, r1: short * 0.52, .black, .white).cropped(to: e)
            return (f.outputImage ?? image).cropped(to: e).blended(over: image, mask: m)
        case .snow:
            return overlay(particles(e, count: 230, seed: 5, time: time, drift: CGPoint(x: 0.02, y: -0.16)) { c, r, p, _ in
                let s = short * (0.002 + 0.009 * r); c.setFillColor(gray: 1, alpha: (0.45 + 0.5 * r) * a); c.fillEllipse(in: CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2))
            }.blurred(short * 0.0012))
        case .rain:
            return overlay(particles(e, count: 260, seed: 6, time: time, drift: CGPoint(x: -0.1, y: -1.6)) { c, r, p, _ in
                c.setStrokeColor(gray: 1, alpha: (0.2 + 0.35 * r) * a); c.setLineWidth(short * (0.0012 + 0.0016 * r)); c.move(to: p); c.addLine(to: CGPoint(x: p.x + short * 0.006, y: p.y + short * (0.03 + 0.06 * r))); c.strokePath()
            }.blurred(short * 0.0007))
        case .dust:
            return overlay(particles(e, count: 220, seed: Int(time * 8) + 12, time: 0, drift: .zero) { c, r, p, i in
                c.setStrokeColor(gray: 1, alpha: 0.5 * a); c.setLineWidth(short * 0.002)
                if i % 9 == 0 { c.move(to: p); c.addQuadCurve(to: p + CGPoint(x: short * 0.03 * r, y: short * 0.05), control: p + CGPoint(x: short * 0.04, y: 0)); c.strokePath() }
                else { let s = short * (0.0015 + 0.005 * r); c.setFillColor(gray: 1, alpha: 0.6 * a); c.fillEllipse(in: CGRect(x: p.x, y: p.y, width: s, height: s)) }
            })
        case .reflection:
            // The lower part becomes water showing the scene above it.
            let line = e.minY + e.height * 0.36
            let flipped = image.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * line))
            let water = flipped.cropped(to: CGRect(x: e.minX, y: e.minY, width: e.width, height: line - e.minY)).blurred(short * 0.004).applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.07, "inputSaturation": 0.85])
            return water.opacity(a).composited(over: image).cropped(to: e)
        case .dreamy:
            let soft = image.blurred(short * 0.02)
            let f = CIFilter.softLightBlendMode(); f.inputImage = soft; f.backgroundImage = image
            return image.mixed(with: Texture.glow((f.outputImage ?? image).cropped(to: e), amount: 0.9, radius: short * 0.03), amount: a).keepingAlpha(of: image)
        case .mirror:
            let half = CGRect(x: e.minX, y: e.minY, width: e.width / 2, height: e.height)
            let right = image.cropped(to: half).transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * e.midX, ty: 0))
            return right.opacity(a).composited(over: image).cropped(to: e)
        case .artistic:
            let f = CIFilter.crystallize(); f.inputImage = image.clampedToExtent(); f.radius = Float(short * 0.014); f.center = CGPoint(x: e.midX, y: e.midY)
            return image.mixed(with: (f.outputImage ?? image).cropped(to: e), amount: a)
        case .cartoon:
            let flat = image.generalKernel(Kernels.bilateral, reach: short * 0.02 + 2, short * 0.014, 0.14).generalKernel(Kernels.bilateral, reach: short * 0.012 + 2, short * 0.009, 0.12)
            let p = CIFilter.colorPosterize(); p.inputImage = flat; p.levels = 8
            let lines = lineArt(image, short, edge: 1.4)
            let m = CIFilter.multiplyBlendMode(); m.inputImage = lines; m.backgroundImage = flat.mixed(with: p.outputImage ?? flat, amount: 0.55).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.35])
            return image.mixed(with: (m.outputImage ?? flat).cropped(to: e), amount: a).keepingAlpha(of: image)
        case .sketch: return image.mixed(with: lineArt(image, short, edge: 1).cropped(to: e), amount: a).keepingAlpha(of: image)
        case .painting:
            let r = max(short * 0.007, 3)
            return image.mixed(with: image.generalKernel(Kernels.paint, reach: r + 2, r).generalKernel(Kernels.paint, reach: r + 2, r * 0.7).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.15]), amount: a)
        }
    }

    /// Pencil lines by the classic dodge method: grey ÷ blurred grey.
    private static func lineArt(_ image: CIImage, _ short: CGFloat, edge: CGFloat) -> CIImage {
        let grey = image.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
        let inverted = grey.applyingFilter("CIColorInvert").blurred(short * 0.007 * edge)
        let f = CIFilter.colorDodgeBlendMode(); f.inputImage = inverted; f.backgroundImage = grey
        return (f.outputImage ?? grey).cropped(to: image.extent).applyingFilter("CIGammaAdjust", parameters: ["inputPower": 2.4 * edge])
    }

    /// Scattered shapes rendered to a bitmap. Same seed, same picture – so previews match exports at any size.
    private static func particles(_ e: CGRect, count: Int, seed: Int, time: Double, drift: CGPoint, draw: (CGContext, CGFloat, CGPoint, Int) -> Void) -> CIImage {
        let cap: CGFloat = 1600, s = min(1, cap / max(e.width, e.height)), w = Int(e.width * s), h = Int(e.height * s)
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: RenderContext.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .empty() }
        c.scaleBy(x: s, y: s)
        var rng = SeededRandom(seed: UInt64(seed))
        func wrap(_ v: CGFloat) -> CGFloat { v - floor(v) }
        for i in 0..<count {
            let x = rng.next(), y = rng.next(), r = rng.next(), speed = 0.6 + 0.8 * r
            draw(c, r, CGPoint(x: wrap(x + drift.x * time * speed) * e.width, y: wrap(y + drift.y * time * speed) * e.height), i)
        }
        guard let cg = c.makeImage() else { return .empty() }
        return CIImage(cgImage: cg).transformed(by: .init(scaleX: e.width / CGFloat(w), y: e.height / CGFloat(h))).transformed(by: .init(translationX: e.minX, y: e.minY)).cropped(to: e)
    }
}

private extension CIImage {
    func glowing(_ r: CGFloat) -> CIImage { screened(over: blurred(r)).composited(over: self) }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> CGFloat {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(1 << 53)
    }
}

enum Shapes {
    static func sparkle(centre c: CGPoint, radius r: CGFloat) -> CGPath {
        let p = CGMutablePath(), k = r * 0.14
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k)); p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k)); p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
        p.closeSubpath(); return p
    }
    static func rainbowStrip() -> CGImage? {
        let w = 256, h = 4
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: RenderContext.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for x in 0..<w {
            let t = CGFloat(x) / CGFloat(w - 1)
            c.setFillColor(UIColor(hue: t * 0.8, saturation: 0.8, brightness: 1, alpha: sin(t * .pi)).cgColor); c.fill(CGRect(x: x, y: 0, width: 1, height: h))
        }
        return c.makeImage()
    }
    /// Outline for photo slots and shape elements, y down.
    static func path(_ shape: ElementShape, in r: CGRect, corner: Double) -> UIBezierPath {
        switch shape {
        case .rect, .line: return UIBezierPath(roundedRect: r, cornerRadius: min(r.width, r.height) / 2 * corner)
        case .circle: return UIBezierPath(ovalIn: r)
        case .arch:
            let rad = min(r.width / 2, r.height)
            let p = UIBezierPath(); p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
            p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), controlPoint: CGPoint(x: r.minX + r.width * 0.02, y: r.minY)); p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + rad), controlPoint: CGPoint(x: r.maxX - r.width * 0.02, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.close(); return p
        case .heart:
            let p = UIBezierPath(); func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
            p.move(to: q(0.5, 1)); p.addCurve(to: q(0.5, 0.22), controlPoint1: q(-0.38, 0.5), controlPoint2: q(0.12, -0.24)); p.addCurve(to: q(0.5, 1), controlPoint1: q(0.88, -0.24), controlPoint2: q(1.38, 0.5)); p.close(); return p
        case .hexagon: return polygon(r, 6, 1)
        case .star: return polygon(r, 10, 0.5)
        case .blob:
            let p = UIBezierPath(), n = 72
            for i in 0..<n { let t = CGFloat(i) / CGFloat(n) * 2 * .pi, k = 0.9 + 0.07 * sin(3 * t + 0.6) + 0.03 * sin(5 * t)
                let pt = CGPoint(x: r.midX + r.width / 2 * k * cos(t), y: r.midY + r.height / 2 * k * sin(t)); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
            p.close(); return p
        }
    }
    private static func polygon(_ r: CGRect, _ n: Int, _ inner: CGFloat) -> UIBezierPath {
        let p = UIBezierPath()
        for i in 0..<n { let a = CGFloat(i) / CGFloat(n) * 2 * .pi - .pi / 2, k = i % 2 == 0 ? 1 : inner
            let pt = CGPoint(x: r.midX + r.width / 2 * k * cos(a), y: r.midY + r.height / 2 * k * sin(a)); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
        p.close(); return p
    }
}
