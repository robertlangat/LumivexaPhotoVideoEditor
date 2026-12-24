import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit

/// One Metal-backed Core Image context for the whole app; contexts are expensive to create.
enum RenderContext {
    static let device: MTLDevice? = MTLCreateSystemDefaultDevice()
    static let queue: MTLCommandQueue? = device?.makeCommandQueue()
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    /// Editing maths runs on gamma-encoded sRGB so sliders feel even from shadows to highlights.
    static let shared: CIContext = {
        let options: [CIContextOption: Any] = [.workingColorSpace: sRGB, .cacheIntermediates: false, .name: "Lumivexa"]
        if let queue { return CIContext(mtlCommandQueue: queue, options: options) }
        return CIContext(options: options)
    }()

    static func cgImage(_ image: CIImage) -> CGImage? {
        let extent = image.extent.integral
        guard !extent.isInfinite, extent.width >= 1, extent.height >= 1 else { return nil }
        return shared.createCGImage(image, from: extent, format: .RGBA8, colorSpace: sRGB)
    }
    static func uiImage(_ image: CIImage) -> UIImage? { cgImage(image).map { UIImage(cgImage: $0) } }
}

/// Loads the compiled Metal kernels once. If a kernel is missing the stage is skipped, never crashed.
enum Kernels {
    private static let library: Data? = Bundle.main.url(forResource: "default", withExtension: "metallib").flatMap { try? Data(contentsOf: $0) }
    private static func colour(_ name: String) -> CIColorKernel? { library.flatMap { try? CIColorKernel(functionName: name, fromMetalLibraryData: $0) } }
    private static func general(_ name: String) -> CIKernel? { library.flatMap { try? CIKernel(functionName: name, fromMetalLibraryData: $0) } }
    private static func warp(_ name: String) -> CIWarpKernel? { library.flatMap { try? CIWarpKernel(functionName: name, fromMetalLibraryData: $0) } }

    static let skinLikelihood = colour("skinLikelihood")
    static let smoothSkin = colour("smoothSkin")
    static let evenSpots = colour("evenSpots")
    static let reduceShine = colour("reduceShine")
    static let whiten = colour("whiten")
    static let pigment = colour("pigment")
    static let scanlines = colour("scanlines")
    static let bilateral = general("bilateral")
    static let paint = general("paint")
    static let glitch = general("glitch")
    static let magnify = warp("magnify")
    static let push = warp("push")

    static var allLoaded: Bool {
        [skinLikelihood, smoothSkin, evenSpots, reduceShine, whiten, pigment, scanlines, bilateral, paint, glitch, magnify, push].allSatisfy { $0 != nil }
    }
}

extension CIImage {
    func colourKernel(_ kernel: CIColorKernel?, _ args: Any...) -> CIImage { kernel?.apply(extent: extent, arguments: args) ?? self }
    func generalKernel(_ kernel: CIKernel?, reach: CGFloat, _ args: Any...) -> CIImage {
        guard let kernel else { return self }
        let e = extent
        return kernel.apply(extent: e, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) }, arguments: [clampedToExtent()] + args)?.cropped(to: e) ?? self
    }
    func warpKernel(_ kernel: CIWarpKernel?, reach: CGFloat, _ args: Any...) -> CIImage {
        guard let kernel else { return self }
        let e = extent
        return kernel.apply(extent: e, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) }, image: clampedToExtent(), arguments: args)?.cropped(to: e) ?? self
    }
    func blurred(_ radius: CGFloat) -> CIImage {
        guard radius > 0.2 else { return self }
        return clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: extent)
    }
    func blended(over background: CIImage, mask: CIImage) -> CIImage {
        let f = CIFilter.blendWithMask(); f.inputImage = self; f.backgroundImage = background; f.maskImage = mask
        return f.outputImage?.cropped(to: background.extent) ?? background
    }
    func mixed(with other: CIImage, amount: CGFloat) -> CIImage {
        if amount <= 0.001 { return self }
        if amount >= 0.999 { return other }
        let f = CIFilter.dissolveTransition(); f.inputImage = self; f.targetImage = other; f.time = Float(amount)
        return f.outputImage?.cropped(to: extent) ?? self
    }
    func opacity(_ value: CGFloat) -> CIImage {
        guard value < 0.999 else { return self }
        let v = max(value, 0)
        return applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: v, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: v, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: v, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: v)])
    }
    func screened(over background: CIImage) -> CIImage {
        let f = CIFilter.screenBlendMode(); f.inputImage = self; f.backgroundImage = background
        return f.outputImage?.cropped(to: background.extent) ?? background
    }
    func atOrigin() -> CIImage { transformed(by: .init(translationX: -extent.minX, y: -extent.minY)) }
    func scaled(_ s: CGFloat) -> CIImage {
        guard abs(s - 1) > 0.0005 else { return self }
        if s < 0.6 {
            let f = CIFilter.lanczosScaleTransform(); f.inputImage = self; f.scale = Float(s); f.aspectRatio = 1
            if let out = f.outputImage { return out }
        }
        return transformed(by: .init(scaleX: s, y: s), highQualityDownsample: true)
    }
    func fitted(longSide: CGFloat) -> CIImage {
        let side = max(extent.width, extent.height)
        guard side > longSide else { return self }
        let s = longSide / side
        let w = (extent.width * s).rounded(), h = (extent.height * s).rounded()
        return scaled(s).atOrigin().cropped(to: CGRect(x: 0, y: 0, width: max(w - 1, 1), height: max(h - 1, 1)))
    }
    /// Scale to cover `rect`, centred, cropped.
    func filling(_ rect: CGRect) -> CIImage {
        let s = max(rect.width / extent.width, rect.height / extent.height)
        let t = scaled(s).atOrigin()
        return t.transformed(by: .init(translationX: rect.midX - t.extent.width / 2, y: rect.midY - t.extent.height / 2)).cropped(to: rect)
    }
    func fitting(_ rect: CGRect) -> CIImage {
        let s = min(rect.width / extent.width, rect.height / extent.height)
        let t = scaled(s).atOrigin()
        return t.transformed(by: .init(translationX: rect.midX - t.extent.width / 2, y: rect.midY - t.extent.height / 2))
    }
    static func solid(_ hex: String, _ rect: CGRect, alpha: CGFloat = 1) -> CIImage {
        CIImage(color: CIColor(color: UIColor(hex: hex).withAlphaComponent(alpha))).cropped(to: rect)
    }
    /// Linear gradient through the centre of `rect`; 90° runs top to bottom.
    static func gradient(_ colours: [String], angle: Double, in rect: CGRect) -> CIImage {
        guard colours.count > 1 else { return .solid(colours.first ?? "FFFFFF", rect) }
        let a = angle * .pi / 180, dx = cos(a), dy = -sin(a)
        let half = (abs(dx) * rect.width + abs(dy) * rect.height) / 2
        let f = CIFilter.linearGradient()
        f.point0 = CGPoint(x: rect.midX - dx * half, y: rect.midY - dy * half)
        f.point1 = CGPoint(x: rect.midX + dx * half, y: rect.midY + dy * half)
        f.color0 = CIColor(color: UIColor(hex: colours[0])); f.color1 = CIColor(color: UIColor(hex: colours[colours.count - 1]))
        return (f.outputImage ?? .empty()).cropped(to: rect)
    }
    static func radial(centre: CGPoint, r0: CGFloat, r1: CGFloat, _ c0: CIColor, _ c1: CIColor) -> CIImage {
        let f = CIFilter.radialGradient(); f.center = centre; f.radius0 = Float(r0); f.radius1 = Float(r1); f.color0 = c0; f.color1 = c1
        return f.outputImage ?? .empty()
    }
}
