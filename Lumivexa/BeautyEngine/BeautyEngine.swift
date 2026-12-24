import CoreImage
import UIKit

enum BeautyTool: String, CaseIterable, Codable, Identifiable {
    case smooth, blemish, acne, brighten, tone, darkCircles, teeth, eyeBright, eyeSize
    case slimFace, jaw, nose, lips, forehead, chin, glow, shine, wrinkles, texture
    var id: String { rawValue }
    var title: String {
        switch self {
        case .smooth: String(localized: "Smooth"); case .blemish: String(localized: "Blemishes"); case .acne: String(localized: "Acne")
        case .brighten: String(localized: "Brighten"); case .tone: String(localized: "Skin Tone"); case .darkCircles: String(localized: "Dark Circles")
        case .teeth: String(localized: "Teeth"); case .eyeBright: String(localized: "Bright Eyes"); case .eyeSize: String(localized: "Eye Size")
        case .slimFace: String(localized: "Slim Face"); case .jaw: String(localized: "Jawline"); case .nose: String(localized: "Nose")
        case .lips: String(localized: "Lips"); case .forehead: String(localized: "Forehead"); case .chin: String(localized: "Chin")
        case .glow: String(localized: "Glow"); case .shine: String(localized: "Shine"); case .wrinkles: String(localized: "Wrinkles")
        case .texture: String(localized: "Texture")
        }
    }
    var symbol: String {
        switch self {
        case .smooth: "drop"; case .blemish: "bandage"; case .acne: "circle.grid.cross"; case .brighten: "sun.max"; case .tone: "paintpalette"
        case .darkCircles: "moon.zzz"; case .teeth: "mouth"; case .eyeBright: "eye"; case .eyeSize: "eye.circle"; case .slimFace: "face.smiling"
        case .jaw: "arrow.down.right.and.arrow.up.left"; case .nose: "nose"; case .lips: "mouth.fill"; case .forehead: "arrow.down.to.line"
        case .chin: "arrow.up.to.line"; case .glow: "sparkles"; case .shine: "sun.dust"; case .wrinkles: "water.waves"; case .texture: "square.grid.3x3.square"
        }
    }
}

struct BeautyPreset: Identifiable {
    let id: String; let title: String; let values: [BeautyTool: Double]
    static let all: [BeautyPreset] = [
        .init(id: "natural", title: String(localized: "Natural"), values: [.smooth: 25, .blemish: 30, .darkCircles: 20, .texture: 40]),
        .init(id: "fresh", title: String(localized: "Fresh"), values: [.smooth: 28, .brighten: 30, .eyeBright: 30, .darkCircles: 35, .teeth: 25, .texture: 35]),
        .init(id: "softglow", title: String(localized: "Soft Glow"), values: [.smooth: 38, .glow: 45, .brighten: 18, .blemish: 40, .texture: 20]),
        .init(id: "radiant", title: String(localized: "Radiant"), values: [.smooth: 30, .glow: 30, .brighten: 40, .tone: 30, .eyeBright: 35, .texture: 30]),
        .init(id: "glamour", title: String(localized: "Glamour"), values: [.smooth: 48, .eyeSize: 22, .slimFace: 22, .eyeBright: 45, .lips: 25, .teeth: 40, .texture: 20]),
        .init(id: "studio", title: String(localized: "Studio"), values: [.smooth: 35, .shine: 60, .blemish: 60, .darkCircles: 45, .wrinkles: 30, .texture: 45]),
        .init(id: "elegant", title: String(localized: "Elegant"), values: [.smooth: 34, .jaw: 25, .nose: 15, .eyeBright: 25, .wrinkles: 30, .texture: 35]),
        .init(id: "goldenhour", title: String(localized: "Golden Hour"), values: [.smooth: 26, .tone: 65, .glow: 40, .texture: 30]),
        .init(id: "flawless", title: String(localized: "Flawless"), values: [.smooth: 60, .blemish: 75, .acne: 75, .darkCircles: 55, .wrinkles: 45, .shine: 40, .texture: 25]),
        .init(id: "classic", title: String(localized: "Classic"), values: [.smooth: 32, .teeth: 30, .eyeBright: 20, .slimFace: 12, .texture: 35]),
        .init(id: "warm", title: String(localized: "Warm Beauty"), values: [.smooth: 30, .tone: 45, .brighten: 15, .lips: 15, .texture: 30]),
        .init(id: "portrait", title: String(localized: "Natural Portrait"), values: [.smooth: 18, .blemish: 45, .acne: 40, .darkCircles: 25, .shine: 25, .texture: 60]),
    ]
}

/// Region-based portrait retouching. Every stage is confined by a mask built from facial landmarks.
enum BeautyEngine {
    static func apply(_ values: [String: Double], faces unit: [FaceGeometry], to image: CIImage, live: Bool = false) -> CIImage {
        guard !values.isEmpty, !unit.isEmpty else { return image }
        func v(_ t: BeautyTool) -> CGFloat { CGFloat((values[t.rawValue] ?? 0) / 100) }
        var out = image
        let faces = unit.prefix(live ? 2 : 8).map { $0.inPixels(image.extent) }

        for face in faces {
            let w = face.faceWidth
            let area = face.oval.bounds.insetBy(dx: -w * 0.25, dy: -w * 0.25).intersection(image.extent).integral
            guard area.width > 8, area.height > 8 else { continue }
            var skin = out.cropped(to: area)
            let needsSkin = [.smooth, .blemish, .acne, .brighten, .tone, .glow, .shine, .wrinkles, .texture].contains { v($0) > 0 }
            if needsSkin {
                let region = FaceMask.skin(face, in: area)
                let mask = skin.colourKernel(Kernels.skinLikelihood, skin.blurred(w * 0.008), region).blurred(w * 0.012)
                if v(.blemish) > 0 || v(.acne) > 0 {
                    skin = skin.colourKernel(Kernels.evenSpots, skin, skin.blurred(w * 0.035), mask, v(.blemish) * 0.9, v(.acne))
                }
                if v(.wrinkles) > 0 {
                    let lines = FaceMask.wrinkles(face, in: area)
                    let m = lines.colourKernel(Kernels.skinLikelihood, skin, lines)
                    skin = skin.colourKernel(Kernels.evenSpots, skin, skin.blurred(w * 0.022), m, v(.wrinkles) * 0.85, 0.0)
                }
                if v(.smooth) > 0 {
                    let radius = w * 0.045
                    var soft = skin.generalKernel(Kernels.bilateral, reach: radius + 2, radius, 0.085)
                    if !live { soft = soft.generalKernel(Kernels.bilateral, reach: radius * 0.6 + 2, radius * 0.5, 0.07) }
                    // Texture keeps at least a third of the pores even at full strength.
                    skin = skin.colourKernel(Kernels.smoothSkin, skin, soft, skin.blurred(w * 0.006), mask, v(.smooth) * 0.9, 0.35 + v(.texture) * 0.55)
                } else if v(.texture) > 0 {
                    let crisp = skin.applyingFilter("CIUnsharpMask", parameters: ["inputRadius": w * 0.006, "inputIntensity": v(.texture) * 0.9])
                    skin = crisp.blended(over: skin, mask: mask)
                }
                if v(.shine) > 0 { skin = skin.colourKernel(Kernels.reduceShine, skin, skin.blurred(w * 0.09), mask, v(.shine) * 0.8) }
                if v(.brighten) > 0 || v(.tone) > 0 {
                    // A gamma lift keeps deep skin deep; nothing is pushed towards white.
                    let lift = skin.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 - v(.brighten) * 0.24])
                        .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1 + v(.tone) * 0.07, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 1 - v(.tone) * 0.09, w: 0)])
                    skin = lift.blended(over: skin, mask: mask)
                }
                if v(.glow) > 0 {
                    let bloom = Texture.glow(skin, amount: 0.9, radius: w * 0.05)
                    skin = bloom.blended(over: skin, mask: mask.opacity(v(.glow) * 0.8).composited(over: .solid("000000", area)))
                }
            }
            if v(.darkCircles) > 0 {
                let m = FaceMask.underEyes(face, in: area)
                let lift = skin.colourKernel(Kernels.evenSpots, skin, skin.blurred(w * 0.05).applyingFilter("CIGammaAdjust", parameters: ["inputPower": 0.86]), m, v(.darkCircles) * 0.75, v(.darkCircles) * 0.2)
                skin = lift
            }
            if v(.eyeBright) > 0 {
                let m = FaceMask.polygons([face.leftEye, face.rightEye], feather: w * 0.008, in: area)
                skin = skin.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1 - v(.eyeBright) * 0.35]).applyingFilter("CIUnsharpMask", parameters: ["inputRadius": w * 0.01, "inputIntensity": v(.eyeBright) * 0.6]).blended(over: skin, mask: m)
            }
            if v(.teeth) > 0, face.innerLips.count >= 4, face.innerLips.bounds.height > w * 0.02 {
                skin = skin.colourKernel(Kernels.whiten, skin, FaceMask.polygons([face.innerLips], feather: w * 0.006, in: area), v(.teeth), 0.28)
            }
            out = skin.composited(over: out).cropped(to: image.extent)
        }
        for face in faces { out = reshape(out, face, v) }
        return out
    }

    /// Geometry edits as smooth local warps. Limits are small on purpose so people still look like themselves.
    private static func reshape(_ image: CIImage, _ f: FaceGeometry, _ v: (BeautyTool) -> CGFloat) -> CIImage {
        var out = image; let w = f.faceWidth, up = f.up
        func push(_ centre: CGPoint, _ radius: CGFloat, _ shift: CGPoint) {
            out = out.warpKernel(Kernels.push, reach: shift.length + 2, CIVector(cgPoint: centre), radius, CIVector(cgPoint: shift))
        }
        func magnify(_ centre: CGPoint, _ radius: CGFloat, _ amount: CGFloat) {
            out = out.warpKernel(Kernels.magnify, reach: radius * abs(amount) + 2, CIVector(cgPoint: centre), radius, amount)
        }
        let n = f.contour.count, axis = f.eyeMid
        func inward(_ p: CGPoint) -> CGPoint { let side = (p - axis).dot(f.right); return f.right * (side > 0 ? -1 : 1) }
        if v(.slimFace) > 0 { for i in [n * 2 / 10, n * 8 / 10] { let p = f.contour[min(i, n - 1)]; push(p, w * 0.42, inward(p) * (w * 0.055 * v(.slimFace))) } }
        if v(.jaw) > 0 { for i in [n * 32 / 100, n * 68 / 100] { let p = f.contour[min(i, n - 1)]; push(p, w * 0.32, (inward(p) + up * 0.5) * (w * 0.045 * v(.jaw))) } }
        if v(.chin) > 0 { push(f.chin, w * 0.34, up * (w * 0.05 * v(.chin))) }
        if v(.forehead) > 0 { push(f.eyeMid + up * (f.eyeMid.distance(f.chin) * 0.6), w * 0.5, up * (-w * 0.05 * v(.forehead))) }
        if v(.nose) > 0, f.nose.count > 2 {
            let c = f.nose.centroid, half = f.nose.map { abs(($0 - c).dot(f.right)) }.max() ?? w * 0.1
            for s in [-1.0, 1.0] as [CGFloat] { push(c + f.right * (s * half), half * 1.5, f.right * (-s * half * 0.28 * v(.nose))) }
        }
        if v(.eyeSize) > 0 { for e in [f.leftEye, f.rightEye] { magnify(e.centroid, max(e.bounds.width, w * 0.12) * 1.15, 0.24 * v(.eyeSize)) } }
        if v(.lips) > 0 { magnify(f.mouth, max(f.outerLips.bounds.width, w * 0.2) * 0.85, 0.16 * v(.lips)) }
        return out
    }

    /// Picks gentle values from what the picture needs, rather than a fixed preset.
    static func automatic(for image: CIImage, faces: [FaceGeometry]) -> [String: Double] {
        guard let f = faces.first?.inPixels(image.extent) else { return [:] }
        let y = ImageStats(image.cropped(to: f.oval.bounds.intersection(image.extent))).meanLuma
        let smooth = faces.first!.box.width > 0.3 ? 30.0 : 20.0
        return [BeautyTool.smooth.rawValue: smooth, BeautyTool.blemish.rawValue: 40, BeautyTool.darkCircles.rawValue: 25, BeautyTool.eyeBright.rawValue: 20,
                BeautyTool.texture.rawValue: 40, BeautyTool.brighten.rawValue: max(0, min(35, (0.45 - y) * 120)).rounded()].filter { $0.value > 0 }
    }
}

/// Soft greyscale masks drawn from landmark polygons.
enum FaceMask {
    /// `draw` works in image pixels. Raster size is capped, so cost doesn't grow with 48 MP photos.
    static func raster(in area: CGRect, feather: CGFloat, _ draw: (CGContext) -> Void) -> CIImage {
        let s = min(1, 420 / max(area.width, area.height)), w = max(Int(area.width * s), 2), h = max(Int(area.height * s), 2)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return .solid("000000", area) }
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: CGFloat(w) / area.width, y: CGFloat(h) / area.height); c.translateBy(x: -area.minX, y: -area.minY)
        c.setFillColor(gray: 1, alpha: 1); c.setStrokeColor(gray: 1, alpha: 1); c.setLineCap(.round); c.setLineJoin(.round)
        draw(c)
        guard let cg = c.makeImage() else { return .solid("000000", area) }
        let small = CIImage(cgImage: cg, options: [.colorSpace: NSNull()]).blurred(feather * s)
        return small.transformed(by: .init(scaleX: area.width / CGFloat(w), y: area.height / CGFloat(h))).transformed(by: .init(translationX: area.minX, y: area.minY)).cropped(to: area)
    }
    static func path(_ pts: [CGPoint]) -> CGPath {
        // Rounded through midpoints so 76 landmarks don't show corners.
        let p = CGMutablePath(); guard pts.count > 2 else { return p }
        p.move(to: pts[pts.count - 1].lerp(pts[0], 0.5))
        for i in pts.indices { p.addQuadCurve(to: pts[i].lerp(pts[(i + 1) % pts.count], 0.5), control: pts[i]) }
        p.closeSubpath(); return p
    }
    static func polygons(_ shapes: [[CGPoint]], minus: [[CGPoint]] = [], feather: CGFloat, in area: CGRect) -> CIImage {
        raster(in: area, feather: feather) { c in
            for s in shapes { c.addPath(path(s)); c.fillPath() }
            c.setFillColor(gray: 0, alpha: 1); for s in minus { c.addPath(path(s)); c.fillPath() }
        }
    }
    static func skin(_ f: FaceGeometry, in area: CGRect) -> CIImage {
        polygons([f.oval], minus: [f.leftEye.expanded(1.35), f.rightEye.expanded(1.35), f.leftBrow.expanded(1.05), f.rightBrow.expanded(1.05), f.outerLips.expanded(1.04)], feather: f.faceWidth * 0.022, in: area)
    }
    static func underEyes(_ f: FaceGeometry, in area: CGRect) -> CIImage {
        raster(in: area, feather: f.faceWidth * 0.02) { c in
            for eye in [f.leftEye, f.rightEye] {
                let b = eye.bounds, o = eye.centroid - f.up * (b.width * 0.42)
                c.saveGState(); c.translateBy(x: o.x, y: o.y); c.rotate(by: f.roll); c.fillEllipse(in: CGRect(x: -b.width * 0.55, y: -b.width * 0.17, width: b.width * 1.1, height: b.width * 0.34)); c.restoreGState()
            }
        }
    }
    static func wrinkles(_ f: FaceGeometry, in area: CGRect) -> CIImage {
        raster(in: area, feather: f.faceWidth * 0.025) { c in
            let w = f.faceWidth
            func blob(_ p: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ turn: CGFloat = 0) {
                c.saveGState(); c.translateBy(x: p.x, y: p.y); c.rotate(by: f.roll + turn); c.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)); c.restoreGState()
            }
            blob(f.eyeMid + f.up * (w * 0.4), w * 0.34, w * 0.12)                                  // forehead
            for s in [-1.0, 1.0] as [CGFloat] {
                blob(f.eyeMid + f.right * (s * f.eyeSpan * 0.92), w * 0.07, w * 0.08)              // crow's feet
                blob(f.mouth + f.right * (s * w * 0.21) + f.up * (w * 0.1), w * 0.05, w * 0.14, s * 0.35)   // smile lines
            }
        }
    }
}
