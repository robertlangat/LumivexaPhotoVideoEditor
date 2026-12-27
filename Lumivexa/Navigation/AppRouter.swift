import SwiftUI
import PhotosUI
import CoreImage

enum AppTab: String, CaseIterable { case home, templates, projects, settings
    var title: LocalizedStringKey { switch self { case .home: "Home"; case .templates: "Templates"; case .projects: "Projects"; case .settings: "Settings" } }
    var symbol: String { switch self { case .home: "house"; case .templates: "square.grid.2x2"; case .projects: "folder"; case .settings: "gearshape" } } }

/// Decides what is on screen. Every home button goes through here.
@MainActor @Observable
final class AppRouter {
    enum Cover: Identifiable { case camera(beauty: Bool), photo(UUID, PhotoTool?), video(UUID), canvas(UUID), videoCompressor, photoCompressor
        var id: String { switch self { case .camera(let b): "camera\(b)"; case .photo(let i, _): "p\(i)"; case .video(let i): "v\(i)"; case .canvas(let i): "c\(i)"; case .videoCompressor: "vc"; case .photoCompressor: "pc" } } }
    let projects: ProjectService
    var tab = AppTab.home
    var cover: Cover?
    @ObservationIgnored private var next: Cover?
    var picking = false; @ObservationIgnored var pickTool: PhotoTool?
    var error: AppError?; var loading = false
    var templateCategory: String?
    var filterFocus: String?

    init(projects: ProjectService) { self.projects = projects }

    func show(_ c: Cover) { if cover != nil { next = c; cover = nil } else { cover = c } }
    func coverDismissed() { if let n = next { next = nil; cover = n } }

    /// Choose a photo, then open the editor on a given tool.
    func pickPhoto(for tool: PhotoTool?) {
        if AppInfo.Launch.isTesting, let u = Bundle.main.url(forResource: "sample_portrait", withExtension: "jpg"), let d = try? Data(contentsOf: u) { try? editPhoto(d, tool: tool); return }
        pickTool = tool; picking = true
    }
    func open(_ item: PhotosPickerItem, before: @escaping () -> Void = {}) {
        loading = true
        Task {
            do {
                if item.isVideo { guard let m = try await item.loadTransferable(type: PickedMovie.self) else { throw AppError.unreadableMedia }; before(); editVideo([m.url]) }
                else { guard let d = try await item.loadTransferable(type: Data.self) else { throw AppError.unreadableMedia }; before(); try editPhoto(d, tool: pickTool) }
            } catch { self.error = error.asAppError }
            loading = false
        }
    }
    func editPhoto(_ data: Data, tool: PhotoTool?, filter: String? = nil) throws {
        guard let probe = CIImage(data: data), probe.extent.width > 0 else { throw AppError.unreadableMedia }
        let p = try projects.create(.photo); try projects.media(p.id).write(data, as: PhotoEditorModel.sourceFile)
        if let f = filter ?? filterFocus { var s = EditState(); s.filterID = f; projects.save(s, for: p.id); filterFocus = nil }
        show(.photo(p.id, tool))
    }
    func editVideo(_ urls: [URL]) {
        loading = true
        Task {
            do {
                let p = try projects.create(.video), m = projects.media(p.id); var s = VideoProject()
                for u in urls { let f = try m.importFile(u, prefix: "clip"); try? FileManager.default.removeItem(at: u); s.clips.append(try await VideoTools.clip(f, media: m)) }
                projects.save(s, for: p.id); show(.video(p.id))
            } catch { self.error = error.asAppError }
            loading = false
        }
    }
    func newVideo() {
        if AppInfo.Launch.isTesting { newSampleVideo(); return }
        do { show(.video(try projects.create(.video).id)) } catch { self.error = error.asAppError }
    }
    /// Test runs can't drive the system photo picker, so they start from the bundled scenes.
    private func newSampleVideo() {
        loading = true
        Task { do { var urls: [URL] = []; for n in ["ocean", "sunset"] { if let i = Samples.image(n) { let u = Files.temp("mp4"); try await VideoTools.still(i.fitted(longSide: 640), seconds: 2, to: u); urls.append(u) } }; editVideo(urls) } catch { self.error = error.asAppError; loading = false } }
    }
    func newCollage() { do { let p = try projects.create(.collage); var d = CanvasDocument(); d.collage = CollageSettings(); CanvasEditorModel.relayout(&d); projects.save(d, for: p.id); show(.canvas(p.id)) } catch { self.error = error.asAppError } }
    func use(_ t: Template) { do { let p = try projects.create(.template, name: t.name); projects.save(t.document, for: p.id); MetaEvents.shared.log(.usedTemplate); show(.canvas(p.id)) } catch { self.error = error.asAppError } }
    func open(_ p: ProjectRecord) { switch p.kind { case .photo: show(.photo(p.id, nil)); case .video: show(.video(p.id)); case .collage, .template: show(.canvas(p.id)) } }
    func tryFilter(_ id: String) { filterFocus = id; pickPhoto(for: .filters) }
}
