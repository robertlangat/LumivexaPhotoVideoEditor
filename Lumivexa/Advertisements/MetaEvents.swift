import UIKit
import Observation
#if canImport(FacebookCore)
import FacebookCore
#endif

/// Meta IDs, from `Config/App.xcconfig`. Placeholders and half-filled settings count as "not configured".
struct MetaConfiguration: Equatable {
    var enabled: Bool; var appID: String; var clientToken: String
    var isConfigured: Bool { enabled && appID.count >= 10 && appID.allSatisfy(\.isNumber) && clientToken.count >= 20 && clientToken.allSatisfy { $0.isLetter || $0.isNumber } }
    static let current: MetaConfiguration = {
        func s(_ k: String) -> String { Bundle.main.object(forInfoDictionaryKey: k) as? String ?? "" }
        let testing = AppInfo.Launch.isTesting || NSClassFromString("XCTestCase") != nil
        return MetaConfiguration(enabled: s("LumivexaMetaEnabled").uppercased() == "YES" && !testing, appID: s("FacebookAppID"), clientToken: s("FacebookClientToken"))
    }()
}

enum MetaPolicy {
    private static let askFirst: Set<String> = ["AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE", "IT", "LV", "LT", "LU", "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE", "IS", "LI", "NO", "GB", "CH"]
    /// EEA, UK and Switzerland need a yes first. When the signals disagree, or the region is unknown, ask.
    static func mustAsk(region: String?, timeZone: String) -> Bool { region.map(askFirst.contains) ?? true || timeZone.hasPrefix("Europe/") }
}

/// Meta App Events, used to advertise Lumivexa itself on Facebook and Instagram.
/// Pinned to 18.0.3: 18.1.0–19.0.1 can crash at launch on iOS 17 and 18 (Meta issue 3997), and 19.x needs a newer Xcode
/// and adds screen-title and layout collection. Info.plist already opts out of both for when it is updated.
/// The SDK isn't started until the IDs are set and the person's choice allows it, and it never blocks a feature.
@MainActor @Observable
final class MetaEvents {
    enum Export: String { case photo, video, design, compressedVideo, compressedPhoto }
    /// The complete list of what the app itself reports. Nothing here describes what someone made.
    enum Event: Equatable {
        case finishedIntro, usedTemplate, exported(Export)
        var parameters: [String: String] { if case .exported(let k) = self { return ["kind": k.rawValue] }; return [:] }
    }
    static let shared = MetaEvents()
    let config = MetaConfiguration.current
    private(set) var isRunning = false
    private var choice: Bool? { didSet { UserDefaults.standard.set(choice, forKey: "shareWithMeta") } }
    @ObservationIgnored private var initialised = false
    @ObservationIgnored private var waiting: [Event] = []
    private init() { choice = UserDefaults.standard.object(forKey: "shareWithMeta") as? Bool }

    private var mustAsk: Bool { MetaPolicy.mustAsk(region: Locale.current.region?.identifier, timeZone: TimeZone.current.identifier) }
    var isSharing: Bool { config.isConfigured && (choice ?? !mustAsk) }

    /// Settles whether events may be sent, asking once where the law requires it.
    func resolveChoice(from controller: UIViewController?) async -> Bool {
        guard config.isConfigured else { return false }
        if choice == nil, mustAsk {
            guard let controller else { return false }   // couldn't ask: stay off, try again next time
            choice = await withCheckedContinuation { done in
                let a = UIAlertController(title: String(localized: "Help others find Lumivexa?"), message: String(localized: "With your OK, we tell Meta that the app was opened and that something was exported, so we can see if our Facebook and Instagram ads work. Your photos and videos are never shared. You can change this in Settings."), preferredStyle: .alert)
                a.addAction(UIAlertAction(title: String(localized: "Don't Share"), style: .default) { _ in done.resume(returning: false) })
                a.addAction(UIAlertAction(title: String(localized: "Share"), style: .default) { _ in done.resume(returning: true) })
                controller.present(a, animated: true)
            }
        }
        if !isSharing { waiting = [] }
        return isSharing
    }

    /// Call after the tracking prompt, so Meta sees the right permission from the first event.
    func start() {
        guard isSharing, !isRunning else { return }
        #if canImport(FacebookCore)
        let s = Settings.shared
        s.isAutoLogAppEventsEnabled = true          // installs and opens
        s.isAdvertiserIDCollectionEnabled = true    // iOS supplies it only if tracking was allowed
        AppEvents.shared.flushBehavior = .auto
        if !initialised { ApplicationDelegate.shared.initializeSDK(); initialised = true } else { AppEvents.shared.activateApp() }
        isRunning = true
        let queued = waiting; waiting = []; queued.forEach(send)
        #endif
    }
    func setSharing(_ on: Bool) {
        choice = on
        if on { start(); return }
        waiting = []; isRunning = false
        #if canImport(FacebookCore)
        guard initialised else { return }
        Settings.shared.isAutoLogAppEventsEnabled = false; Settings.shared.isAdvertiserIDCollectionEnabled = false
        AppEvents.shared.flushBehavior = .explicitOnly   // and nothing already queued leaves the phone
        #endif
    }

    func log(_ e: Event) {
        guard config.isConfigured, choice != false else { return }
        if isRunning { send(e) } else if waiting.count < 20 { waiting.append(e) }
    }
    private func send(_ e: Event) {
        #if canImport(FacebookCore)
        let name: AppEvents.Name = switch e { case .finishedIntro: .completedTutorial; case .usedTemplate: AppEvents.Name("TemplateUsed"); case .exported: AppEvents.Name("MediaExported") }
        AppEvents.shared.logEvent(name, parameters: Dictionary(uniqueKeysWithValues: e.parameters.map { (AppEvents.ParameterName($0.key), $0.value) }))
        #endif
    }
    /// Links that open the app from a Meta ad.
    func open(_ url: URL) {
        #if canImport(FacebookCore)
        guard isRunning else { return }
        _ = ApplicationDelegate.shared.application(UIApplication.shared, open: url, sourceApplication: nil, annotation: nil)
        #endif
    }
}
