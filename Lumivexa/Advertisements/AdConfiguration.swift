import Foundation

/// Single switchboard for advertising. IDs come from `Config/App.xcconfig`.
struct AdConfiguration: Equatable {
    var enabled: Bool; var appID: String; var bannerID: String; var interstitialID: String
    var exportsPerInterstitial = 3
    var minimumInterval: TimeInterval = 180
    var launchGrace: TimeInterval = 60

    static let current: AdConfiguration = {
        func s(_ k: String) -> String { Bundle.main.object(forInfoDictionaryKey: k) as? String ?? "" }
        return AdConfiguration(enabled: s("LumivexaAdsEnabled").uppercased() == "YES" && !AppInfo.Launch.isTesting && !NSClassFromString("XCTestCase").exists, appID: s("GADApplicationIdentifier"), bannerID: s("LumivexaBannerID"), interstitialID: s("LumivexaInterstitialID"))
    }()
    var usesTestIDs: Bool { bannerID.contains("3940256099942544") }
}
private extension Optional { var exists: Bool { self != nil } }

/// When a full-screen ad may appear. Pure logic: it can only ever say "not now" – no feature consults it.
struct AdPolicy: Equatable {
    let config: AdConfiguration
    private(set) var exportsSinceAd = 0
    private(set) var lastShown: Date?
    let launched: Date
    init(config: AdConfiguration, launched: Date = .now) { self.config = config; self.launched = launched }
    mutating func recordExport() { exportsSinceAd += 1 }
    func mayShowInterstitial(now: Date = .now) -> Bool {
        config.enabled && exportsSinceAd >= config.exportsPerInterstitial && now.timeIntervalSince(launched) >= config.launchGrace && (lastShown.map { now.timeIntervalSince($0) >= config.minimumInterval } ?? true)
    }
    mutating func didShow(now: Date = .now) { exportsSinceAd = 0; lastShown = now }
}
