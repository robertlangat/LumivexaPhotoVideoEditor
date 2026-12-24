import SwiftUI
import CoreImage

enum PhotoTool: String, CaseIterable, Identifiable {
    case ai, adjust, filters, effects, beauty, makeup, crop, background, retouch, brush, text, stickers, curves, colour, frame, overlay
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ai: String(localized: "Enhance"); case .adjust: String(localized: "Adjust"); case .filters: String(localized: "Filters"); case .effects: String(localized: "Effects")
        case .beauty: String(localized: "Beauty"); case .makeup: String(localized: "Makeup"); case .crop: String(localized: "Crop"); case .background: String(localized: "Background")
        case .retouch: String(localized: "Retouch"); case .brush: String(localized: "Brush"); case .text: String(localized: "Text"); case .stickers: String(localized: "Stickers")
        case .curves: String(localized: "Curves"); case .colour: String(localized: "Colour"); case .frame: String(localized: "Frame"); case .overlay: String(localized: "Overlay")
        }
    }
    var symbol: String {
        switch self {
        case .ai: "wand.and.stars"; case .adjust: "slider.horizontal.3"; case .filters: "camera.filters"; case .effects: "sparkles"; case .beauty: "face.smiling"; case .makeup: "mouth"
        case .crop: "crop.rotate"; case .background: "person.and.background.dotted"; case .retouch: "bandage"; case .brush: "paintbrush.pointed"; case .text: "textformat"; case .stickers: "face.dashed"
        case .curves: "point.topleft.down.to.point.bottomright.curvepath"; case .colour: "paintpalette"; case .frame: "square.dashed"; case .overlay: "square.3.layers.3d"
        }
    }
}

/// Renders previews off the main thread and drops frames that are already out of date.
@MainActor final class PreviewPipeline {
    private var running = false
    private var pending: (@Sendable () -> CGImage?, @MainActor (CGImage) -> Void)?
    func submit(_ work: @escaping @Sendable () -> CGImage?, done: @escaping @MainActor (CGImage) -> Void) { pending = (work, done); if !running { next() } }
    private func next() {
        guard let (work, done) = pending else { running = false; return }
        pending = nil; running = true
        Task { let img = await Task.detached(priority: .userInitiated) { autoreleasepool { work() } }.value; if let img { done(img) }; self.next() }
    }
}

@MainActor @Observable
final class PhotoEditorModel {
    static let sourceFile = "source.img"
    let project: ProjectRecord
    @ObservationIgnored let media: MediaStore
    @ObservationIgnored private let service: ProjectService
    @ObservationIgnored private let pipeline = PreviewPipeline()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var job: Task<Void, Never>?

    private(set) var history: History<EditState>
    var state: EditState { didSet { if state != oldValue { refresh() } } }
    var tool: PhotoTool?
    { didSet { if (oldValue == .crop) != (tool == .crop) { refresh() } } }
    private(set) var preview: CGImage?
    private(set) var before: CGImage?
    private(set) var proxy: CIImage?
    private(set) var inputs: RenderInputs
    private(set) var facesReady = false
    var busy: String?
    var progress: Double?
    var error: AppError?
    var selection: UUID?
    private var maskKey = ""

    init(project: ProjectRecord, service: ProjectService, tool: PhotoTool? = nil) {
        self.project = project; self.service = service; self.tool = tool
        media = service.media(project.id); inputs = RenderInputs(media: media)
        let saved = service.load(EditState.self, project.id) ?? EditState()
        state = saved; history = History(saved)
    }

    var sourceSize: CGSize { proxy?.extent.size ?? CGSize(width: 3, height: 4) }
    var outputSize: CGSize { preview.map { CGSize(width: $0.width, height: $0.height) } ?? sourceSize }
    var transform: GeometryTransform { GeometryTransform(state.geometry, source: sourceSize) }

    func load() async {
        guard proxy == nil else { return }
        await reloadBase()
        guard proxy != nil else { error = .missingMedia; return }
        if state.needsMask { await ensureMask() }
        saveNow()
    }

    private func reloadBase() async {
        let media = media, file = state.baseFile ?? Self.sourceFile
        let picture = await Task.detached(priority: .userInitiated) { () -> (CIImage, CGImage)? in
            // Decode once into a plain bitmap; sliders then never touch the original file.
            guard let full = media.image(file), let cg = RenderContext.cgImage(full.fitted(longSide: 1600)) else { return nil }
            return (CIImage(cgImage: cg), cg)
        }.value
        guard let (small, cg) = picture else { return }
        proxy = small; before = cg; if preview == nil, state == EditState() { preview = cg }
        refresh()
        // The picture is on screen; measuring it can follow.
        analysis = Task { [weak self] in
            let stats = await Task.detached(priority: .userInitiated) { ImageStats(small) }.value
            guard let self, self.proxy === small else { return }
            self.inputs.stats = stats; if self.state[.whiteBalance] > 0 { self.refresh() }
            let faces = await Task.detached(priority: .userInitiated) { FaceDetector.detect(in: small) }.value
            guard self.proxy === small else { return }
            self.inputs.faces = faces; self.facesReady = true; if self.state.needsFaces { self.refresh() }
        }
    }
    @ObservationIgnored private var analysis: Task<Void, Never>?

    /// While cropping, the frame shows the whole straightened picture so the crop box can move freely.
    private var displayState: EditState {
        var s = state; if tool == .crop { s.geometry.crop = .full; s.frame = .init() }
        s.resizeLongSide = nil; s.elements = s.elements.filter { $0.faceAnchor != nil }; return s
    }
    func refresh() {
        guard let proxy else { return }
        let s = displayState, i = inputs
        pipeline.submit({ RenderContext.cgImage(PhotoRenderer.render(proxy, s, i)) }) { [weak self] in self?.preview = $0 }
        // The original with the same crop, for before/after.
        var bare = EditState(); bare.geometry = s.geometry; bare.frame = s.frame
        beforePipeline.submit({ RenderContext.cgImage(PhotoRenderer.render(proxy, bare, i)) }) { [weak self] in self?.before = $0 }
    }
    @ObservationIgnored private let beforePipeline = PreviewPipeline()

    // MARK: History
    func commit() {
        guard state != history.current else { return }
        history.commit(state); scheduleSave()
    }
    func edit(_ change: (inout EditState) -> Void) { var s = state; change(&s); state = s; commit() }
    func undo() { step { $0.undo() } }
    func redo() { step { $0.redo() } }
    private func step(_ move: (inout History<EditState>) -> Void) {
        let base = state.baseFile; move(&history); state = history.current; if let s = selection, !state.elements.contains(where: { $0.id == s }) { selection = nil }
        scheduleSave(); Haptics.tap()
        Task { if base != state.baseFile { await reloadBase() }; if state.needsMask { await ensureMask() } }
    }
    func resetAll() { let base = state.baseFile; edit { $0 = EditState() }; selection = nil; if base != nil { Task { await reloadBase() } } }

    private func scheduleSave() { saveTask?.cancel(); saveTask = Task { [weak self] in try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { self?.saveNow() } } }
    /// The recipe is written at once; its thumbnail follows when it has been drawn off the main thread.
    func saveNow() {
        saveTask?.cancel(); let s = history.current, id = project.id, i = inputs; service.save(s, for: id)
        guard let proxy else { return }
        Task { [service] in
            let thumb = await Task.detached(priority: .utility) { RenderContext.cgImage(PhotoRenderer.render(proxy.fitted(longSide: 480), s, i)) }.value
            if let thumb { service.saveThumbnail(thumb, for: id) }
        }
    }

    // MARK: Work that takes a moment
    func run(_ title: String, tracksProgress: Bool = false, _ work: @escaping @MainActor () async throws -> Void) {
        job?.cancel(); busy = title; progress = tracksProgress ? 0 : nil
        job = Task { do { try await work() } catch { if let e = error.asAppError { self.error = e; Haptics.error() } }; busy = nil; progress = nil }
    }
    func cancel() { job?.cancel(); busy = nil; progress = nil }

    func ensureMask() async {
        guard let proxy else { return }
        let any = state.background.anySubject, key = "\(any)-\(state.baseFile ?? "")"
        guard key != maskKey || inputs.mask == nil else { return }
        let i = RetouchEngine.apply(state.retouch, to: proxy, media: media)
        do {
            let m = try await Task.detached(priority: .userInitiated) { () -> CIImage in
                let m = try Segmentation.mask(for: i, anySubject: any)
                guard let cg = RenderContext.cgImage(m) else { throw AppError.noSubject }   // bake: Vision buffers are recycled
                return CIImage(cgImage: cg)
            }.value
            inputs.mask = m; maskKey = key; refresh()
        } catch { inputs.mask = nil; maskKey = ""; self.error = .noSubject; var s = state; s.background.mode = .original; state = s; commit() }
    }
    func setBackground(_ mode: BackgroundMode, _ change: @escaping (inout BackgroundState) -> Void = { _ in }) {
        if mode == .original { edit { $0.background.mode = .original }; return }
        run(String(localized: "Finding the subject…")) { [self] in
            var s = state; s.background.mode = mode; change(&s.background); state = s
            await ensureMask(); commit()
        }
    }

    func addRetouch(_ op: RetouchOp) {
        if op.kind == .clone { edit { $0.retouch.append(op) }; return }
        run(op.kind == .remove ? String(localized: "Removing…") : String(localized: "Healing…")) { [self] in
            let media = media, file = state.baseFile ?? Self.sourceFile, earlier = state.retouch
            let done = try await Task.detached(priority: .userInitiated) { () -> RetouchOp in
                guard let full = media.image(file) else { throw AppError.missingMedia }
                return try RetouchEngine.makePatch(op, on: RetouchEngine.apply(earlier, to: full, media: media), media: media)
            }.value
            try Task.checkCancellation(); edit { $0.retouch.append(done) }; Haptics.success()
        }
    }

    func autoEnhance() {
        guard let proxy else { return }
        run(String(localized: "Reading light and colour…")) { [self] in
            await analysis?.value; let faces = inputs.faces
            let (auto, beauty) = await Task.detached { (ImageStats(proxy).automaticAdjustments(), BeautyEngine.automatic(for: proxy, faces: faces)) }.value
            edit { s in auto.forEach { s[$0] = $1 }; if !faces.isEmpty, s.beauty.isEmpty { s.beauty = beauty } }; Haptics.success()
        }
    }
    func autoColour() {
        guard let proxy else { return }
        run(String(localized: "Reading light and colour…")) { [self] in
            let a = await Task.detached { ImageStats(proxy).automaticAdjustments() }.value
            edit { s in for k in [AdjustmentKind.whiteBalance, .vibrance] { s[k] = a[k] ?? 0 } }; Haptics.success()
        }
    }
    func autoBeauty() {
        guard let proxy else { return }
        run(String(localized: "Looking for faces…")) { [self] in
            await analysis?.value; let faces = inputs.faces; guard !faces.isEmpty else { throw AppError.noFace }
            let b = await Task.detached { BeautyEngine.automatic(for: proxy, faces: faces) }.value
            edit { $0.beauty = b }; Haptics.success()
        }
    }

    /// Super-resolution or restoration. The result becomes a new base file; the original stays in the project.
    func superResolve(scale: CGFloat) {
        run(scale > 1 ? String(localized: "Upscaling \(Int(scale))×…") : String(localized: "Restoring detail…"), tracksProgress: true) { [self] in
            guard let full = media.image(state.baseFile ?? Self.sourceFile) else { throw AppError.missingMedia }
            let out = try await Upscaler.shared.enhance(full, scale: scale) { p in Task { @MainActor [weak self] in if self?.progress != nil { self?.progress = p } } }
            let name = "ai-\(UUID().uuidString).jpg", media = media
            try await Task.detached { try media.writeJPEG(out, as: name) }.value
            try Task.checkCancellation(); edit { $0.baseFile = name }; facesReady = false; await reloadBase(); Haptics.success()
        }
    }

    func smartCrop(aspect: Double?) {
        guard let proxy else { return }
        run(String(localized: "Finding the best frame…")) { [self] in
            var g = state.geometry; g.crop = .full; let flat = g
            let r = await Task.detached { SmartCrop.suggest(for: GeometryTransform(flat, source: proxy.extent.size).apply(to: proxy), aspect: aspect) }.value
            edit { $0.geometry.crop = r }
        }
    }

    // MARK: Layers
    func add(_ e: CanvasElement) { edit { $0.elements.append(e) }; selection = e.faceAnchor == nil ? e.id : nil }
    func importPicture(_ data: Data, _ apply: @escaping (inout EditState, String) -> Void) { do { let n = try media.importImage(data); edit { apply(&$0, n) } } catch { self.error = error.asAppError } }

    // MARK: Export
    /// Full-resolution render of the committed recipe.
    func fullResolution() async throws -> CIImage {
        await analysis?.value   // never export beauty or makeup without the faces they belong to
        let s = history.current, media = media; var i = inputs
        return try await Task.detached(priority: .userInitiated) {
            guard let full = media.image(s.baseFile ?? Self.sourceFile) else { throw AppError.missingMedia }
            i.media = media
            return PhotoRenderer.render(full, s, i)
        }.value
    }
}
