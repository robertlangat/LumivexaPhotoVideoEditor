import UIKit

/// Draws styled text to a bitmap: outline, shadow, gradient, curve, plate, letter and line spacing.
enum TextRenderer {
    private static func attributes(_ s: TextStyle, size: CGFloat) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = s.align == .left ? .left : (s.align == .right ? .right : .center)
        p.lineSpacing = size * s.lineSpacing; p.lineBreakMode = .byWordWrapping
        return [.font: FontLibrary.font(s.font, size: size, bold: s.bold, italic: s.italic), .paragraphStyle: p, .kern: size * s.tracking]
    }
    static func measure(_ s: TextStyle, fontSize: CGFloat, width: CGFloat) -> CGSize {
        let r = NSAttributedString(string: s.string.isEmpty ? " " : s.string, attributes: attributes(s, size: fontSize)).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return CGSize(width: ceil(r.width), height: ceil(r.height))
    }
    /// Unit height a text element needs on `canvas`.
    static func unitHeight(_ e: CanvasElement, canvas: CGSize) -> Double {
        guard let t = e.text else { return e.h }
        let size = t.size * canvas.width, m = measure(t, fontSize: size, width: e.w * canvas.width)
        return (m.height * (1 + abs(t.curve) * 1.6) + size * 0.3) / canvas.height
    }

    /// Picture of the text box plus `padding` on every side for shadows and outlines.
    static func image(_ style: TextStyle, box: CGSize, fontSize requested: CGFloat, visible: Double = 1) -> (UIImage, CGFloat)? {
        guard box.width >= 1, box.height >= 1, !style.string.isEmpty else { return nil }
        var size = requested
        for _ in 0..<12 where measure(style, fontSize: size, width: box.width).height > box.height * 1.02 { size *= 0.92 }
        let pad = ceil(size * 0.5), full = CGSize(width: box.width + pad * 2, height: box.height + pad * 2)
        guard full.width < 9000, full.height < 9000 else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false; format.preferredRange = .standard
        let img = UIGraphicsImageRenderer(size: full, format: format).image { rc in
            let c = rc.cgContext, frame = CGRect(x: pad, y: pad, width: box.width, height: box.height)
            if let plate = style.background {
                let m = measure(style, fontSize: size, width: box.width)
                let x = style.align == .left ? frame.minX : (style.align == .right ? frame.maxX - m.width : frame.midX - m.width / 2)
                let r = CGRect(x: x, y: frame.midY - m.height / 2, width: m.width, height: m.height).insetBy(dx: -size * 0.35, dy: -size * 0.14)
                UIColor(hex: plate).setFill(); UIBezierPath(roundedRect: r, cornerRadius: size * 0.28).fill()
            }
            func paint(_ extra: [NSAttributedString.Key: Any]) {
                var a = attributes(style, size: size); extra.forEach { a[$0] = $1 }
                abs(style.curve) > 0.02 ? curved(style, a, size, frame, c, visible) : straight(style, a, size, frame, visible)
            }
            func pass(_ body: () -> Void) {
                if style.shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: size * 0.05), blur: size * 0.2 * style.shadow + 1, color: UIColor.black.withAlphaComponent(0.25 + 0.6 * style.shadow).cgColor) }
                c.beginTransparencyLayer(auxiliaryInfo: nil); body(); c.endTransparencyLayer(); c.setShadow(offset: .zero, blur: 0, color: nil)
            }
            pass {
                if style.outlineWidth > 0 {
                    c.setLineJoin(.round)
                    paint([.strokeWidth: style.outlineWidth * 22, .strokeColor: UIColor(hex: style.outlineColour), .foregroundColor: UIColor(hex: style.outlineColour)])
                }
                if style.colours.count > 1 {
                    c.beginTransparencyLayer(auxiliaryInfo: nil)
                    paint([.foregroundColor: UIColor.black]); c.setBlendMode(.sourceIn)
                    if let g = CGGradient(colorsSpace: RenderContext.sRGB, colors: style.colours.map { UIColor(hex: $0).cgColor } as CFArray, locations: nil) {
                        c.drawLinearGradient(g, start: CGPoint(x: frame.minX, y: frame.minY), end: CGPoint(x: frame.maxX, y: frame.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    }
                    c.setBlendMode(.normal); c.endTransparencyLayer()
                } else { paint([.foregroundColor: UIColor(hex: style.colours.first ?? "FFFFFF")]) }
            }
        }
        return (img, pad)
    }

    private static func straight(_ s: TextStyle, _ a: [NSAttributedString.Key: Any], _ size: CGFloat, _ frame: CGRect, _ visible: Double) {
        let text = NSMutableAttributedString(string: s.string, attributes: a)
        if visible < 1 {
            // Hide the rest but keep it in the layout, so lines don't jump while typing.
            let n = (s.string as NSString).length, shown = Int(Double(n) * visible)
            text.addAttributes([.foregroundColor: UIColor.clear, .strokeColor: UIColor.clear], range: NSRange(location: shown, length: n - shown))
        }
        let h = measure(s, fontSize: size, width: frame.width).height
        text.draw(with: CGRect(x: frame.minX, y: frame.midY - h / 2, width: frame.width, height: h + size), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }

    private static func curved(_ s: TextStyle, _ a: [NSAttributedString.Key: Any], _ size: CGFloat, _ frame: CGRect, _ c: CGContext, _ visible: Double) {
        let chars = Array(s.string.replacingOccurrences(of: "\n", with: " ")).map(String.init)
        let widths = chars.map { NSAttributedString(string: $0, attributes: a).size().width }, total = max(widths.reduce(0, +), 1)
        let shrink = min(1, frame.width * 0.98 / total), bend = CGFloat(s.curve)
        let angle = abs(bend) * .pi * 1.1, radius = total * shrink / angle, sign: CGFloat = bend > 0 ? 1 : -1
        let sag = radius * (1 - cos(angle / 2)), centre = CGPoint(x: frame.midX, y: frame.midY + sign * (radius - sag / 2))
        var x: CGFloat = 0
        for (i, ch) in chars.enumerated() {
            guard Double(i) < Double(chars.count) * visible else { break }
            let mid = (x + widths[i] / 2) * shrink; x += widths[i]
            let t = mid / radius - angle / 2
            c.saveGState(); c.translateBy(x: centre.x + radius * sin(t), y: centre.y - sign * radius * cos(t)); c.rotate(by: sign * t); c.scaleBy(x: shrink, y: shrink)
            let str = NSAttributedString(string: ch, attributes: a), sz = str.size(); str.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2)); c.restoreGState()
        }
    }
}
