import SwiftUI
import CoreImage

/// Small rendered pictures, cached in memory and dropped under memory pressure.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()
    /// A fixed number of workers. Core Image needs free threads of its own, so waiting jobs must not hold any.
    private let queue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInitiated; return q }()
    private final class Flag: @unchecked Sendable { private let lock = NSLock(); private var off = false; var cancelled: Bool { lock.withLock { off } }; func cancel() { lock.withLock { off = true } } }
    init() { cache.countLimit = 500; cache.totalCostLimit = 60_000_000 }
    subscript(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func image(_ key: String, _ make: @escaping @Sendable () -> UIImage?) async -> UIImage? {
        if let hit = self[key] { return hit }
        let flag = Flag()   // scrolled away before its turn: skip the work
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                queue.addOperation { [self] in
                    if flag.cancelled { done.resume(returning: nil); return }
                    if let hit = self[key] { done.resume(returning: hit); return }
                    let file = Self.diskURL(key)
                    if let file, let d = try? Data(contentsOf: file), let hit = UIImage(data: d) { store(hit, key); done.resume(returning: hit); return }
                    let img = autoreleasepool { make() }
                    if let img { store(img, key) }
                    if let file, let d = img?.jpegData(compressionQuality: 0.85) { try? d.write(to: file) }
                    done.resume(returning: img)
                }
            }
        } onCancel: { flag.cancel() }
    }
    private func store(_ i: UIImage, _ key: String) { cache.setObject(i, forKey: key as NSString, cost: Int(i.size.width * i.size.height * i.scale * i.scale * 4)) }
    func removeAll() { cache.removeAllObjects(); if let f = Self.folder { try? FileManager.default.removeItem(at: f) } }

    /// Previews of bundled content never change within a build, so they are drawn once and kept in Caches.
    private static var folder: URL? { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Previews-\(AppInfo.version)-\(AppInfo.build)") }
    private static func diskURL(_ key: String) -> URL? {
        let fixed = ["t-", "he-", "ob-", "hero", "bg-"].contains { key.hasPrefix($0) } || Samples.names.contains { key.hasPrefix("f-") && key.hasSuffix("-" + $0) }
        guard fixed, let folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); return folder.appendingPathComponent(key + ".jpg")
    }
}

struct AsyncThumb: View {
    let key: String; let make: @Sendable () -> UIImage?
    @State private var image: UIImage?
    @State private var job: Task<Void, Never>?
    var body: some View {
        // The picture is an overlay, so a cropped image can never cover – or catch taps meant for – its neighbours.
        Color.clear.overlay {
            if let image = image ?? ThumbnailCache.shared[key] { Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false).transition(.opacity) }
            else { LinearGradient(colors: [Theme.purple.opacity(0.12), Theme.pink.opacity(0.12)], startPoint: .top, endPoint: .bottom) }
        }
        .clipped().contentShape(Rectangle())
        // Not `.task`: lazy grids can cancel it during their first layout pass and never start it again.
        .onAppear { if image == nil { load() } }.onDisappear { job?.cancel(); job = nil }.onChange(of: key) { load() }
    }
}

private extension AsyncThumb {
    func load() {
        job?.cancel(); let key = key, make = make
        job = Task { let i = await ThumbnailCache.shared.image(key, make); guard !Task.isCancelled else { return }; withAnimation(.easeOut(duration: 0.2)) { image = i } }
    }
}

enum Samples {
    static let names = ["sunset", "coffee", "portrait", "ocean", "bloom", "city", "cat", "snow"]
    static func image(_ name: String) -> CIImage? { Bundle.main.url(forResource: "sample_" + name, withExtension: "jpg").flatMap { CIImage(contentsOf: $0) } }
    /// A picture that suits the look being shown.
    static func forCategory(_ c: String) -> String {
        switch c {
        case "Food": "coffee"; case "Selfie", "Portrait", "Luxury": "portrait"; case "Winter", "Cool": "snow"; case "Summer", "Travel": "ocean"
        case "Night", "Cinematic", "Moody": "city"; case "Natural", "Aesthetic", "Retro": "bloom"; case "Black and White", "Vintage", "Film": "cat"; default: "sunset"
        }
    }
}

struct FilterThumb: View {
    let filter: FilterRecipe; var source: CIImage?; var sourceKey = ""
    var body: some View {
        let sample = Samples.forCategory(filter.category), src = source, f = filter
        AsyncThumb(key: "f-\(f.id)-\(src == nil ? sample : sourceKey)") {
            guard let base = (src ?? Samples.image(sample))?.fitted(longSide: 260) else { return nil }
            return RenderContext.uiImage(FilterLibrary.shared.apply(f.id, intensity: 1, to: base))
        }
    }
}

struct StickerThumb: View { let id: String
    var body: some View { let i = id; AsyncImageFree(key: "s-\(i)") { StickerLibrary.image(i)?.preparingThumbnail(of: CGSize(width: 180, height: 180)) } }
}
/// Like AsyncThumb, but fits instead of filling and shows no placeholder.
struct AsyncImageFree: View {
    let key: String; let make: @Sendable () -> UIImage?
    @State private var image: UIImage?
    var body: some View { ZStack { if let i = image ?? ThumbnailCache.shared[key] { Image(uiImage: i).resizable().scaledToFit() } else { Color.clear } }.task(id: key) { image = await ThumbnailCache.shared.image(key, make) } }
}
