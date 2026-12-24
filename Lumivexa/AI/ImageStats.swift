import CoreImage

/// Small-sample measurements used by automatic corrections.
struct ImageStats {
    var meanLuma = 0.5, meanRGB = SIMD3<Double>(0.5, 0.5, 0.5), low = 0.0, high = 1.0, median = 0.5, saturation = 0.3

    init(_ image: CIImage) {
        let n = 48
        guard image.extent.width > 0, !image.extent.isInfinite else { self.init(rgba: []); return }
        let i = image.atOrigin(), small = i.transformed(by: .init(scaleX: CGFloat(n) / i.extent.width, y: CGFloat(n) / i.extent.height), highQualityDownsample: true)
        var px = [UInt8](repeating: 0, count: n * n * 4)
        RenderContext.shared.render(small, toBitmap: &px, rowBytes: n * 4, bounds: CGRect(x: 0, y: 0, width: n, height: n), format: .RGBA8, colorSpace: RenderContext.sRGB)
        self.init(rgba: px)
    }

    init(rgba px: [UInt8]) {
        var lumas: [Double] = [], sum = SIMD3<Double>.zero, sat = 0.0
        for i in stride(from: 0, to: px.count - 3, by: 4) where px[i + 3] > 8 {
            let c = SIMD3(Double(px[i]), Double(px[i + 1]), Double(px[i + 2])) / 255
            sum += c; lumas.append(ColourMath.luma(c)); sat += c.max() - c.min()
        }
        guard !lumas.isEmpty else { return }
        lumas.sort(); let n = Double(lumas.count)
        meanLuma = lumas.reduce(0, +) / n; meanRGB = sum / n; saturation = sat / n
        low = lumas[Int(n * 0.02)]; high = lumas[min(Int(n * 0.98), lumas.count - 1)]; median = lumas[Int(n / 2)]
    }

    /// Grey-world gains, limited so a deliberately warm scene isn't neutralised completely.
    func whiteBalanceGain(_ strength: Double) -> SIMD3<Double> {
        let g = ColourMath.luma(meanRGB)
        func k(_ v: Double) -> Double { 1 + (min(max(g / max(v, 0.02), 0.7), 1.4) - 1) * strength }
        return SIMD3(k(meanRGB.x), k(meanRGB.y), k(meanRGB.z))
    }

    /// Slider values that bring this picture to a balanced exposure, contrast and colour.
    func automaticAdjustments() -> [AdjustmentKind: Double] {
        var out: [AdjustmentKind: Double] = [:]
        out[.exposure] = max(-45, min(90, (0.46 - median) * 190)).rounded()
        if median < 0.4 { out[.shadows] = min(50, (0.4 - median) * 130).rounded() }
        if high > 0.94 { out[.highlights] = -min(35, (high - 0.94) * 600).rounded() }
        out[.contrast] = max(0, min(30, (0.8 - (high - low)) * 70)).rounded()
        if low > 0.08 { out[.blackPoint] = min(35, (low - 0.08) * 220).rounded() }
        out[.vibrance] = max(0, min(35, (0.32 - saturation) * 120)).rounded()
        let cast = meanRGB.max() - meanRGB.min(); if cast > 0.06 { out[.whiteBalance] = min(55, cast * 260).rounded() }
        out[.clarity] = 10; out[.sharpness] = 15
        return out.filter { abs($0.value) >= 1 }
    }
}
