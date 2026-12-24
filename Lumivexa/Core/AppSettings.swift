import SwiftUI
import Observation

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: LocalizedStringKey { switch self { case .system: "System"; case .light: "Light"; case .dark: "Dark" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

/// User preferences, persisted in UserDefaults.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    @ObservationIgnored private let store: UserDefaults

    var appearance: AppearanceMode { didSet { store.set(appearance.rawValue, forKey: "appearance") } }
    var hasOnboarded: Bool { didSet { store.set(hasOnboarded, forKey: "hasOnboarded") } }
    var haptics: Bool { didSet { store.set(haptics, forKey: "haptics"); Haptics.enabled = haptics } }
    var mirrorSelfie: Bool { didSet { store.set(mirrorSelfie, forKey: "mirrorSelfie") } }
    var saveOriginal: Bool { didSet { store.set(saveOriginal, forKey: "saveOriginal") } }
    var cameraGrid: Bool { didSet { store.set(cameraGrid, forKey: "cameraGrid") } }
    var cameraTimer: Int { didSet { store.set(cameraTimer, forKey: "cameraTimer") } }
    var cameraHighQuality: Bool { didSet { store.set(cameraHighQuality, forKey: "cameraHighQuality") } }
    var photoQuality: Double { didSet { store.set(photoQuality, forKey: "photoQuality") } }
    var videoResolution: VideoResolution { didSet { store.set(videoResolution.rawValue, forKey: "videoResolution") } }
    var frameRate: Int { didSet { store.set(frameRate, forKey: "frameRate") } }
    var favouriteFilters: Set<String> { didSet { store.set(Array(favouriteFilters), forKey: "favouriteFilters") } }
    var favouriteTemplates: Set<String> { didSet { store.set(Array(favouriteTemplates), forKey: "favouriteTemplates") } }

    init(store: UserDefaults = .standard) {
        self.store = store
        func bool(_ key: String, _ fallback: Bool) -> Bool { store.object(forKey: key) as? Bool ?? fallback }
        appearance = AppearanceMode(rawValue: store.string(forKey: "appearance") ?? "") ?? .system
        hasOnboarded = bool("hasOnboarded", false)
        haptics = bool("haptics", true)
        mirrorSelfie = bool("mirrorSelfie", true)
        saveOriginal = bool("saveOriginal", false)
        cameraGrid = bool("cameraGrid", false)
        cameraTimer = store.integer(forKey: "cameraTimer")
        cameraHighQuality = bool("cameraHighQuality", true)
        photoQuality = store.object(forKey: "photoQuality") as? Double ?? 0.92
        videoResolution = VideoResolution(rawValue: store.integer(forKey: "videoResolution")) ?? .p1080
        frameRate = store.object(forKey: "frameRate") as? Int ?? 30
        favouriteFilters = Set(store.stringArray(forKey: "favouriteFilters") ?? [])
        favouriteTemplates = Set(store.stringArray(forKey: "favouriteTemplates") ?? [])
        Haptics.enabled = haptics
    }

    func toggleFavourite(filter id: String) { if favouriteFilters.remove(id) == nil { favouriteFilters.insert(id) } }
    func toggleFavourite(template id: String) { if favouriteTemplates.remove(id) == nil { favouriteTemplates.insert(id) } }
}

@MainActor enum Haptics {
    static var enabled = true
    static func tap() { if enabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func firm() { if enabled { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
    static func select() { if enabled { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if enabled { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func error() { if enabled { UINotificationFeedbackGenerator().notificationOccurred(.error) } }
}

enum VideoResolution: Int, CaseIterable, Identifiable, Codable {
    case p480 = 480, p720 = 720, p1080 = 1080, p1440 = 1440, p2160 = 2160
    var id: Int { rawValue }
    var title: String { switch self { case .p1440: "2K"; case .p2160: "4K"; default: "\(rawValue)p" } }
}
