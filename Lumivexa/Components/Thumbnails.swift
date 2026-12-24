import SwiftUI
import CoreImage

/// Small rendered pictures, cached in memory and dropped under memory pressure.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()
    private let queue = DispatchQueue(label: "thumbnails", qos: .userInitiated, attributes: .concurrent)
    private let gate = DispatchSemaphore(value: 3)
    init() { cache.countLimit = 500; cache.totalCostLimit = 60_000_000 }
    subscript(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func image(_ key: String, _ make: @escaping @Sendable () -> UIImage?) async -> UIImage? {
        if let hit = self[key] { return hit }
        return await withCheckedContinuation { done in
            queue.async { [self] in
                gate.wait(); defer { gate.signal() }
                if let hit = self[key] { done.resume(returning: hit); return }
                let img = autoreleasepool { make() }
                if let img { cache.setObject(img, forKey: key as NSString, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4)) }
                done.resume(returning: img)
            }
        }
    }
    func removeAll() { cache.removeAllObjects() }
}

struct AsyncThumb: View {
    let key: String; let make: @Sendable () -> UIImage?
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image = image ?? ThumbnailCache.shared[key] { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
            else { Rectangle().fill(LinearGradient(colors: [Theme.purple.opacity(0.12), Theme.pink.opacity(0.12)], startPoint: .top, endPoint: .bottom)) }
        }
        .task(id: key) { let i = await ThumbnailCache.shared.image(key, make); withAnimation(.easeOut(duration: 0.2)) { image = i } }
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
