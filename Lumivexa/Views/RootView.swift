import SwiftUI
import PhotosUI

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(ProjectService.self) private var projects
    @State private var splash = !AppInfo.Launch.isTesting
    @State private var pick: PhotosPickerItem?
    var body: some View {
        @Bindable var router = router
        ZStack {
            if settings.hasOnboarded { MainTabs().transition(.opacity) } else { OnboardingView().transition(.opacity) }
            if splash { SplashView().transition(.opacity).zIndex(2) }
            if router.loading { BusyOverlay(title: String(localized: "Opening…")).zIndex(3) }
        }
        .animation(.easeInOut(duration: 0.4), value: settings.hasOnboarded).animation(.easeInOut(duration: 0.35), value: splash)
        .task { projects.removeOrphans(); Files.clearTemporary(); if splash { try? await Task.sleep(for: .seconds(1.3)); splash = false } }
        .photosPicker(isPresented: $router.picking, selection: $pick, matching: .images)
        .onChange(of: pick) { _, i in if let i { pick = nil; router.open(i) } }
        .fullScreenCover(item: $router.cover, onDismiss: router.coverDismissed) { cover($0) }
        .errorAlert($router.error)
        .onOpenURL { MetaEvents.shared.open($0) }
    }
    @ViewBuilder private func cover(_ c: AppRouter.Cover) -> some View {
        switch c {
        case .camera(let b): CameraView(beauty: b)
        case .photo(let id, let t): if let p = projects.project(id) { PhotoEditorView(model: PhotoEditorModel(project: p, service: projects, tool: t)) }
        case .video(let id): if let p = projects.project(id) { VideoEditorView(model: VideoEditorModel(project: p, service: projects)) }
        case .canvas(let id): if let p = projects.project(id) { CanvasEditorView(model: CanvasEditorModel(project: p, service: projects)) }
        case .videoCompressor: VideoCompressorView()
        case .photoCompressor: PhotoCompressorView()
        }
    }
}

struct SplashView: View {
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            RadialGradient(colors: [Theme.purple.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: on ? 420 : 160).ignoresSafeArea()
            VStack(spacing: 18) {
                Image("BrandMark").resizable().scaledToFit().frame(width: 128).rotationEffect(.degrees(on || still ? 0 : -50)).scaleEffect(on || still ? 1 : 0.8)
                Text("Lumivexa").font(Theme.title(38)).foregroundStyle(.white)
                Text(AppInfo.slogan).font(.headline.weight(.medium)).foregroundStyle(Theme.aurora).opacity(on ? 1 : 0).offset(y: on ? 0 : 8)
            }
        }.onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) { on = true } }.accessibilityElement(children: .combine)
    }
}

struct MainTabs: View {
    @Environment(AppRouter.self) private var router
    var body: some View {
        ZStack {
            switch router.tab { case .home: HomeView(); case .templates: TemplatesView(); case .projects: ProjectsView(); case .settings: SettingsView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }.ignoresSafeArea(.keyboard).background(Theme.background)
    }
    private var bar: some View {
        HStack(alignment: .bottom) {
            tab(.home); tab(.templates)
            Button { Haptics.firm(); router.show(.camera(beauty: false)) } label: {
                Image(systemName: "camera.fill").font(.system(size: 25, weight: .semibold)).foregroundStyle(.white).frame(width: 66, height: 66).background(Theme.brand, in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5)).shadow(color: Theme.pink.opacity(0.5), radius: 14, y: 5)
            }.buttonStyle(PressStyle()).offset(y: -14).frame(maxWidth: .infinity).accessibilityLabel("Camera").accessibilityIdentifier("tab-camera")
            tab(.projects); tab(.settings)
        }.frame(maxWidth: 560).frame(maxWidth: .infinity).frame(height: 58).padding(.horizontal, 8).background(.regularMaterial).overlay(alignment: .top) { Theme.hairline.frame(height: 0.5) }
    }
    private func tab(_ t: AppTab) -> some View {
        Button { Haptics.select(); router.tab = t } label: { VStack(spacing: 4) { Image(systemName: router.tab == t ? t.symbol + ".fill" : t.symbol).font(.system(size: 20)); Text(t.title).font(.caption2.weight(.medium)) }.foregroundStyle(router.tab == t ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.secondary)).frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityAddTraits(router.tab == t ? .isSelected : []).accessibilityIdentifier("tab-\(t.rawValue)")
    }
}

struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @State private var page = 0
    private let pages: [(LocalizedStringKey, LocalizedStringKey)] = [
        ("Capture Beautiful Moments", "Take stunning selfies, photos and videos with powerful real-time camera effects."),
        ("Enhance Your Natural Beauty", "Discover beauty tools, makeup effects, creative filters and intelligent photo enhancement."),
        ("Create Without Limits", "Edit and share your favourite memories with unlimited free tools and watermark-free exports."),
    ]
    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            RadialGradient(colors: [[Theme.purple, Theme.pink, Theme.cyan][page].opacity(0.5), .clear], center: .top, startRadius: 0, endRadius: 560).ignoresSafeArea().animation(.easeInOut(duration: 0.6), value: page)
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Skip") { settings.hasOnboarded = true }.font(.headline).foregroundStyle(.white.opacity(0.75)).padding().accessibilityIdentifier("onboarding-skip") }
                TabView(selection: $page) { ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 26) {
                        OnboardingArt(page: i).frame(maxWidth: 360, maxHeight: 400).padding(.horizontal, 24).accessibilityHidden(true)
                        VStack(spacing: 12) { Text(pages[i].0).font(Theme.title(30)).multilineTextAlignment(.center); Text(pages[i].1).font(.body).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center) }.foregroundStyle(.white).padding(.horizontal, 32)
                    }.tag(i)
                } }.tabViewStyle(.page(indexDisplayMode: .never))
                HStack(spacing: 8) { ForEach(0..<3, id: \.self) { i in Capsule().fill(i == page ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.white.opacity(0.25))).frame(width: i == page ? 26 : 8, height: 8) } }.animation(Theme.spring, value: page).padding(.vertical, 22).accessibilityElement().accessibilityLabel("Page \(page + 1) of 3")
                GradientButton(title: page == 2 ? "Get Started" : "Next") { if page < 2 { withAnimation(Theme.spring) { page += 1 } } else { settings.hasOnboarded = true; MetaEvents.shared.log(.finishedIntro) } }.frame(maxWidth: 480).padding(.horizontal, 24).padding(.bottom, 20).accessibilityIdentifier("onboarding-next")
            }
        }.preferredColorScheme(.dark)
    }
}

/// Illustrations assembled from the app's own renders, so they show what the editor really does.
struct OnboardingArt: View {
    let page: Int
    @State private var float = false
    @Environment(\.accessibilityReduceMotion) private var still
    private func card(_ sample: String, _ filter: String?, _ w: CGFloat, _ h: CGFloat) -> some View {
        AsyncThumb(key: "ob-\(sample)-\(filter ?? "")") { Samples.image(sample).flatMap { RenderContext.uiImage(FilterLibrary.shared.apply(filter, intensity: 1, to: $0.fitted(longSide: 700))) } }.frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 26)).overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.35), lineWidth: 1.5)).shadow(color: .black.opacity(0.45), radius: 20, y: 12)
    }
    var body: some View {
        GeometryReader { g in let w = min(g.size.width, g.size.height * 0.9)
            ZStack {
                switch page {
                case 0:
                    card("portrait", nil, w * 0.72, w * 0.95)
                    ForEach(0..<4, id: \.self) { i in Path { p in p.move(to: CGPoint(x: 0, y: 34)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: 34, y: 0)) }.stroke(.white, style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round)).frame(width: 34, height: 34).rotationEffect(.degrees(Double(i) * 90)).offset(x: (i == 0 || i == 3 ? -1 : 1) * w * 0.24, y: (i < 2 ? -1 : 1) * w * 0.3) }
                    Circle().strokeBorder(Theme.brand, lineWidth: 6).background(Circle().fill(.white).padding(9)).frame(width: 74, height: 74).offset(y: w * 0.47 + (float ? -4 : 4))
                case 1:
                    ZStack { card("portrait", nil, w * 0.74, w * 0.98); card("portrait", "honey_gold", w * 0.74, w * 0.98).mask(alignment: .trailing) { Rectangle().frame(width: w * 0.37) }; Rectangle().fill(.white).frame(width: 3, height: w * 0.98); Image(systemName: "arrow.left.and.right").font(.headline).foregroundStyle(.black).frame(width: 44, height: 44).background(.white, in: Circle()) }
                    Image(systemName: "sparkles").font(.system(size: 42)).foregroundStyle(.white).offset(x: w * 0.36, y: -w * 0.44 + (float ? -5 : 5))
                default:
                    card("ocean", "coastline", w * 0.5, w * 0.64).rotationEffect(.degrees(-12)).offset(x: -w * 0.2, y: -w * 0.12 + (float ? -5 : 3))
                    card("city", "neon_alley", w * 0.5, w * 0.64).rotationEffect(.degrees(11)).offset(x: w * 0.2, y: -w * 0.06 + (float ? 4 : -4))
                    card("sunset", "african_sunrise", w * 0.54, w * 0.68).offset(y: w * 0.16)
                    StickerThumb(id: "stk_quote_07").frame(width: 104).rotationEffect(.degrees(-10)).offset(x: -w * 0.28, y: w * 0.4); StickerThumb(id: "stk_camera").frame(width: 78).rotationEffect(.degrees(14)).offset(x: w * 0.33, y: w * 0.36 + (float ? -4 : 4))
                }
            }.frame(width: g.size.width, height: g.size.height)
        }.onAppear { if !still && !AppInfo.Launch.isTesting { withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { float = true } } }
    }
}
