import SwiftUI

struct StickerPicker: View {
    var onPick: (String) -> Void
    @State private var category = "Love"; @State private var search = ""
    private var items: [Sticker] { search.isEmpty ? StickerLibrary.shared.stickers(in: category) : StickerLibrary.shared.all.filter { $0.name.localizedCaseInsensitiveContains(search) } }
    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(StickerLibrary.shared.categories, id: \.self) { c in Chip(title: c, active: c == category && search.isEmpty) { category = c; search = "" } } }.padding(.horizontal) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 12)], spacing: 12) {
                    ForEach(items) { s in Button { Haptics.tap(); onPick(s.id) } label: { StickerThumb(id: s.id).frame(height: 68) }.buttonStyle(PressStyle()).accessibilityLabel(s.name).accessibilityIdentifier("sticker-\(s.id)") }
                }.padding()
            }
        }.padding(.top, 14).searchable(text: $search, prompt: "Search stickers")
    }
}

struct StickerSheet: View {
    var onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack { StickerPicker { onPick($0); dismiss() }.navigationTitle("Stickers").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } } }.presentationDetents([.medium, .large])
    }
}

/// Full text styling. Edits apply live.
struct TextPanel: View {
    @Binding var element: CanvasElement
    let canvas: CGSize
    var animated = false
    var onEnd: () -> Void
    @State private var tab = 0
    @FocusState private var typing: Bool
    private var animation: Binding<ElementAnimation> { Binding(get: { element.animation }, set: { element.animation = $0 }) }
    private var style: Binding<TextStyle> { Binding(get: { element.text ?? TextStyle() }, set: { element.text = $0; element.h = TextRenderer.unitHeight(element, canvas: canvas) }) }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("Your text", text: style.string, axis: .vertical).lineLimit(1...3).focused($typing).textFieldStyle(.roundedBorder).accessibilityIdentifier("text-field")
                if typing { Button("Done") { typing = false; onEnd() }.bold() }
            }.padding(.horizontal)
            Picker("Text options", selection: $tab) { Text("Font").tag(0); Text("Colour").tag(1); Text("Style").tag(2); Text("Spacing").tag(3); if animated { Text("Motion").tag(4) } }.pickerStyle(.segmented).padding(.horizontal)
            ScrollView { content.padding(.bottom, 10) }.frame(height: 150)
        }.padding(.top, 10)
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case 0:
            VStack(spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(FontLibrary.names, id: \.self) { n in
                    Button { style.wrappedValue.font = n; onEnd(); Haptics.select() } label: { Text(n).font(Font(FontLibrary.font(n, size: 17))).padding(.horizontal, 14).frame(height: 42).background(style.wrappedValue.font == n ? AnyShapeStyle(Theme.purple.opacity(0.25)) : AnyShapeStyle(Color.primary.opacity(0.06)), in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain)
                } }.padding(.horizontal) }
                EditSlider(title: String(localized: "Size"), value: style.size.scaled(by: 500), range: 5...150, defaultValue: 40, onEnd: onEnd).padding(.horizontal)
            }
        case 1:
            VStack(alignment: .leading, spacing: 10) {
                ColourRow(hex: Binding(get: { style.wrappedValue.colours.first ?? "FFFFFF" }, set: { if style.wrappedValue.colours.isEmpty { style.wrappedValue.colours = [$0] } else { style.wrappedValue.colours[0] = $0 } }), onPick: onEnd)
                Toggle("Gradient", isOn: Binding(get: { style.wrappedValue.colours.count > 1 }, set: { style.wrappedValue.colours = $0 ? [style.wrappedValue.colours.first ?? "8B5CF6", "EC4899"] : [style.wrappedValue.colours.first ?? "FFFFFF"]; onEnd() })).padding(.horizontal)
                if style.wrappedValue.colours.count > 1 { ColourRow(hex: Binding(get: { style.wrappedValue.colours.last ?? "EC4899" }, set: { style.wrappedValue.colours[1] = $0 }), onPick: onEnd) }
                Toggle("Background", isOn: Binding(get: { style.wrappedValue.background != nil }, set: { style.wrappedValue.background = $0 ? "000000" : nil; onEnd() })).padding(.horizontal)
                if style.wrappedValue.background != nil { ColourRow(hex: Binding(get: { style.wrappedValue.background ?? "000000" }, set: { style.wrappedValue.background = $0 }), onPick: onEnd) }
            }
        case 2:
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    toggle("bold", "Bold", style.bold); toggle("italic", "Italic", style.italic); Divider().frame(height: 24)
                    ForEach(TextStyle.Align.allCases, id: \.self) { a in icon("text.align\(a.rawValue)", LocalizedStringKey("Align \(a.rawValue)"), style.wrappedValue.align == a) { style.wrappedValue.align = a; onEnd() } }
                }
                Group {
                    EditSlider(title: String(localized: "Shadow"), value: style.shadow.scaled(by: 100), onEnd: onEnd)
                    EditSlider(title: String(localized: "Outline"), value: style.outlineWidth.scaled(by: 100), onEnd: onEnd)
                }.padding(.horizontal)
                if style.wrappedValue.outlineWidth > 0 { ColourRow(hex: style.outlineColour, onPick: onEnd) }
                EditSlider(title: String(localized: "Curve"), value: style.curve.scaled(by: 100), range: -100...100, onEnd: onEnd).padding(.horizontal)
            }
        case 3:
            VStack(spacing: 10) {
                EditSlider(title: String(localized: "Letter spacing"), value: style.tracking.scaled(by: 200), range: -20...100, onEnd: onEnd)
                EditSlider(title: String(localized: "Line spacing"), value: style.lineSpacing.scaled(by: 100), range: -20...100, onEnd: onEnd)
                EditSlider(title: String(localized: "Opacity"), value: $element.opacity.scaled(by: 100), defaultValue: 100, onEnd: onEnd)
                EditSlider(title: String(localized: "Rotation"), value: $element.rotation, range: -180...180, onEnd: onEnd)
            }.padding(.horizontal)
        default: AnimationPicker(animation: animation, onEnd: onEnd)
        }
    }
    private func toggle(_ s: String, _ l: LocalizedStringKey, _ b: Binding<Bool>) -> some View { icon(s, l, b.wrappedValue) { b.wrappedValue.toggle(); onEnd() } }
    private func icon(_ s: String, _ l: LocalizedStringKey, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.select(); act() } label: { Image(systemName: s).frame(width: 40, height: 36).background(on ? AnyShapeStyle(Theme.purple.opacity(0.3)) : AnyShapeStyle(Color.primary.opacity(0.06)), in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain).accessibilityLabel(l).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct AnimationPicker: View {
    @Binding var animation: ElementAnimation; var onEnd: () -> Void
    var body: some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) { ForEach(ElementAnimation.allCases) { a in Chip(title: a.title, active: animation == a) { animation = a; onEnd() } } }.padding(.horizontal) }
}

struct StickerPanel: View {
    @Binding var element: CanvasElement; var animated = false; var allowFace = true; var onEnd: () -> Void
    private var animation: Binding<ElementAnimation> { Binding(get: { element.animation }, set: { element.animation = $0 }) }
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                EditSlider(title: String(localized: "Opacity"), value: $element.opacity.scaled(by: 100), defaultValue: 100, onEnd: onEnd)
                EditSlider(title: String(localized: "Rotation"), value: $element.rotation, range: -180...180, onEnd: onEnd)
                if allowFace {
                    Picker("Attach to face", selection: Binding(get: { element.faceAnchor?.rawValue ?? "" }, set: { element.faceAnchor = FaceAnchor(rawValue: $0); onEnd() })) { Text("Free").tag(""); Text("Eyes").tag("eyes"); Text("Forehead").tag("forehead"); Text("Nose").tag("nose"); Text("Mouth").tag("mouth") }.pickerStyle(.segmented)
                    if element.faceAnchor != nil { Text("The sticker follows the first face in the picture.").font(.footnote).foregroundStyle(.secondary) }
                }
            }.padding(.horizontal)
            if animated { AnimationPicker(animation: animation, onEnd: onEnd).padding(.top, 8) }
        }.frame(height: 190).padding(.top, 10)
    }
}

/// Reorder, hide, delete. Top of the list is the front layer.
struct LayersSheet: View {
    @Binding var elements: [CanvasElement]; @Binding var selection: UUID?; var onCommit: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                ForEach(elements.reversed()) { e in
                    HStack {
                        Image(systemName: icon(e)).frame(width: 28); Text(name(e)).lineLimit(1); Spacer()
                        Button { edit(e.id) { $0.hidden.toggle() } } label: { Image(systemName: e.hidden ? "eye.slash" : "eye") }.buttonStyle(.borderless).accessibilityLabel(e.hidden ? "Show layer" : "Hide layer")
                    }.contentShape(Rectangle()).onTapGesture { selection = e.id; dismiss() }.listRowBackground(selection == e.id ? Theme.purple.opacity(0.15) : nil)
                }
                .onMove { from, to in var r = Array(elements.reversed()); r.move(fromOffsets: from, toOffset: to); elements = r.reversed(); onCommit() }
                .onDelete { set in var r = Array(elements.reversed()); r.remove(atOffsets: set); elements = r.reversed(); onCommit() }
            }
            .overlay { if elements.isEmpty { ContentUnavailableView("No layers yet", systemImage: "square.3.layers.3d", description: Text("Add text or stickers to build layers.")) } }
            .environment(\.editMode, .constant(.active)).navigationTitle("Layers").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }.presentationDetents([.medium, .large])
    }
    private func edit(_ id: UUID, _ f: (inout CanvasElement) -> Void) { if let i = elements.firstIndex(where: { $0.id == id }) { f(&elements[i]); onCommit() } }
    private func icon(_ e: CanvasElement) -> String { switch e.kind { case .photo, .image: "photo"; case .text: "textformat"; case .sticker: "face.smiling"; case .shape: "square.on.circle" } }
    private func name(_ e: CanvasElement) -> String { switch e.kind { case .text: e.text?.string ?? ""; case .sticker: StickerLibrary.shared.all.first { $0.id == e.sticker }?.name ?? String(localized: "Sticker"); case .photo: String(localized: "Photo"); case .image: String(localized: "Picture"); case .shape: String(localized: "Shape") } }
}

extension Binding where Value == Double {
    func scaled(by k: Double) -> Binding<Double> { Binding(get: { wrappedValue * k }, set: { wrappedValue = $0 / k }) }
}

/// Real previews of every look on the user's own picture, with favourites.
struct FilterPicker: View {
    @Binding var filterID: String?; @Binding var intensity: Double
    var source: CIImage?; var sourceKey = ""; var onEnd: () -> Void
    @Environment(AppSettings.self) private var settings
    @State private var category = "All"
    private var items: [FilterRecipe] {
        let l = FilterLibrary.shared
        switch category { case "All": return l.all; case "Favourites": return l.all.filter { settings.favouriteFilters.contains($0.id) }; default: return l.filters(in: category) }
    }
    var body: some View {
        VStack(spacing: 10) {
            if let id = filterID, let f = FilterLibrary.shared[id] {
                HStack(spacing: 14) {
                    EditSlider(title: f.name, value: $intensity, defaultValue: 100, onEnd: onEnd)
                    Button { settings.toggleFavourite(filter: id); Haptics.tap() } label: { Image(systemName: settings.favouriteFilters.contains(id) ? "heart.fill" : "heart").font(.title3).foregroundStyle(Theme.pink) }.accessibilityLabel("Favourite filter")
                }.padding(.horizontal)
            }
            ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(["All", "Favourites"] + FilterLibrary.shared.categories, id: \.self) { c in Chip(title: c, active: c == category) { category = c } } }.padding(.horizontal) }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    cell(title: String(localized: "Original"), active: filterID == nil) { filterID = nil; onEnd() } content: { let s = source; AsyncThumb(key: "f-none-\(s == nil ? "sunset" : sourceKey)") { (s ?? Samples.image("sunset")).flatMap { RenderContext.uiImage($0.fitted(longSide: 260)) } } }
                    ForEach(items) { f in cell(title: f.name, active: filterID == f.id) { if filterID != f.id { filterID = f.id; intensity = 100 }; onEnd() } content: { FilterThumb(filter: f, source: source, sourceKey: sourceKey) } }
                }.padding(.horizontal)
            }.frame(height: 104).overlay { if items.isEmpty { Text("Tap the heart on a filter to keep it here.").font(.footnote).foregroundStyle(.secondary) } }
        }.padding(.vertical, 10)
    }
    private func cell<C: View>(title: String, active: Bool, _ act: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button { Haptics.select(); act() } label: {
            VStack(spacing: 5) {
                content().frame(width: 72, height: 78).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.brand, lineWidth: active ? 3 : 0))
                Text(title).font(.caption2).lineLimit(1).frame(width: 74)
            }
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("filter-\(title)")
    }
}
