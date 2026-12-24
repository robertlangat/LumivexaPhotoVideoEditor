import SwiftUI

/// Central design tokens. Views never hard-code brand colours, radii or spacing.
enum Theme {
    static let purple = Color(hex: "8B5CF6")
    static let pink = Color(hex: "EC4899")
    static let cyan = Color(hex: "06B6D4")
    static let ink = Color(hex: "101018")
    static let mist = Color(hex: "F8F9FC")

    static let brand = LinearGradient(colors: [purple, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let aurora = LinearGradient(colors: [cyan, purple, pink], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let background = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "101018") : UIColor(hex: "F8F9FC") })
    static let card = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "1C1C28") : .white })
    static let hairline = Color.primary.opacity(0.08)

    enum Radius { static let card: CGFloat = 20; static let control: CGFloat = 14; static let small: CGFloat = 10 }
    enum Space { static let s: CGFloat = 8; static let m: CGFloat = 16; static let l: CGFloat = 24 }

    static func title(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.82)
}

extension UIColor {
    convenience init(hex: String) {
        var value: UInt64 = 0
        let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        Scanner(string: clean).scanHexInt64(&value)
        let hasAlpha = clean.count == 8
        let shift = hasAlpha ? 8 : 0
        self.init(red: CGFloat((value >> (16 + shift)) & 0xFF) / 255,
                  green: CGFloat((value >> (8 + shift)) & 0xFF) / 255,
                  blue: CGFloat((value >> shift) & 0xFF) / 255,
                  alpha: hasAlpha ? CGFloat(value & 0xFF) / 255 : 1)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        let rgb = String(format: "%02X%02X%02X", c(r), c(g), c(b))
        return a < 0.999 ? rgb + String(format: "%02X", c(a)) : rgb
    }
}

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }
    var hexString: String { UIColor(self).hexString }
}
