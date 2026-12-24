import SwiftUI

struct TemplateCard: View {
    let template: Template; var height: CGFloat?
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    var body: some View {
        let t = template, a = t.document.width / t.document.height
        Button { Haptics.tap(); router.use(t) } label: {
            AsyncThumb(key: "t-\(t.id)") { TemplateLibrary.render(t, longSide: 620) }.aspectRatio(a, contentMode: .fit).frame(height: height).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.hairline))
        }.buttonStyle(PressStyle()).accessibilityLabel("\(t.name), \(t.category) template").accessibilityIdentifier("template-\(t.id)")
        .overlay(alignment: .topTrailing) {
            let on = settings.favouriteTemplates.contains(t.id)
            Button { settings.toggleFavourite(template: t.id); Haptics.tap() } label: { Image(systemName: on ? "heart.fill" : "heart").font(.footnote.bold()).foregroundStyle(on ? Theme.pink : .white).frame(width: 32, height: 32).background(.black.opacity(0.4), in: Circle()).padding(6) }.buttonStyle(.plain).accessibilityLabel(on ? "Remove from favourites" : "Add to favourites")
        }
    }
}

struct TemplatesView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var category = "All"; @State private var search = ""
    private var items: [Template] {
        let all = TemplateLibrary.shared.all
        if !search.isEmpty { return all.filter { ($0.name + $0.category).localizedCaseInsensitiveContains(search) } }
        switch category { case "All": return all; case "Favourites": return all.filter { settings.favouriteTemplates.contains($0.id) }; default: return all.filter { $0.category == category } }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(["All", "Favourites"] + TemplateLibrary.shared.categories, id: \.self) { c in Chip(title: c, active: category == c) { category = c } } }.padding(.horizontal) }.padding(.vertical, 6)
                AdBanner().padding(.horizontal)
                Masonry(items: items)
                if items.isEmpty { ContentUnavailableView(category == "Favourites" ? "No favourites yet" : "Nothing found", systemImage: "heart", description: Text(category == "Favourites" ? "Tap the heart on a template to keep it here." : "Try another word.")).padding(.top, 60) }
            }.background(Theme.background).navigationTitle("Templates").searchable(text: $search, prompt: "Search templates")
        }.onAppear { if let c = router.templateCategory { category = c; router.templateCategory = nil } }
    }
}

/// Columns balanced by height, so mixed portrait, square and wide designs sit together neatly.
private struct Masonry: View {
    let items: [Template]
    @State private var width: CGFloat = 360
    var body: some View {
        let n = max(2, Int(width / 210)), columns: [[Template]] = {
            var c = [[Template]](repeating: [], count: n), h = [Double](repeating: 0, count: n)
            for t in items { let i = h.indices.min { h[$0] < h[$1] }!; c[i].append(t); h[i] += t.document.height / t.document.width + 0.08 }; return c }()
        HStack(alignment: .top, spacing: 12) { ForEach(0..<n, id: \.self) { i in LazyVStack(spacing: 12) { ForEach(columns[i]) { TemplateCard(template: $0) } } } }.padding(.horizontal).padding(.bottom, 30)
            .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { width = $1 } })
    }
}
