import CoreImage
import UIKit

enum MakeupTool: String, CaseIterable, Codable, Identifiable {
    case foundation, contour, blush, highlight, eyeshadow, eyeliner, lashes, brows, iris, lipstick, gloss, glow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .foundation: String(localized: "Foundation"); case .contour: String(localized: "Contour"); case .blush: String(localized: "Blush")
        case .highlight: String(localized: "Highlight"); case .eyeshadow: String(localized: "Eyeshadow"); case .eyeliner: String(localized: "Eyeliner")
        case .lashes: String(localized: "Eyelashes"); case .brows: String(localized: "Eyebrows"); case .iris: String(localized: "Eye Colour")
        case .lipstick: String(localized: "Lipstick"); case .gloss: String(localized: "Lip Gloss"); case .glow: String(localized: "Skin Glow")
        }
    }
    var symbol: String {
        switch self {
        case .foundation: "circle.lefthalf.filled"; case .contour: "theatermask.and.paintbrush"; case .blush: "circle.dotted"; case .highlight: "sparkle"
        case .eyeshadow: "eye.fill"; case .eyeliner: "pencil.line"; case .lashes: "eye"; case .brows: "eyebrow"; case .iris: "circle.circle"
        case .lipstick: "mouth.fill"; case .gloss: "mouth"; case .glow: "sun.max"
        }
    }
    var palette: [String] {
        switch self {
        case .foundation: ["F3D3BC", "E8BE9E", "D3A07C", "B98058", "95603E", "744528", "553120", "3B2218"]
        case .contour: ["8A5A3C", "6E4630", "5A3826", "452A1D", "9A6B52"]
        case .blush: ["F28CA0", "E8637E", "F4A08A", "D9486E", "C65B4E", "B23A5C", "9C3D4F"]
        case .highlight: ["FFF1DC", "FFE2C6", "FFD9E8", "F6E3B4", "E8E4FF"]
        case .eyeshadow: ["A4685A", "C98E6B", "6B3F57", "8B5CF6", "D46A8C", "3F6B8A", "4F7A5A", "2A2433", "C9A15A"]
        case .eyeliner: ["17121A", "3A2418", "1F2A55", "3E1F4F", "14463F"]
        case .lashes: ["120D12", "2C1A12", "1A1F3D"]
        case .brows: ["2A1B14", "4A2F20", "6B4A33", "8C6B4C", "1A1413"]
        case .iris: ["4F86B8", "5E9B6E", "8A6A3A", "7C6BB8", "8D9AA6", "5B3A22", "2FA7A0"]
        case .lipstick: ["C2183F", "E0406B", "F07C93", "9E1B3C", "B5533F", "7A1F3D", "D98877", "F2577F", "5C1626", "E85D3A"]
        case .gloss: ["FFD5DE", "FFC2CC", "FFE3D3", "F9B4C8"]
        case .glow: ["FFE6C4", "FFD9CF", "F9E4F2"]
        }
    }
}

struct MakeupPreset: Identifiable {
    let id: String; let title: String; let layers: [MakeupTool: MakeupLayer]
    private static func l(_ c: String, _ i: Double, _ o: Double = 0.75) -> MakeupLayer { MakeupLayer(colour: c, opacity: o, intensity: i) }
    static let all: [MakeupPreset] = [
        .init(id: "everyday", title: String(localized: "Everyday Look"), layers: [.lipstick: l("F07C93", 0.4), .blush: l("F28CA0", 0.3), .brows: l("4A2F20", 0.3), .lashes: l("120D12", 0.4)]),
        .init(id: "wedding", title: String(localized: "Wedding Glam"), layers: [.lipstick: l("E0406B", 0.55), .gloss: l("FFD5DE", 0.5), .eyeshadow: l("C98E6B", 0.5), .eyeliner: l("17121A", 0.6), .lashes: l("120D12", 0.8), .highlight: l("FFF1DC", 0.55), .blush: l("E8637E", 0.4)]),
        .init(id: "softpink", title: String(localized: "Soft Pink"), layers: [.lipstick: l("F2577F", 0.4), .blush: l("F28CA0", 0.45), .eyeshadow: l("D46A8C", 0.35), .gloss: l("F9B4C8", 0.4)]),
        .init(id: "redcarpet", title: String(localized: "Red Carpet"), layers: [.lipstick: l("C2183F", 0.85, 0.9), .eyeliner: l("17121A", 0.8), .lashes: l("120D12", 0.85), .contour: l("6E4630", 0.45), .highlight: l("FFE2C6", 0.5), .brows: l("2A1B14", 0.45)]),
        .init(id: "natural", title: String(localized: "Natural Beauty"), layers: [.lipstick: l("D98877", 0.35), .glow: l("FFE6C4", 0.35), .brows: l("4A2F20", 0.25), .blush: l("F4A08A", 0.22)]),
        .init(id: "nightout", title: String(localized: "Night Out"), layers: [.lipstick: l("7A1F3D", 0.75, 0.85), .eyeshadow: l("2A2433", 0.65), .eyeliner: l("17121A", 0.9), .lashes: l("120D12", 0.9), .contour: l("5A3826", 0.4), .highlight: l("E8E4FF", 0.45)]),
        .init(id: "golden", title: String(localized: "Golden Glow"), layers: [.eyeshadow: l("C9A15A", 0.55), .highlight: l("F6E3B4", 0.65), .glow: l("FFE6C4", 0.5), .lipstick: l("B5533F", 0.5), .blush: l("F4A08A", 0.3)]),
        .init(id: "professional", title: String(localized: "Professional Look"), layers: [.lipstick: l("B5533F", 0.45), .brows: l("4A2F20", 0.4), .eyeliner: l("3A2418", 0.35), .lashes: l("2C1A12", 0.4), .blush: l("C65B4E", 0.2)]),
        .init(id: "classicred", title: String(localized: "Classic Red"), layers: [.lipstick: l("C2183F", 0.8, 0.9), .eyeliner: l("17121A", 0.65), .lashes: l("120D12", 0.55), .brows: l("2A1B14", 0.35)]),
        .init(id: "softelegance", title: String(localized: "Soft Elegance"), layers: [.lipstick: l("9E1B3C", 0.5), .eyeshadow: l("A4685A", 0.45), .contour: l("8A5A3C", 0.25), .highlight: l("FFF1DC", 0.35), .lashes: l("120D12", 0.5), .blush: l("E8637E", 0.25)]),
    ]
}

/// Draws pigment into landmark-shaped masks, keeping the light and shade underneath.
enum MakeupEngine {
    static func apply(_ layers: [String: MakeupLayer], faces unit: [FaceGeometry], to image: CIImage, live: Bool = false) -> CIImage {
        guard !layers.isEmpty, !unit.isEmpty else { return image }
        var out = image
        for face in unit.prefix(live ? 2 : 8).map({ $0.inPixels(image.extent) }) {
            let w = face.faceWidth, area = face.oval.bounds.insetBy(dx: -w * 0.2, dy: -w * 0.2).intersection(image.extent).integral
            guard area.width > 8, area.height > 8 else { continue }
            var f = out.cropped(to: area)
            for tool in MakeupTool.allCases {
                guard let layer = layers[tool.rawValue], layer.intensity > 0 else { continue }
                f = paint(tool, layer, face, f, area)
            }
            out = f.composited(over: out).cropped(to: image.extent)
        }
        return out
    }

    private static func paint(_ tool: MakeupTool, _ layer: MakeupLayer, _ f: FaceGeometry, _ image: CIImage, _ area: CGRect) -> CIImage {
        let w = f.faceWidth, up = f.up, rt = f.right
        let strength = CGFloat(layer.intensity * layer.opacity)
        let colour = UIColor(hex: layer.colour); var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        let vector = CIVector(x: r, y: g, z: b, w: 1)
        func lay(_ mask: CIImage, _ mode: Int, _ k: CGFloat = 1) -> CIImage { image.colourKernel(Kernels.pigment, image, mask, vector, strength * k, CGFloat(mode)) }
        let eyes = [f.leftEye, f.rightEye]
        /// Upper edge of an eye, ordered inner to outer.
        func lid(_ eye: [CGPoint]) -> [CGPoint] {
            let c = eye.centroid
            let inner = c.distance(f.eyeMid)
            let top = eye.filter { ($0 - c).dot(up) >= -eye.bounds.height * 0.12 }.sorted { $0.distance(f.eyeMid) < $1.distance(f.eyeMid) }
            return inner > 0 ? top : eye
        }
        switch tool {
        case .foundation:
            let m = FaceMask.skin(f, in: area)
            let soft = image.generalKernel(Kernels.bilateral, reach: w * 0.03 + 2, w * 0.03, 0.08)
            let tinted = soft.colourKernel(Kernels.pigment, soft, m, vector, strength * 0.5, CGFloat(0))
            return tinted.blended(over: image, mask: image.colourKernel(Kernels.skinLikelihood, image.blurred(w * 0.01), m).opacity(0.55 + strength * 0.4).composited(over: .solid("000000", area)))
        case .contour:
            let m = FaceMask.raster(in: area, feather: w * 0.045) { c in
                c.setLineWidth(w * 0.075)
                for s in [-1.0, 1.0] as [CGFloat] {
                    let ear = f.eyeMid + rt * (s * w * 0.47) - up * (w * 0.14)
                    c.move(to: ear); c.addLine(to: f.mouth + rt * (s * w * 0.27) + up * (w * 0.09)); c.strokePath()
                }
                let n = f.contour.count; c.setLineWidth(w * 0.05); c.addLines(between: Array(f.contour[(n / 4)...(n * 3 / 4)])); c.strokePath()
            }
            return lay(m, 1, 0.7)
        case .blush, .highlight, .glow:
            let m = FaceMask.raster(in: area, feather: w * (tool == .highlight ? 0.028 : 0.055)) { c in
                func blob(_ p: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ t: CGFloat = 0) { c.saveGState(); c.translateBy(x: p.x, y: p.y); c.rotate(by: f.roll + t); c.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)); c.restoreGState() }
                for s in [-1.0, 1.0] as [CGFloat] {
                    switch tool {
                    case .blush: blob(f.eyeMid.lerp(f.mouth, 0.58) + rt * (s * w * 0.27), w * 0.11, w * 0.07, s * 0.35)
                    case .highlight: blob(f.eyeMid.lerp(f.mouth, 0.34) + rt * (s * w * 0.3), w * 0.09, w * 0.025, s * 0.45)
                    default: blob(f.eyeMid.lerp(f.mouth, 0.45) + rt * (s * w * 0.24), w * 0.15, w * 0.1)
                    }
                }
                if tool != .blush {
                    if f.noseCrest.count > 1 { c.setLineWidth(w * 0.022); c.addLines(between: f.noseCrest); c.strokePath() }
                    if tool == .glow { blob(f.eyeMid + up * (w * 0.32), w * 0.24, w * 0.09) }
                }
            }
            return lay(m, tool == .blush ? 0 : 2, tool == .blush ? 0.62 : 0.5)
        case .eyeshadow:
            let m = FaceMask.raster(in: area, feather: w * 0.016) { c in
                for (eye, brow) in zip(eyes, [f.leftBrow, f.rightBrow]) {
                    let top = lid(eye); guard top.count > 1 else { continue }
                    let gap = brow.isEmpty ? w * 0.1 : max((brow.centroid - top.centroid).dot(up), w * 0.05)
                    let out = (top.last! - f.eyeMid).unit
                    let raised = top.enumerated().map { i, p in p + up * (gap * (0.42 + 0.2 * CGFloat(i) / CGFloat(top.count))) }
                    let wing = top.last! + out * (w * 0.045) + up * (gap * 0.42)
                    c.addPath(FaceMask.path(top + [wing] + raised.reversed())); c.fillPath()
                }
                c.setFillColor(gray: 0, alpha: 1); for e in eyes { c.addPath(FaceMask.path(e)); c.fillPath() }
            }
            return lay(m, 0, 0.8)
        case .eyeliner:
            let m = FaceMask.raster(in: area, feather: w * 0.003) { c in
                for eye in eyes {
                    let top = lid(eye); guard top.count > 1 else { continue }
                    let out = (top.last! - f.eyeMid).unit
                    for (i, p) in top.dropLast().enumerated() { c.setLineWidth(w * (0.007 + 0.009 * CGFloat(i) / CGFloat(top.count))); c.move(to: p); c.addLine(to: top[i + 1]); c.strokePath() }
                    c.setLineWidth(w * 0.012); c.move(to: top.last!); c.addLine(to: top.last! + out * (w * 0.04) + up * (w * 0.022)); c.strokePath()
                }
            }
            return lay(m, 1, 1.15)
        case .lashes:
            let m = FaceMask.raster(in: area, feather: w * 0.0018) { c in
                for eye in eyes {
                    let top = lid(eye); guard top.count > 1 else { continue }
                    let centre = eye.centroid
                    for i in 0..<18 {
                        let t = CGFloat(i) / 17 * CGFloat(top.count - 1), k = min(Int(t), top.count - 2), root = top[k].lerp(top[k + 1], t - CGFloat(k))
                        let dir = ((root - centre).unit + up * 0.9).unit, len = w * (0.028 + 0.026 * CGFloat(i) / 17)
                        let tip = root + dir * len + (root - f.eyeMid).unit * (len * 0.35)
                        c.setLineWidth(w * 0.0042); c.move(to: root); c.addQuadCurve(to: tip, control: root + dir * (len * 0.6)); c.strokePath()
                    }
                }
            }
            return lay(m, 1, 1.2)
        case .brows: return lay(FaceMask.polygons([f.leftBrow, f.rightBrow].map { $0.expanded(1.03) }, feather: w * 0.009, in: area), 1, 0.65)
        case .iris:
            let m = FaceMask.raster(in: area, feather: w * 0.004) { c in
                for (eye, pupil) in [(f.leftEye, f.leftPupil), (f.rightEye, f.rightPupil)] {
                    let r = eye.bounds.width * 0.21
                    c.saveGState(); c.addPath(FaceMask.path(eye)); c.clip()
                    c.fillEllipse(in: CGRect(x: pupil.x - r, y: pupil.y - r, width: r * 2, height: r * 2))
                    c.setFillColor(gray: 0, alpha: 1); c.fillEllipse(in: CGRect(x: pupil.x - r * 0.4, y: pupil.y - r * 0.4, width: r * 0.8, height: r * 0.8)); c.restoreGState()
                }
            }
            return lay(m, 0, 0.9)
        case .lipstick: return lay(FaceMask.polygons([f.outerLips], minus: [f.innerLips], feather: w * 0.006, in: area), 0, 1.1)
        case .gloss:
            let m = FaceMask.raster(in: area, feather: w * 0.008) { c in
                c.addPath(FaceMask.path(f.outerLips)); c.clip()
                let b = f.outerLips.bounds, p = f.mouth - up * (b.height * 0.24)
                c.saveGState(); c.translateBy(x: p.x, y: p.y); c.rotate(by: f.roll); c.fillEllipse(in: CGRect(x: -b.width * 0.2, y: -b.height * 0.09, width: b.width * 0.4, height: b.height * 0.18)); c.restoreGState()
            }
            return lay(m, 2, 0.95)
        }
    }
}
