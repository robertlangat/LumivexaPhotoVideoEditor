import CoreImage
import simd

/// Turns `GeometryState` into one projective matrix, so crop, straighten, flips and perspective
/// resample the picture once and brush points can be mapped back to the original.
struct GeometryTransform {
    let source: CGSize
    let output: CGSize
    /// source pixels → output pixels, both with a top-left origin
    let matrix: simd_double3x3
    let inverse: simd_double3x3

    init(_ g: GeometryState, source: CGSize) {
        self.source = source
        let w = source.width, h = source.height
        let turned = g.quarterTurns % 2 != 0
        let frame = turned ? CGSize(width: h, height: w) : source
        func translate(_ x: Double, _ y: Double) -> simd_double3x3 { simd_double3x3(rows: [SIMD3(1, 0, x), SIMD3(0, 1, y), SIMD3(0, 0, 1)]) }
        func rotate(_ degrees: Double) -> simd_double3x3 { let a = degrees * .pi / 180; return simd_double3x3(rows: [SIMD3(cos(a), -sin(a), 0), SIMD3(sin(a), cos(a), 0), SIMD3(0, 0, 1)]) }
        func scale(_ x: Double, _ y: Double) -> simd_double3x3 { simd_double3x3(diagonal: SIMD3(x, y, 1)) }
        let long = max(w, h)
        let tilt = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(g.perspectiveH * 0.7 / long, g.perspectiveV * 0.7 / long, 1)])
        let quarter = rotate(Double(((g.quarterTurns % 4) + 4) % 4) * 90)
        let core = rotate(g.straighten) * tilt * scale(g.flipH ? -1 : 1, g.flipV ? -1 : 1) * quarter * translate(-w / 2, -h / 2)
        let coreInverse = core.inverse

        // Smallest zoom at which the straightened frame has no empty corners.
        func covers(_ s: Double) -> Bool {
            for (x, y) in [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)] {
                let p = coreInverse * SIMD3(x * frame.width / s, y * frame.height / s, 1)
                guard p.z > 0.05 else { return false }
                let q = CGPoint(x: p.x / p.z, y: p.y / p.z)
                if q.x < -0.5 || q.y < -0.5 || q.x > w + 0.5 || q.y > h + 0.5 { return false }
            }
            return true
        }
        var s = 1.0
        if !covers(1) {
            var lo = 1.0, hi = 6.0
            for _ in 0..<24 { let mid = (lo + hi) / 2; if covers(mid) { hi = mid } else { lo = mid } }
            s = hi
        }
        let crop = g.crop.cg
        output = CGSize(width: max((frame.width * crop.width).rounded(), 1), height: max((frame.height * crop.height).rounded(), 1))
        matrix = translate(frame.width / 2 - crop.minX * frame.width, frame.height / 2 - crop.minY * frame.height) * scale(s, s) * core
        inverse = matrix.inverse
    }

    private func map(_ m: simd_double3x3, _ p: CGPoint) -> CGPoint { let v = m * SIMD3(p.x, p.y, 1); return CGPoint(x: v.x / v.z, y: v.y / v.z) }
    /// Unit point on the visible picture → unit point on the original.
    func toSource(_ unit: CGPoint) -> CGPoint { let p = map(inverse, CGPoint(x: unit.x * output.width, y: unit.y * output.height)); return CGPoint(x: p.x / source.width, y: p.y / source.height) }
    func toOutput(_ unit: CGPoint) -> CGPoint { let p = map(matrix, CGPoint(x: unit.x * source.width, y: unit.y * source.height)); return CGPoint(x: p.x / output.width, y: p.y / output.height) }
    /// Local magnification at the picture's centre: how much bigger a source length looks on screen.
    var magnification: Double {
        let a = map(matrix, CGPoint(x: source.width / 2, y: source.height / 2)), b = map(matrix, CGPoint(x: source.width / 2 + 1, y: source.height / 2))
        return a.distance(b)
    }

    func apply(to image: CIImage) -> CIImage {
        let img = image.atOrigin()
        func corner(_ x: Double, _ y: Double) -> CGPoint { let p = map(matrix, CGPoint(x: x, y: y)); return CGPoint(x: p.x, y: output.height - p.y) }
        let f = CIFilter.perspectiveTransform()
        f.inputImage = img
        f.topLeft = corner(0, 0); f.topRight = corner(source.width, 0); f.bottomRight = corner(source.width, source.height); f.bottomLeft = corner(0, source.height)
        return (f.outputImage ?? img).cropped(to: CGRect(origin: .zero, size: output))
    }
}
