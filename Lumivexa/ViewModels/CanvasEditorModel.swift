import SwiftUI
import CoreImage

@MainActor @Observable
final class CanvasEditorModel {
    let project: ProjectRecord
    @ObservationIgnored let media: MediaStore
    @ObservationIgnored private let service: ProjectService
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    private(set) var history: History<CanvasDocument>
    var doc: CanvasDocument
    var selection: UUID?
    var error: AppError?; var busy: String?

    init(project: ProjectRecord, service: ProjectService) {
        self.project = project; self.service = service; media = service.media(project.id)
        let d = service.load(CanvasDocument.self, project.id) ?? CanvasDocument(); doc = d; history = History(d)
    }
    var isGrid: Bool { doc.collage.map { !$0.freestyle } ?? false }
    var isCollage: Bool { doc.collage != nil }
    var hasVideo: Bool { doc.elements.contains { $0.isVideo && !$0.hidden } }
    var selected: CanvasElement? { doc.elements.first { $0.id == selection } }

    func commit() { guard doc != history.current else { return }; history.commit(doc); scheduleSave() }
    func edit(_ f: (inout CanvasDocument) -> Void) { var d = doc; f(&d); doc = d; commit() }
    func editSelected(_ f: (inout CanvasElement) -> Void) { guard let i = doc.elements.firstIndex(where: { $0.id == selection }) else { return }; f(&doc.elements[i]) }
    func undo() { history.undo(); doc = history.current; tidy() }
    func redo() { history.redo(); doc = history.current; tidy() }
    private func tidy() { if selected == nil { selection = nil }; scheduleSave(); Haptics.tap() }
    private func scheduleSave() { saveTask?.cancel(); saveTask = Task { [weak self] in try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { await self?.saveNow() } } }
    func saveNow() async {
        saveTask?.cancel(); let d = history.current, m = media
        let thumb = await Task.detached { RenderContext.cgImage(CanvasRenderer.render(d, longSide: 480, media: m)) }.value
        service.save(d, for: project.id, thumbnail: thumb)
    }

    func add(_ e: CanvasElement) { edit { $0.elements.append(e) }; selection = e.id }
    /// Fills empty slots first, then adds cells.
    func addPhotos(_ files: [String]) {
        edit { d in
            var left = files[...]
            for i in d.elements.indices where d.elements[i].kind == .photo && d.elements[i].file == nil { guard let f = left.popFirst() else { break }; d.elements[i].file = f }
            for f in left { guard d.photoSlots.count < 20 else { break }; var e = CanvasElement(kind: .photo); e.file = f; d.elements.insert(e, at: d.photoSlots.count) }
            if let c = d.collage { if c.freestyle { CollageLibrary.scatter(&d) } else { Self.relayout(&d) } }
        }
    }
    func replace(_ id: UUID, with file: String, isVideo: Bool) { edit { d in if let i = d.elements.firstIndex(where: { $0.id == id }) { d.elements[i].file = file; d.elements[i].isVideo = isVideo; d.elements[i].zoom = 1; d.elements[i].panX = 0; d.elements[i].panY = 0 } } }
    func removeSelected() {
        guard let e = selected else { return }; selection = nil
        edit { d in
            d.elements.removeAll { $0.id == e.id }
            if e.kind == .photo, let c = d.collage, !c.freestyle, d.photoSlots.count >= 2 { Self.relayout(&d) }
        }
    }
    static func relayout(_ d: inout CanvasDocument) {
        let n = max(2, d.photoSlots.count); let keep = CollageLibrary[d.collage?.layoutID]
        if let l = keep?.count == n ? keep : CollageLibrary.layouts(for: n).first { CollageLibrary.apply(l, to: &d) }
    }
    func swap(_ a: UUID, _ b: UUID) {
        edit { d in
            guard let i = d.elements.firstIndex(where: { $0.id == a }), let j = d.elements.firstIndex(where: { $0.id == b }) else { return }
            let x = d.elements[i], y = d.elements[j]
            func take(_ t: inout CanvasElement, _ s: CanvasElement) { t.file = s.file; t.isVideo = s.isVideo; t.sample = s.sample; t.filterID = s.filterID; t.zoom = s.zoom; t.panX = s.panX; t.panY = s.panY; t.flipped = s.flipped }
            take(&d.elements[i], y); take(&d.elements[j], x)
        }
        selection = b; Haptics.firm()
    }
    func resize(width: Double, height: Double) { edit { d in d.width = width; d.height = height; if d.collage?.freestyle == false { Self.relayout(&d) }; for i in d.elements.indices where d.elements[i].kind == .text { d.elements[i].h = TextRenderer.unitHeight(d.elements[i], canvas: d.size) } } }

    /// Up to 4096 px on the long side: sharper than the design size, safe in memory.
    func fullResolution() async throws -> CIImage {
        let d = history.current, m = media
        return try await Task.detached(priority: .userInitiated) {
            for e in d.elements where e.file != nil && m.image(e.file) == nil { throw AppError.missingMedia }
            let img = CanvasRenderer.render(d, longSide: max(4096, max(d.width, d.height)), media: m)
            guard let cg = RenderContext.cgImage(img) else { throw AppError.insufficientStorage }   // text layers are bitmaps; bake once
            return CIImage(cgImage: cg)
        }.value
    }
}
