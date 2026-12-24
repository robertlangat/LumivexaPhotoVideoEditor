import UIKit
import CoreImage

/// A template is a ready-made `CanvasDocument`. Add one by adding an entry to `templates.json`; no code changes.
struct Template: Codable, Identifiable, Equatable { let id: String; let name: String; let category: String; let document: CanvasDocument
    var isWide: Bool { document.width > document.height } }

final class TemplateLibrary: @unchecked Sendable {
    static let shared = TemplateLibrary()
    let all: [Template]; let categories: [String]
    init(bundle: Bundle = .main) {
        all = bundle.json([Template].self, "templates") ?? []
        var seen = Set<String>(); categories = all.map(\.category).filter { seen.insert($0).inserted }
    }
    subscript(_ id: String) -> Template? { all.first { $0.id == id } }
    func templates(in c: String) -> [Template] { all.filter { $0.category == c } }
    static func render(_ t: Template, longSide: CGFloat) -> UIImage? { RenderContext.uiImage(CanvasRenderer.render(t.document, longSide: longSide, media: MediaStore(folder: Files.temporary))) }
}
