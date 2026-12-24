import CoreImage
import UIKit

/// Brush masks and content repair, always in the original picture's coordinates.
enum RetouchEngine {
    /// White-on-black mask of a brushed path. Points are unit, top-left origin; radius is a fraction of the long side.
    static func strokeMask(_ points: [UnitPoint2], radius: Double, extent e: CGRect, feather: Double = 0.35, cap: CGFloat = 1600) -> CIImage {
        let s = min(1, cap / max(e.width, e.height)), w = max(Int(e.width * s), 1), h = max(Int(e.height * s), 1), r = radius * max(e.width, e.height) * s
        guard !points.isEmpty, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return .solid("000000", e) }
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setStrokeColor(gray: 1, alpha: 1); c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(max(r * 2 * (1 - feather * 0.5), 1))
        let pts = points.map { CGPoint(x: $0.x * Double(w), y: (1 - $0.y) * Double(h)) }
        c.addPath(smooth(pts)); c.strokePath()
        guard let cg = c.makeImage() else { return .solid("000000", e) }
        return CIImage(cgImage: cg, options: [.colorSpace: NSNull()]).blurred(r * feather * 0.5)
            .transformed(by: .init(scaleX: e.width / CGFloat(w), y: e.height / CGFloat(h))).transformed(by: .init(translationX: e.minX, y: e.minY)).cropped(to: e)
    }
    static func smooth(_ p: [CGPoint]) -> CGPath {
        let path = CGMutablePath(); guard let f = p.first else { return path }
        path.move(to: f); if p.count < 3 { path.addLine(to: p.last! + CGPoint(x: 0.01, y: 0)); return path }
        for i in 1..<(p.count - 1) { path.addQuadCurve(to: p[i].lerp(p[i + 1], 0.5), control: p[i]) }
        path.addLine(to: p.last!); return path
    }

    /// Computes the repaired patch for a remove/heal stroke and stores it in the project.
    static func makePatch(_ op: RetouchOp, on image: CIImage, media: MediaStore) throws -> RetouchOp {
        var op = op; let e = image.extent, long = max(e.width, e.height)
        let xs = op.points.map(\.x), ys = op.points.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return op }
        let r = op.radius * long
        let hole = CGRect(x: x0 * e.width - r, y: (1 - y1) * e.height - r, width: (x1 - x0) * e.width + 2 * r, height: (y1 - y0) * e.height + 2 * r)
        let grow = max(hole.width, hole.height) * (op.kind == .heal ? 1.0 : 0.9) + 12
        let region = hole.insetBy(dx: -grow, dy: -grow).intersection(e).integral
        guard region.width > 20, region.height > 20 else { throw AppError.unreadableMedia }
        let k = min(1, 640 / max(region.width, region.height)), w = Int(region.width * k), h = Int(region.height * k), small = CGRect(x: 0, y: 0, width: w, height: h)
        func shrink(_ i: CIImage) -> CIImage { i.cropped(to: region).transformed(by: .init(translationX: -region.minX, y: -region.minY)).transformed(by: .init(scaleX: CGFloat(w) / region.width, y: CGFloat(h) / region.height), highQualityDownsample: true) }
        var px = [UInt8](repeating: 0, count: w * h * 4), mk = px
        RenderContext.shared.render(shrink(image), toBitmap: &px, rowBytes: w * 4, bounds: small, format: .RGBA8, colorSpace: RenderContext.sRGB)
        let full = strokeMask(op.points, radius: op.radius, extent: e, feather: 0.1, cap: 3000)
        RenderContext.shared.render(shrink(full), toBitmap: &mk, rowBytes: w * 4, bounds: small, format: .RGBA8, colorSpace: RenderContext.sRGB)
        let mask = (0..<(w * h)).map { mk[$0 * 4] > 40 ? UInt8(255) : 0 }
        let fixed = Inpainter.fill(.init(width: w, height: h, rgba: px), mask: mask)
        let img = CIImage(bitmapData: Data(fixed.rgba), bytesPerRow: w * 4, size: CGSize(width: w, height: h), format: .RGBA8, colorSpace: RenderContext.sRGB)
        op.patchRect = UnitRect(x: region.minX / e.width, y: region.minY / e.height, w: region.width / e.width, h: region.height / e.height)   // bottom-left origin
        try media.writePNG(img, as: op.patchFile)
        return op
    }

    static func apply(_ ops: [RetouchOp], to image: CIImage, media: MediaStore) -> CIImage {
        ops.reduce(image) { img, op in
            let e = img.extent
            let mask = strokeMask(op.points, radius: op.radius * (op.kind == .clone ? 1 : 1.12), extent: e, feather: op.kind == .clone ? 0.4 : 0.22)
            if op.kind == .clone {
                let moved = img.clampedToExtent().transformed(by: .init(translationX: -op.offset.x * e.width, y: op.offset.y * e.height)).cropped(to: e)
                return moved.blended(over: img, mask: mask)
            }
            guard let patch = media.image(op.patchFile) else { return img }
            let r = CGRect(x: op.patchRect.x * e.width, y: op.patchRect.y * e.height, width: op.patchRect.w * e.width, height: op.patchRect.h * e.height)
            let placed = patch.transformed(by: .init(scaleX: r.width / patch.extent.width, y: r.height / patch.extent.height)).transformed(by: .init(translationX: r.minX, y: r.minY))
            return placed.composited(over: img).cropped(to: e).blended(over: img, mask: mask)
        }
    }
}
