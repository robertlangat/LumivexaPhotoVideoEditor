import SwiftUI
import SwiftData

struct HomeAction: Identifiable { let id: String; let title: String; let symbol: String; let colours: [String]; let run: @MainActor (AppRouter) -> Void
    @MainActor static let all: [HomeAction] = [
        .init(id: "camera", title: String(localized: "Camera"), symbol: "camera.fill", colours: ["8B5CF6", "6366F1"]) { $0.show(.camera(beauty: false)) },
        .init(id: "beauty", title: String(localized: "Beauty Camera"), symbol: "face.smiling", colours: ["EC4899", "F472B6"]) { $0.show(.camera(beauty: true)) },
        .init(id: "photo", title: String(localized: "Edit Photo"), symbol: "photo", colours: ["06B6D4", "3B82F6"]) { $0.pickPhoto(for: nil) },
        .init(id: "video", title: String(localized: "Edit Video"), symbol: "film", colours: ["F97316", "EC4899"]) { $0.newVideo() },
        .init(id: "collage", title: String(localized: "Collage Maker"), symbol: "square.grid.2x2.fill", colours: ["10B981", "06B6D4"]) { $0.newCollage() },
        .init(id: "templates", title: String(localized: "Templates"), symbol: "wand.and.stars", colours: ["8B5CF6", "EC4899"]) { $0.tab = .templates },
        .init(id: "enhance", title: String(localized: "AI Enhance"), symbol: "sparkles", colours: ["7C3AED", "06B6D4"]) { $0.pickPhoto(for: .ai) },
        .init(id: "background", title: String(localized: "Remove BG"), symbol: "person.and.background.dotted", colours: ["DB2777", "F97316"]) { $0.pickPhoto(for: .background) },
        .init(id: "compressvideo", title: String(localized: "Compress Video"), symbol: "arrow.down.right.and.arrow.up.left", colours: ["475569", "0EA5E9"]) { $0.show(.videoCompressor) },
        .init(id: "compressphoto", title: String(localized: "Compress Photo"), symbol: "photo.badge.arrow.down", colours: ["475569", "8B5CF6"]) { $0.show(.photoCompressor) },
        .init(id: "makeup", title: String(localized: "Makeup"), symbol: "mouth.fill", colours: ["E11D48", "F472B6"]) { $0.pickPhoto(for: .makeup) },
        .init(id: "retouch", title: String(localized: "Retouch"), symbol: "bandage.fill", colours: ["0D9488", "84CC16"]) { $0.pickPhoto(for: .retouch) },
        .init(id: "filters", title: String(localized: "Filters"), symbol: "camera.filters", colours: ["F59E0B", "EF4444"]) { $0.pickPhoto(for: .filters) },
        .init(id: "stickers", title: String(localized: "Stickers"), symbol: "face.dashed.fill", colours: ["F59E0B", "EC4899"]) { $0.pickPhoto(for: .stickers) },
    ] }

struct HomeView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(ProjectService.self) private var projects
    @Query(sort: \ProjectRecord.modifiedAt, order: .reverse) private var recent: [ProjectRecord]
    private let featured = ["travel_4", "wedding_1", "social_media_1", "birthday_2", "fashion_5", "new_year_1", "photography_1", "love_1"]
    private let newLooks: [CreativeEffect] = [.neon, .painting, .lightLeak, .cartoon, .glitch, .sketch, .rainbow, .reflection]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header; hero; actions
                if !recent.isEmpty { rail("Recently Edited", more: { router.tab = .projects }) { ForEach(recent.prefix(10)) { p in Button { router.open(p) } label: { ProjectCard(project: p, revision: projects.revision).frame(width: 130) }.buttonStyle(PressStyle()) } } }
                rail("Featured Templates", more: { router.templateCategory = nil; router.tab = .templates }) { ForEach(featured.compactMap { TemplateLibrary.shared[$0] }) { TemplateCard(template: $0, height: 220) } }
                rail("Popular Filters") { ForEach(["golden_sunset", "teal_drama", "velvet_rose", "nairobi_sunset", "dreamy_pink", "urban_film", "pure_mono", "arctic_breeze", "honey_gold", "vintage_soul"].compactMap { FilterLibrary.shared[$0] }) { f in filterCard(f) } }
                rail("Beauty Essentials") { ForEach([(BeautyTool.smooth, "Even, natural-looking skin"), (.teeth, "A brighter smile"), (.darkCircles, "Rested eyes"), (.glow, "A soft inner light"), (.blemish, "Tidy small marks")], id: \.0) { t, s in Button { router.pickPhoto(for: .beauty) } label: { tip(t.title, s, t.symbol, ["EC4899", "8B5CF6"]) }.buttonStyle(PressStyle()) } }
                rail("Creative Effects") { ForEach(newLooks.prefix(4)) { effectCard($0) } }
                rail("Recommended Tools") { ForEach([("Upscale a photo", "4× more detail, on device", "arrow.up.left.and.arrow.down.right", PhotoTool.ai), ("Erase an object", "Paint over it and it's gone", "eraser", .retouch), ("Change the backdrop", "Cut out people and things", "person.and.background.dotted", .background), ("Colour splash", "Keep one thing in colour", "paintbrush", .brush)], id: \.0) { t in Button { router.pickPhoto(for: t.3) } label: { tip(String(localized: String.LocalizationValue(t.0)), t.1, t.2, ["06B6D4", "8B5CF6"]) }.buttonStyle(PressStyle()) } }
                let favourites = TemplateLibrary.shared.all.filter { settings.favouriteTemplates.contains($0.id) }
                if !favourites.isEmpty { rail("Favourite Templates") { ForEach(favourites) { TemplateCard(template: $0, height: 190) } } }
                rail("New Effects") { ForEach(newLooks.suffix(4)) { effectCard($0) } }
                myProjects
                AdBanner().padding(.horizontal)
            }.padding(.bottom, 40).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .background(Theme.background).safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 1).background(Theme.background, ignoresSafeAreaEdges: .top) }.task { await AdService.shared.startIfNeeded() }.accessibilityIdentifier("home")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("BrandMark").resizable().scaledToFit().frame(width: 40, height: 40).padding(3).background(Theme.ink, in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 0) { Text("Lumivexa").font(Theme.title(24)); Text(AppInfo.slogan).font(.caption).foregroundStyle(.secondary) }
            Spacer(); RoundIcon(symbol: "gearshape.fill", label: "Settings") { router.tab = .settings }
        }.padding(.horizontal).padding(.top, 8)
    }
    private var hero: some View {
        Button { router.show(.camera(beauty: true)) } label: {
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Theme.purple, Theme.pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    AsyncThumb(key: "hero") { Samples.image("portrait").flatMap { i in let e = i.extent; return RenderContext.uiImage(EffectsEngine.apply(.sparkles, intensity: 0.8, to: FilterLibrary.shared.apply("soft_petal", intensity: 1, to: i.cropped(to: CGRect(x: 0, y: e.height * 0.32, width: e.width, height: e.height * 0.62)).atOrigin()))) } }
                        .frame(width: 210).mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)], startPoint: .leading, endPoint: .trailing))
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Find your light").font(Theme.title(28)); Text("Live beauty, makeup\nand 120 filters").font(.subheadline).multilineTextAlignment(.leading)
                    Label("Beauty Camera", systemImage: "camera.fill").font(.subheadline.bold()).foregroundStyle(Theme.purple).padding(.horizontal, 16).frame(height: 40).background(.white, in: Capsule())
                }.foregroundStyle(.white).padding(20)
            }.frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 28)).contentShape(RoundedRectangle(cornerRadius: 28))
        }.buttonStyle(PressStyle()).padding(.horizontal).accessibilityLabel("Open Beauty Camera")
    }
    private var actions: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 10)], spacing: 16) {
            ForEach(HomeAction.all) { a in
                Button { Haptics.tap(); a.run(router) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: a.symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).frame(width: 58, height: 58).background(LinearGradient(colors: a.colours.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 19))
                        Text(a.title).font(.caption2.weight(.medium)).lineLimit(2).multilineTextAlignment(.center).frame(height: 28, alignment: .top)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(PressStyle()).accessibilityLabel(a.title).accessibilityIdentifier("home-\(a.id)")
            }
        }.padding(.horizontal)
    }
    private func rail<C: View>(_ t: LocalizedStringKey, more: (() -> Void)? = nil, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 12) { SectionHeader(title: t, action: more); ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 14) { c() }.padding(.horizontal) } } }
    private func filterCard(_ f: FilterRecipe) -> some View { Button { router.tryFilter(f.id) } label: { FilterThumb(filter: f).frame(width: 124, height: 156).overlay(alignment: .bottom) { caption(f.name) }.clipShape(RoundedRectangle(cornerRadius: 20)) }.buttonStyle(PressStyle()).accessibilityLabel(f.name) }
    private func effectCard(_ e: CreativeEffect) -> some View { let s = e == .reflection || e == .lightLeak ? "ocean" : e == .neon || e == .glitch ? "city" : "cat"
        return Button { router.pickPhoto(for: .effects) } label: { AsyncThumb(key: "he-\(e.rawValue)") { Samples.image(s).flatMap { RenderContext.uiImage(EffectsEngine.apply(e, intensity: 0.9, to: $0.fitted(longSide: 420))) } }.frame(width: 168, height: 124).overlay(alignment: .bottom) { caption(e.title) }.clipShape(RoundedRectangle(cornerRadius: 20)) }.buttonStyle(PressStyle()).accessibilityLabel(e.title) }
    private func caption(_ t: String) -> some View { Text(t).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1).frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 6).background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)) }
    private func tip(_ t: String, _ s: String, _ icon: String, _ c: [String]) -> some View {
        HStack(spacing: 12) { Image(systemName: icon).font(.title3).foregroundStyle(.white).frame(width: 46, height: 46).background(LinearGradient(colors: c.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 14)); VStack(alignment: .leading, spacing: 3) { Text(t).font(.subheadline.weight(.semibold)); Text(LocalizedStringKey(s)).font(.caption).foregroundStyle(.secondary) } }.foregroundStyle(.primary).padding(12).frame(width: 240, alignment: .leading).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
    private var myProjects: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "My Projects") { router.tab = .projects }
            Button { router.tab = .projects } label: { HStack { Image(systemName: "folder.fill").foregroundStyle(Theme.brand); Text(recent.isEmpty ? "Your saved work will appear here" : "\(recent.count) saved on this device"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }.foregroundStyle(.primary).padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 18)) }.buttonStyle(PressStyle()).padding(.horizontal)
        }
    }
}

struct ProjectCard: View {
    let project: ProjectRecord; let revision: Int
    @Environment(ProjectService.self) private var service
    var body: some View {
        let u = service.thumbnailURL(project.id)
        VStack(alignment: .leading, spacing: 6) {
            AsyncThumb(key: "pr-\(project.id)-\(project.modifiedAt.timeIntervalSince1970)") { UIImage(contentsOfFile: u.path) }.frame(minWidth: 0, maxWidth: .infinity).frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topLeading) { Image(systemName: project.kind.symbol).font(.caption.bold()).foregroundStyle(.white).padding(7).background(.black.opacity(0.45), in: Circle()).padding(7) }
            Text(project.name).font(.footnote.weight(.semibold)).lineLimit(1); Text(project.modifiedAt, format: .relative(presentation: .named)).font(.caption2).foregroundStyle(.secondary)
        }.foregroundStyle(.primary).accessibilityElement(children: .combine)
    }
}
