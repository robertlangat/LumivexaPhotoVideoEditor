import CoreImage
import UIKit

/// All looks, loaded from `filters.json`, plus a cache of their GPU lookup tables.
final class FilterLibrary: @unchecked Sendable {
    static let shared = FilterLibrary()
    let all: [FilterRecipe]
    let categories: [String]
    private let byID: [String: FilterRecipe]
    private let lock = NSLock()
    private var cubes: [GradeParameters: Data] = [:]
    private var order: [GradeParameters] = []

    init(bundle: Bundle = .main) {
        all = bundle.json([FilterRecipe].self, "filters") ?? []
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>(); categories = all.map(\.category).filter { seen.insert($0).inserted }
    }

    subscript(_ id: String?) -> FilterRecipe? { id.flatMap { byID[$0] } }
    func filters(in category: String) -> [FilterRecipe] { all.filter { $0.category == category } }

    private func cube(for p: GradeParameters) -> Data {
        lock.lock(); if let hit = cubes[p] { lock.unlock(); return hit }; lock.unlock()
        let data = ColourMath.cube(p, size: Self.cubeSize)
        lock.lock(); defer { lock.unlock() }
        cubes[p] = data; order.append(p)
        if order.count > 48 { cubes[order.removeFirst()] = nil }
        return data
    }
    static let cubeSize = 32

    func grade(_ image: CIImage, _ p: GradeParameters) -> CIImage {
        guard !p.isIdentity else { return image }
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = image; f.cubeDimension = Float(Self.cubeSize); f.cubeData = cube(for: p); f.colorSpace = RenderContext.sRGB
        return f.outputImage ?? image
    }

    /// A look on its own, including the parts a lookup table can't hold (grain, vignette, glow).
    func apply(_ id: String?, intensity: Double, to image: CIImage, seed: Double = 0) -> CIImage {
        guard let recipe = self[id], intensity > 0 else { return image }
        var p = GradeParameters(); p.filter = recipe; p.filterIntensity = intensity
        return finish(grade(image, p), recipe, intensity, seed: seed)
    }

    func finish(_ image: CIImage, _ r: FilterRecipe, _ k: Double, seed: Double = 0) -> CIImage {
        var out = image; let side = max(image.extent.width, image.extent.height)
        if r.glow > 0 { out = Texture.glow(out, amount: r.glow * k, radius: side * 0.014) }
        if r.vignette > 0 { out = Texture.vignette(out, amount: r.vignette * k) }
        if r.grain > 0 { out = Texture.grain(out, amount: r.grain * k, seed: seed) }
        return out
    }
}

extension Bundle {
    func json<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let url = url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
        do { return try JSONDecoder().decode(type, from: data) } catch { assertionFailure("\(name).json: \(error)"); return nil }
    }
}

/// Shared texture stages.
enum Texture {
    static func vignette(_ image: CIImage, amount: Double) -> CIImage {
        let e = image.extent; guard amount != 0 else { return image }
        let r = hypot(e.width, e.height) / 2, light = amount < 0
        let edge: CGFloat = light ? 1 : 0, a = min(abs(amount), 1) * 0.85
        let g = CIImage.radial(centre: CGPoint(x: e.midX, y: e.midY), r0: r * 0.42, r1: r * 1.05,
                               CIColor(red: edge, green: edge, blue: edge, alpha: 0), CIColor(red: edge, green: edge, blue: edge, alpha: a))
        return g.cropped(to: e).composited(over: image).cropped(to: e)
    }
    static func grain(_ image: CIImage, amount: Double, seed: Double = 0) -> CIImage {
        guard amount > 0, let noise = CIFilter.randomGenerator().outputImage else { return image }
        let e = image.extent, s = max(e.width, e.height) / 1500
        let offset = CGAffineTransform(translationX: -CGFloat(Int(seed * 977) % 400), y: -CGFloat(Int(seed * 577) % 400))
        let k = CGFloat(amount) * 0.34
        let mono = noise.transformed(by: offset).transformed(by: .init(scaleX: max(s, 0.6), y: max(s, 0.6))).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0.5 - k / 2, y: 0.5 - k / 2, z: 0.5 - k / 2, w: 1)]).cropped(to: e)
        let f = CIFilter.overlayBlendMode(); f.inputImage = mono; f.backgroundImage = image
        guard let out = f.outputImage else { return image }
        return out.cropped(to: e).keepingAlpha(of: image)
    }
    static func glow(_ image: CIImage, amount: Double, radius: CGFloat) -> CIImage {
        guard amount > 0 else { return image }
        let soft = image.blurred(radius).applyingFilter("CIColorControls", parameters: ["inputBrightness": 0.02, "inputContrast": 1.1, "inputSaturation": 1.1])
        let f = CIFilter.screenBlendMode(); f.inputImage = soft.opacity(0.75); f.backgroundImage = image
        return image.mixed(with: (f.outputImage ?? image).cropped(to: image.extent), amount: min(amount, 1) * 0.6)
    }
}

extension CIImage {
    func keepingAlpha(of source: CIImage) -> CIImage {
        let f = CIFilter.sourceInCompositing(); f.inputImage = self; f.backgroundImage = source
        return f.outputImage ?? self
    }
}
