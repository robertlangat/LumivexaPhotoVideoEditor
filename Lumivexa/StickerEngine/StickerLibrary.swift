import UIKit
import CoreImage

struct Sticker: Codable, Identifiable, Hashable { let id: String; let name: String; let category: String }

final class StickerLibrary: @unchecked Sendable {
    static let shared = StickerLibrary()
    let all: [Sticker]; let categories: [String]
    init(bundle: Bundle = .main) {
        all = bundle.json([Sticker].self, "stickers") ?? []
        var seen = Set<String>(); categories = all.map(\.category).filter { seen.insert($0).inserted }
    }
    func stickers(in category: String) -> [Sticker] { all.filter { $0.category == category } }
    static func url(_ id: String) -> URL? { Bundle.main.url(forResource: id, withExtension: "png") }
    static func image(_ id: String) -> UIImage? { UIImage(named: id + ".png") ?? url(id).flatMap { UIImage(contentsOfFile: $0.path) } }
}

enum FontLibrary {
    static let names = ["SF Pro", "SF Rounded", "SF Serif", "SF Mono", "Avenir Next", "Futura", "Didot", "Bodoni 72", "Baskerville", "Georgia", "Palatino", "Cochin", "Hoefler Text",
        "Times New Roman", "Optima", "Gill Sans", "Helvetica Neue", "Trebuchet MS", "Verdana", "Rockwell", "American Typewriter", "Courier New", "Menlo", "Copperplate", "DIN Condensed", "DIN Alternate",
        "Marker Felt", "Noteworthy", "Chalkduster", "Chalkboard SE", "Bradley Hand", "Snell Roundhand", "Savoye LET", "Zapfino", "Papyrus", "Party LET"]

    static func font(_ name: String, size: CGFloat, bold: Bool = false, italic: Bool = false) -> UIFont {
        var base: UIFont
        let design: [String: UIFontDescriptor.SystemDesign] = ["SF Pro": .default, "SF Rounded": .rounded, "SF Serif": .serif, "SF Mono": .monospaced]
        if let d = design[name] {
            let sys = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
            base = UIFont(descriptor: sys.fontDescriptor.withDesign(d) ?? sys.fontDescriptor, size: size)
        } else {
            // Regular face of the family, not whichever happens to be listed first.
            let faces = UIFont.fontNames(forFamilyName: name)
            let face = faces.first { f in !["Bold", "Italic", "Oblique", "Heavy", "Light", "Black", "Medium", "Ultra", "Demi", "Semi", "Condensed", "Thin"].contains { f.contains($0) } } ?? faces.first
            base = face.flatMap { UIFont(name: $0, size: size) } ?? .systemFont(ofSize: size)
        }
        var traits = base.fontDescriptor.symbolicTraits
        if bold { traits.insert(.traitBold) }; if italic { traits.insert(.traitItalic) }
        if let d = base.fontDescriptor.withSymbolicTraits(traits) { return UIFont(descriptor: d, size: size) }
        return base
    }
}
