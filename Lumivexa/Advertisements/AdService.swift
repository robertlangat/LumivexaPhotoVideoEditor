import SwiftUI
import AppTrackingTransparency
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// Optional AdMob advertising. Every failure path is silent: no ad simply means no ad.
@MainActor @Observable
final class AdService: NSObject {
    static let shared = AdService()
    let config = AdConfiguration.current
    @ObservationIgnored private(set) var policy = AdPolicy(config: .current)
    private(set) var ready = false
    private(set) var privacyOptionsRequired = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var finished = false
    #if canImport(GoogleMobileAds)
    @ObservationIgnored private var interstitial: InterstitialAd?
    #endif

    /// Called from Home, never during launch or onboarding. Asks for consent first where the law requires it.
    func startIfNeeded() async {
        let events = MetaEvents.shared
        guard config.enabled || events.config.isConfigured, !starting, !ready, !finished else { return }; starting = true
        try? await Task.sleep(for: .seconds(2))
        var mayRequestAds = config.enabled
        #if canImport(UserMessagingPlatform)
        if config.enabled {
        let info = ConsentInformation.shared
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in info.requestConsentInfoUpdate(with: RequestParameters()) { _ in c.resume() } }
        if let top = Self.topController { try? await ConsentForm.loadAndPresentIfRequired(from: top) }
        privacyOptionsRequired = info.privacyOptionsRequirementStatus == .required
        mayRequestAds = info.canRequestAds
        }
        #endif
        // Meta is a separate company from Google, so it gets its own answer.
        let mayMeasure = await events.resolveChoice(from: Self.topController)
        guard mayRequestAds || mayMeasure else { starting = false; return }
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined { _ = await ATTrackingManager.requestTrackingAuthorization() }
        if mayMeasure { events.start() }
        #if canImport(GoogleMobileAds)
        if mayRequestAds { _ = await MobileAds.shared.start(); ready = true; await loadInterstitial() }
        #endif
        if !config.enabled { finished = true }
        starting = false
    }
    func recordExport(_ kind: MetaEvents.Export) { policy.recordExport(); MetaEvents.shared.log(.exported(kind)) }
    /// The export screen was closed: the one natural break where a full-screen ad may appear.
    func exportFinished() {
        #if canImport(GoogleMobileAds)
        guard ready, policy.mayShowInterstitial(), let ad = interstitial else { return }
        Task { try? await Task.sleep(for: .milliseconds(700)); guard let top = Self.topController else { return }; interstitial = nil; policy.didShow(); ad.present(from: top); await loadInterstitial() }
        #endif
    }
    private func loadInterstitial() async {
        #if canImport(GoogleMobileAds)
        interstitial = try? await InterstitialAd.load(with: config.interstitialID, request: Request())
        #endif
    }
    func showPrivacyOptions() async {
        #if canImport(UserMessagingPlatform)
        if let top = Self.topController { try? await ConsentForm.presentPrivacyOptionsForm(from: top) }
        #endif
    }
    static var topController: UIViewController? {
        var c = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        while let n = c?.presentedViewController { c = n }; return c
    }
}

/// Collapses to nothing until an ad has really loaded, so there is never an empty box.
struct AdBanner: View {
    @State private var height: CGFloat = 0
    var body: some View {
        #if canImport(GoogleMobileAds)
        if AdService.shared.ready { GeometryReader { g in BannerHost(width: g.size.width, height: $height) }.frame(height: max(height, 1)).opacity(height > 0 ? 1 : 0).accessibilityLabel("Advertisement") }
        #endif
    }
}
#if canImport(GoogleMobileAds)
private struct BannerHost: UIViewRepresentable {
    let width: CGFloat; @Binding var height: CGFloat
    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeUIView(context: Context) -> BannerView {
        let b = BannerView(adSize: currentOrientationAnchoredAdaptiveBanner(width: max(width, 300))); b.adUnitID = AdService.shared.config.bannerID; b.rootViewController = AdService.topController; b.delegate = context.coordinator; b.load(Request()); return b
    }
    func updateUIView(_ v: BannerView, context: Context) {}
    final class Delegate: NSObject, BannerViewDelegate {
        let host: BannerHost; init(_ h: BannerHost) { host = h }
        func bannerViewDidReceiveAd(_ b: BannerView) { host.height = b.adSize.size.height }
        func bannerView(_ b: BannerView, didFailToReceiveAdWithError error: Error) { host.height = 0 }
    }
}
#endif
