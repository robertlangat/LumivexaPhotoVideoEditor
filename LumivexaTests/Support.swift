import XCTest
import CoreImage
@testable import Lumivexa

struct Pixels {
    let w: Int, h: Int, px: [UInt8]
    init(_ image: CIImage) {
        let i = image.atOrigin(); w = Int(i.extent.width); h = Int(i.extent.height); var p = [UInt8](repeating: 0, count: w * h * 4)
        RenderContext.shared.render(i, toBitmap: &p, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: RenderContext.sRGB); px = p
    }
    /// Top-left origin.
    subscript(_ x: Int, _ y: Int) -> SIMD4<Int> { let i = (y * w + x) * 4; return SIMD4(Int(px[i]), Int(px[i + 1]), Int(px[i + 2]), Int(px[i + 3])) }
    func meanDifference(_ o: Pixels, in r: CGRect? = nil) -> Double {
        let r = r ?? CGRect(x: 0, y: 0, width: w, height: h); var s = 0, n = 0
        for y in Int(r.minY)..<Int(r.maxY) { for x in Int(r.minX)..<Int(r.maxX) { let a = self[x, y], b = o[x, y]; s += abs(a.x - b.x) + abs(a.y - b.y) + abs(a.z - b.z); n += 3 } }
        return Double(s) / Double(max(n, 1))
    }
}

enum Fixture {
    static func folder() -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString)"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    static func media() -> MediaStore { MediaStore(folder: folder()) }
    static func inputs() -> RenderInputs { RenderInputs(media: media()) }
    static func bake(_ i: CIImage) -> CIImage { CIImage(cgImage: RenderContext.cgImage(i)!) }
    static var photo: CIImage { bake(Samples.image("coffee")!) }

    /// A drawn face with exact landmarks, so beauty and makeup can be measured without a detector.
    static func face(side: Int = 600) -> (CIImage, FaceGeometry) {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; let s = CGFloat(side)
        let img = UIGraphicsImageRenderer(size: CGSize(width: s, height: s), format: f).image { c in
            UIColor(hex: "3B6EA5").setFill(); c.fill(CGRect(x: 0, y: 0, width: s, height: s))
            UIColor(hex: "C68E6E").setFill(); UIBezierPath(ovalIn: CGRect(x: s * 0.25, y: s * 0.15, width: s * 0.5, height: s * 0.7)).fill()
            var rng = SeededRandom(seed: 9); for _ in 0..<500 { UIColor(hex: rng.next() > 0.5 ? "B87E5E" : "D19A7A").setFill(); c.fill(CGRect(x: s * (0.32 + 0.36 * rng.next()), y: s * (0.3 + 0.4 * rng.next()), width: 3, height: 3)) }
            for x in [0.39, 0.61] { UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: s * (x - 0.05), y: s * 0.40, width: s * 0.1, height: s * 0.045)).fill(); UIColor(hex: "4A2F20").setFill(); UIBezierPath(ovalIn: CGRect(x: s * (x - 0.018), y: s * 0.404, width: s * 0.036, height: s * 0.036)).fill() }
            UIColor(hex: "B0605A").setFill(); UIBezierPath(ovalIn: CGRect(x: s * 0.42, y: s * 0.66, width: s * 0.16, height: s * 0.06)).fill()
        }
        func ring(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ n: Int) -> [CGPoint] { (0..<n).map { let a = Double($0) / Double(n) * 2 * .pi; return CGPoint(x: cx + rx * cos(a), y: 1 - (cy + ry * sin(a))) } }
        let contour = (0...16).map { i -> CGPoint in let a = Double(i) / 16 * .pi; return CGPoint(x: 0.5 - 0.25 * cos(a), y: 1 - (0.5 + 0.35 * sin(a))) }
        let g = FaceGeometry(box: CGRect(x: 0.25, y: 0.15, width: 0.5, height: 0.6), contour: contour, leftEye: ring(0.39, 0.4225, 0.05, 0.0225, 8), rightEye: ring(0.61, 0.4225, 0.05, 0.0225, 8), leftBrow: ring(0.39, 0.36, 0.055, 0.012, 6), rightBrow: ring(0.61, 0.36, 0.055, 0.012, 6),
                             nose: ring(0.5, 0.55, 0.045, 0.05, 8), noseCrest: [CGPoint(x: 0.5, y: 0.58), CGPoint(x: 0.5, y: 0.5)], outerLips: ring(0.5, 0.69, 0.08, 0.03, 12), innerLips: ring(0.5, 0.69, 0.05, 0.004, 8))
        return (CIImage(cgImage: img.cgImage!), g)
    }
    static func video(_ sample: String = "ocean", seconds: Double = 2, in media: MediaStore) async throws -> VideoClip {
        let n = "clip-\(UUID().uuidString).mp4"; try await VideoTools.still(Samples.image(sample)!.fitted(longSide: 480), seconds: seconds, to: media.url(n)); return try await VideoTools.clip(n, media: media)
    }
    /// Frame n is a flat grey of brightness proportional to n: order and timing can be read from pixels.
    static func ramp(seconds: Double = 1.5, in media: MediaStore) async throws -> String {
        let n = "ramp-\(UUID().uuidString).mp4", size = CGSize(width: 320, height: 240), (w, input, adaptor) = try VideoTools.writer(media.url(n), size, bitrate: 2_000_000); w.startWriting(); w.startSession(atSourceTime: .zero)
        let count = Int(seconds * 30)
        for i in 0..<count { while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }; let b = try VideoTools.buffer(adaptor), v = CGFloat(i) / CGFloat(count); RenderContext.shared.render(CIImage(color: CIColor(red: v, green: v, blue: v)).cropped(to: CGRect(origin: .zero, size: size)), to: b, bounds: CGRect(origin: .zero, size: size), colorSpace: RenderContext.sRGB); adaptor.append(b, withPresentationTime: .init(value: Int64(i), timescale: 30)) }
        input.markAsFinished(); await w.finishWriting(); return n
    }
}
