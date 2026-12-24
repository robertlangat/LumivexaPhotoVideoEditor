import Foundation
import simd

/// One named look. All values are plain numbers so looks live in `filters.json`.
struct FilterRecipe: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var category: String
    var exposure = 0.0, contrast = 0.0, saturation = 0.0, temperature = 0.0, tint = 0.0, fade = 0.0
    var shadowTint = "808080", shadowAmount = 0.0
    var highlightTint = "808080", highlightAmount = 0.0
    var lift = 0.0, rolloff = 0.0          // shadow lift, highlight compression
    var mono = 0.0                         // 1 = black and white
    var greens = 0.0, blues = 0.0, reds = 0.0   // hue nudges in degrees
    var grain = 0.0, vignette = 0.0, glow = 0.0

    enum CodingKeys: String, CodingKey { case id, name, category, exposure, contrast, saturation, temperature, tint, fade, shadowTint, shadowAmount, highlightTint, highlightAmount, lift, rolloff, mono, greens, blues, reds, grain, vignette, glow }
    init(id: String, name: String, category: String) { self.id = id; self.name = name; self.category = category }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); category = try c.decode(String.self, forKey: .category)
        func d(_ k: CodingKeys) throws -> Double { try c.decodeIfPresent(Double.self, forKey: k) ?? 0 }
        exposure = try d(.exposure); contrast = try d(.contrast); saturation = try d(.saturation); temperature = try d(.temperature); tint = try d(.tint)
        fade = try d(.fade); shadowAmount = try d(.shadowAmount); highlightAmount = try d(.highlightAmount); lift = try d(.lift); rolloff = try d(.rolloff)
        mono = try d(.mono); greens = try d(.greens); blues = try d(.blues); reds = try d(.reds); grain = try d(.grain); vignette = try d(.vignette); glow = try d(.glow)
        shadowTint = try c.decodeIfPresent(String.self, forKey: .shadowTint) ?? "808080"
        highlightTint = try c.decodeIfPresent(String.self, forKey: .highlightTint) ?? "808080"
    }
}

/// Everything per-pixel that is independent of position. Baked into a single 3D lookup table on the GPU.
struct GradeParameters: Hashable {
    var exposure = 0.0, brightness = 0.0, contrast = 0.0, highlights = 0.0, shadows = 0.0, blackPoint = 0.0
    var saturation = 0.0, vibrance = 0.0, temperature = 0.0, tint = 0.0, fade = 0.0        // all −1…1
    var gain = SIMD3<Double>(1, 1, 1)               // white-balance gains
    var curves: [[Double]] = []                     // master, r, g, b
    var hsl: [SIMD3<Double>] = []
    var balance: [SIMD3<Double>] = []               // shadows, mids, highlights
    var filter: FilterRecipe?
    var filterIntensity = 1.0

    var isIdentity: Bool { self == GradeParameters() }
}

enum ColourMath {
    static func grey(_ v: Double) -> SIMD3<Double> { SIMD3(v, v, v) }
    static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * t }
    static func faded(_ c: SIMD3<Double>, _ f: Double) -> SIMD3<Double> { let k: Double = 1 - f * 0.28; return c * k + grey(f * 0.13) }
    static func luma(_ c: SIMD3<Double>) -> Double { c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722 }
    static func clamp(_ c: SIMD3<Double>) -> SIMD3<Double> { simd_clamp(c, .zero, .one) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
    static func rgb(_ hex: String) -> SIMD3<Double> {
        var v: UInt64 = 0; Scanner(string: hex).scanHexInt64(&v)
        return SIMD3(Double((v >> 16) & 255), Double((v >> 8) & 255), Double(v & 255)) / 255
    }

    static func toHSL(_ c: SIMD3<Double>) -> SIMD3<Double> {
        let mx = c.max(), mn = c.min(), l = (mx + mn) / 2, d = mx - mn
        guard d > 1e-9 else { return SIMD3(0, 0, l) }
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == c.x { h = (c.y - c.z) / d + (c.y < c.z ? 6 : 0) } else if mx == c.y { h = (c.z - c.x) / d + 2 } else { h = (c.x - c.y) / d + 4 }
        h /= 6
        return SIMD3(h, s, l)
    }
    static func fromHSL(_ v: SIMD3<Double>) -> SIMD3<Double> {
        let s = min(max(v.y, 0), 1), l = min(max(v.z, 0), 1)
        if s <= 0 { return SIMD3(repeating: l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func f(_ t0: Double) -> Double {
            var t = t0; if t < 0 { t += 1 }; if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 0.5 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let h = v.x - floor(v.x)
        return SIMD3(f(h + 1 / 3), f(h), f(h - 1 / 3))
    }

    /// Monotone cubic through five evenly spaced points.
    static func curve(_ y: [Double], _ x: Double) -> Double {
        guard y.count == 5 else { return x }
        let t = min(max(x, 0), 1) * 4, i = min(Int(t), 3), f = t - Double(i)
        func slope(_ k: Int) -> Double {
            if k == 0 { return y[1] - y[0] }; if k == 4 { return y[4] - y[3] }
            let a = y[k] - y[k - 1], b = y[k + 1] - y[k]
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        let m0 = slope(i), m1 = slope(i + 1), f2 = f * f, f3 = f2 * f
        return min(max((2 * f3 - 3 * f2 + 1) * y[i] + (f3 - 2 * f2 + f) * m0 + (-2 * f3 + 3 * f2) * y[i + 1] + (f3 - f2) * m1, 0), 1)
    }

    static func contrast(_ c: SIMD3<Double>, _ k: Double) -> SIMD3<Double> {
        // Blend with a smoothstep-shaped S curve; never clips.
        func s(_ x: Double) -> Double { let v = min(max(x, 0), 1); return k >= 0 ? v + (v * v * (3 - 2 * v) - v) * k * 1.4 : v + (0.5 - v) * (-k) * 0.6 }
        return SIMD3(s(c.x), s(c.y), s(c.z))
    }
    static func warm(_ c: SIMD3<Double>, _ temp: Double, _ tint: Double) -> SIMD3<Double> {
        let r: Double = 1 + temp * 0.22 + tint * 0.06, g: Double = 1 + temp * 0.02 - tint * 0.12, b: Double = 1 - temp * 0.26 + tint * 0.06
        return c * SIMD3(r, g, b)
    }
    static func saturate(_ c: SIMD3<Double>, _ s: Double) -> SIMD3<Double> { let y = grey(luma(c)); let k: Double = max(1 + s, 0); return y + (c - y) * k }

    static func apply(_ f: FilterRecipe, to input: SIMD3<Double>) -> SIMD3<Double> {
        var c = input * pow(2, f.exposure)
        c = warm(c, f.temperature, f.tint)
        c = clamp(c)
        if f.reds != 0 || f.greens != 0 || f.blues != 0 {
            var h = toHSL(c); let deg = h.x * 360
            func near(_ centre: Double, _ width: Double) -> Double { var d = abs(deg - centre); d = min(d, 360 - d); return max(0, 1 - d / width) }
            let nudge: Double = near(15, 45) * f.reds + near(110, 60) * f.greens + near(215, 60) * f.blues, strength: Double = min(h.y * 3, 1)
            h.x += nudge / 360 * strength
            c = fromHSL(h)
        }
        c = contrast(c, f.contrast)
        c = saturate(c, f.saturation)
        if f.mono > 0 { c = mix(c, grey(luma(c)), f.mono) }
        let y: Double = luma(clamp(c)), inv: Double = 1 - y
        if f.shadowAmount > 0 { let w: Double = inv * inv * f.shadowAmount; c += (rgb(f.shadowTint) - grey(0.5)) * w }
        if f.highlightAmount > 0 { let w: Double = y * y * f.highlightAmount; c += (rgb(f.highlightTint) - grey(0.5)) * w }
        if f.lift != 0 { let v: Double = f.lift * inv * inv * inv * 0.35; c += grey(v) }
        if f.rolloff != 0 { let v: Double = f.rolloff * y * y * y * 0.25; c -= grey(v) }
        if f.fade != 0 { c = faded(c, f.fade) }
        return clamp(c)
    }

    static let bandCentres: [Double] = [0, 30, 60, 120, 180, 220, 270, 315]

    static func grade(_ input: SIMD3<Double>, _ p: GradeParameters) -> SIMD3<Double> {
        let gain: Double = pow(2, p.exposure * 1.5)
        var c: SIMD3<Double> = input * p.gain
        c = c * gain
        c = clamp(warm(c, p.temperature, p.tint))
        if p.brightness != 0 { let g = pow(2, -p.brightness * 0.9); c = SIMD3(pow(c.x, g), pow(c.y, g), pow(c.z, g)) }
        c = contrast(c, p.contrast)
        var y: Double = luma(c)
        if p.shadows != 0 { let q: Double = 1 - y, v: Double = p.shadows * 0.64 * y.squareRoot() * q * q * q; c += grey(v) }
        if p.highlights != 0 { let v: Double = p.highlights * 0.3 * pow(y, 2.2) * (1 - y * 0.55); c += grey(v) }
        if p.blackPoint != 0 { let b: Double = p.blackPoint * 0.18; if b > 0 { let k: Double = 1 / (1 - b); c = (c - grey(b)) * k } else { let k: Double = 1 + b; c = c * k - grey(b) } }
        c = clamp(c)
        if p.saturation != 0 { c = saturate(c, p.saturation) }
        if p.vibrance != 0 {
            let s = c.max() - c.min(); let skin = c.x > c.y && c.y > c.z ? 0.6 : 1.0
            c = saturate(c, p.vibrance * (1 - s) * skin)
        }
        c = clamp(c)
        if !p.hsl.isEmpty {
            var h = toHSL(c); let deg = h.x * 360, gate = min(h.y * 4, 1)
            var shift = SIMD3<Double>.zero
            for (i, band) in p.hsl.enumerated() where band != .zero {
                let prev = bandCentres[(i + 7) % 8], next = bandCentres[(i + 1) % 8], centre = bandCentres[i]
                var d = deg - centre; if d > 180 { d -= 360 }; if d < -180 { d += 360 }
                let width = d < 0 ? (centre - prev + 360).truncatingRemainder(dividingBy: 360) : (next - centre + 360).truncatingRemainder(dividingBy: 360)
                let w: Double = max(0, 1 - abs(d) / width), amount: Double = w * w * (3 - 2 * w) * gate; shift += band * amount
            }
            let hue: Double = shift.x * 30 / 360, light: Double = shift.z * 0.25 * h.z.squareRoot()
            h.x += hue; h.y *= 1 + shift.y; h.z += light
            c = fromHSL(h)
        }
        if p.balance.count == 3 {
            y = luma(c)
            let q: Double = 1 - y, lo: Double = 0.25 * q * q, mid: Double = 0.9 * y * q, hi: Double = 0.25 * y * y
            c += p.balance[0] * lo; c += p.balance[1] * mid; c += p.balance[2] * hi
            c = clamp(c)
        }
        if p.curves.count == 4 {
            let r = curve(p.curves[0], c.x), g = curve(p.curves[0], c.y), b = curve(p.curves[0], c.z)
            c = SIMD3(curve(p.curves[1], r), curve(p.curves[2], g), curve(p.curves[3], b))
        }
        if p.fade != 0 { c = faded(c, p.fade) }
        c = clamp(c)
        if let f = p.filter, p.filterIntensity > 0 { c = mix(c, apply(f, to: c), p.filterIntensity) }
        return clamp(c)
    }

    /// RGBA float cube in Core Image's order (red fastest).
    static func cube(_ p: GradeParameters, size n: Int) -> Data {
        var out = [Float](repeating: 1, count: n * n * n * 4)
        let step = 1 / Double(n - 1)
        out.withUnsafeMutableBufferPointer { buffer in
            let base = UncheckedSendableBox(buffer)
            DispatchQueue.concurrentPerform(iterations: n) { b in
                var i = b * n * n * 4
                for g in 0..<n { for r in 0..<n {
                    let c = grade(SIMD3(Double(r), Double(g), Double(b)) * step, p)
                    base.value[i] = Float(c.x); base.value[i + 1] = Float(c.y); base.value[i + 2] = Float(c.z); i += 4
                } }
            }
        }
        return out.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

struct UncheckedSendableBox<T>: @unchecked Sendable { let value: T; init(_ value: T) { self.value = value } }
