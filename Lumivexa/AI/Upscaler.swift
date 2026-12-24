import CoreML
import CoreImage
import CoreVideo

/// 4× super-resolution with the bundled Real-ESRGAN `general-x4v3` network (BSD-3-Clause), run in overlapping tiles.
actor Upscaler {
    static let shared = Upscaler()
    private var model: MLModel?
    private let tile = 256, overlap = 16, factor = 4

    static func grid(length: Int, tile: Int, overlap: Int) -> [Int] {
        guard length > tile else { return [0] }
        let step = tile - overlap * 2
        var out = Array(stride(from: 0, to: length - tile, by: step)); out.append(length - tile); return out
    }

    private func load() throws -> MLModel {
        if let model { return model }
        guard let url = Bundle.main.url(forResource: "LumivexaUpscaler", withExtension: "mlmodelc") else { throw AppError.unsupportedDevice("AI upscaling") }
        let config = MLModelConfiguration(); config.computeUnits = .all
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #endif
        let m = try MLModel(contentsOf: url, configuration: config); model = m; return m
    }

    /// Restores detail and returns a picture `scale` times the input size (1, 2 or 4).
    func enhance(_ image: CIImage, scale: CGFloat, progress: @Sendable (Double) -> Void) async throws -> CIImage {
        let model = try load()
        let maxInput: CGFloat = scale >= 4 ? 1536 : 2048
        let input = image.atOrigin().fitted(longSide: maxInput), side = max(input.extent.width, input.extent.height)
        guard let base = RenderContext.cgImage(input) else { throw AppError.unreadableMedia }
        let w = base.width, h = base.height, big = CIImage(cgImage: base)
        guard let canvas = CGContext(data: nil, width: w * factor, height: h * factor, bitsPerComponent: 8, bytesPerRow: 0, space: RenderContext.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw AppError.insufficientStorage }
        let xs = Self.grid(length: w, tile: tile, overlap: overlap), ys = Self.grid(length: h, tile: tile, overlap: overlap)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, tile, tile, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        guard let buffer else { throw AppError.insufficientStorage }
        var done = 0
        for y in ys { for x in xs {
            try Task.checkCancellation()
            let t = big.clampedToExtent().transformed(by: .init(translationX: -CGFloat(x), y: -CGFloat(y)))
            RenderContext.shared.render(t, to: buffer, bounds: CGRect(x: 0, y: 0, width: tile, height: tile), colorSpace: RenderContext.sRGB)
            let out = try await model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)]))
            guard let result = out.featureValue(for: "upscaled")?.imageBufferValue else { throw AppError.exportFailed("") }
            // Trim the overlap, except along the outer edge.
            let l = x == 0 ? 0 : overlap, b = y == 0 ? 0 : overlap
            let r = x + tile >= w ? 0 : overlap, u = y + tile >= h ? 0 : overlap
            let keep = CGRect(x: l * factor, y: b * factor, width: (tile - l - r) * factor, height: (tile - b - u) * factor)
            if let cg = RenderContext.shared.createCGImage(CIImage(cvPixelBuffer: result, options: [.colorSpace: RenderContext.sRGB]), from: keep, format: .RGBA8, colorSpace: RenderContext.sRGB) {
                canvas.draw(cg, in: CGRect(x: (x + l) * factor, y: (y + b) * factor, width: Int(keep.width), height: Int(keep.height)))
            }
            done += 1; progress(Double(done) / Double(xs.count * ys.count))
        } }
        guard let final = canvas.makeImage() else { throw AppError.insufficientStorage }
        let target = max(image.extent.width, image.extent.height) * scale
        let limit = min(target, side * CGFloat(factor), 8192)
        return CIImage(cgImage: final).fitted(longSide: limit)
    }
}
