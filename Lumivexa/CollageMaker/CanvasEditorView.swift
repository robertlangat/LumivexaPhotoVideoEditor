import SwiftUI
import PhotosUI

/// Editor for collages and templates.
struct CanvasEditorView: View {
    @State var model: CanvasEditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab?
    @State private var picks: [PhotosPickerItem] = []; @State private var picking = false; @State private var replacing: UUID?
    @State private var layers = false; @State private var export = false; @State private var bgImage: UIImage?
    @State private var customW = ""; @State private var customH = ""
    enum Tab: String, CaseIterable, Identifiable { case layout, style, size, background, filters, text, stickers; var id: String { rawValue }
        var title: String { switch self { case .layout: String(localized: "Layout"); case .style: String(localized: "Spacing"); case .size: String(localized: "Size"); case .background: String(localized: "Background"); case .filters: String(localized: "Filters"); case .text: String(localized: "Text"); case .stickers: String(localized: "Stickers") } }
        var symbol: String { switch self { case .layout: "square.grid.2x2"; case .style: "square.inset.filled"; case .size: "aspectratio"; case .background: "paintpalette"; case .filters: "camera.filters"; case .text: "textformat"; case .stickers: "face.dashed" } } }

    var body: some View {
        VStack(spacing: 0) {
            top; canvas; panel.panelBackground()
        }
        .background(Theme.background).statusBarHidden()
        .photosPicker(isPresented: $picking, selection: $picks, maxSelectionCount: replacing == nil ? max(1, 20 - model.doc.photoSlots.filter { $0.file != nil }.count) : 1, matching: replacing == nil ? .images : .any(of: [.images, .videos]))
        .onChange(of: picks) { _, p in if !p.isEmpty { picks = []; Task { await load(p) } } }
        .sheet(isPresented: $layers) { LayersSheet(elements: $model.doc.elements, selection: $model.selection, onCommit: model.commit) }
        .fullScreenCover(isPresented: $export) {
            if model.hasVideo { CanvasVideoExportView(doc: model.doc, media: model.media) } else { PhotoExportView(title: model.project.name) { try await model.fullResolution() } }
        }
        .overlay { if let b = model.busy { BusyOverlay(title: b) } }
        .errorAlert($model.error)
        .task(id: model.doc.background) { let d = model.doc, m = model.media; bgImage = await Task.detached { RenderContext.uiImage(CanvasRenderer.background(d.background, size: CGSize(width: d.width / 2, height: d.height / 2), media: m)) }.value }
        .onChange(of: model.selection) { if model.selection != nil { tab = nil } }
        .task { if model.isCollage && model.doc.photoSlots.allSatisfy({ $0.file == nil }) { picking = true } }
    }

    private var top: some View {
        HStack(spacing: 6) {
            RoundIcon(symbol: "xmark", label: "Close") { model.commit(); Task { await model.saveNow(); dismiss() } }.accessibilityIdentifier("editor-close"); Spacer()
            RoundIcon(symbol: "arrow.uturn.backward", label: "Undo") { model.undo() }.disabled(!model.history.canUndo).opacity(model.history.canUndo ? 1 : 0.35)
            RoundIcon(symbol: "arrow.uturn.forward", label: "Redo") { model.redo() }.disabled(!model.history.canRedo).opacity(model.history.canRedo ? 1 : 0.35)
            RoundIcon(symbol: "square.3.layers.3d", label: "Layers") { layers = true }; Spacer()
            Button { model.commit(); model.selection = nil; export = true } label: { Text("Export").font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Theme.brand, in: Capsule()) }.accessibilityIdentifier("editor-export")
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }
    private var canvas: some View {
        GeometryReader { g in
            let d = model.doc, k = min((g.size.width - 28) / d.width, (g.size.height - 28) / d.height), size = CGSize(width: d.width * k, height: d.height * k)
            ZStack {
                Color(hex: "0B0B12").opacity(0.06).onTapGesture { model.selection = nil }
                ZStack {
                    background(size)
                    ElementCanvas(elements: $model.doc.elements, selection: $model.selection, size: size, media: model.media, lockedPhotos: model.isGrid || !model.isCollage, onCommit: model.commit,
                                  onDoubleTap: { e in if e.kind == .photo { replacing = e.id; picking = true } }, onSwap: model.swap)
                }.frame(width: size.width, height: size.height).clipped().shadow(color: .black.opacity(0.25), radius: 16, y: 6)
            }.frame(width: g.size.width, height: g.size.height)
        }.frame(maxHeight: .infinity).clipped()
    }
    @ViewBuilder private func background(_ size: CGSize) -> some View {
        let b = model.doc.background
        switch b.kind {
        case .colour: Color(hex: b.colours.first ?? "FFFFFF")
        case .clear: Checkerboard()
        case .gradient, .image: if let bgImage { Image(uiImage: bgImage).resizable().frame(width: size.width, height: size.height) } else { Color.white }
        }
    }

    @ViewBuilder private var panel: some View {
        if let e = model.selected {
            let binding = Binding<CanvasElement>(get: { model.selected ?? e }, set: { v in model.editSelected { $0 = v } })
            HStack { Text(e.kind == .photo ? "Photo" : e.kind == .text ? "Text" : "Layer").font(.headline); Spacer(); Button("Done") { model.commit(); model.selection = nil }.bold() }.padding([.horizontal, .top])
            switch e.kind {
            case .text: TextPanel(element: binding, canvas: model.doc.size, onEnd: model.commit)
            case .photo: photoPanel(binding)
            case .shape: VStack { ColourRow(hex: Binding(get: { e.colours.first ?? "FFFFFF" }, set: { c in model.editSelected { if $0.colours.isEmpty { $0.colours = [c] } else { $0.colours[0] = c } } }), onPick: model.commit); StickerPanel(element: binding, allowFace: false, onEnd: model.commit) }
            default: StickerPanel(element: binding, allowFace: false, onEnd: model.commit)
            }
        } else if let tab {
            HStack { Text(tab.title).font(.headline); Spacer(); Button { model.commit(); self.tab = nil } label: { Image(systemName: "checkmark").font(.headline).frame(width: 40, height: 32) }.accessibilityLabel("Done") }.padding(.horizontal).padding(.top, 8)
            tabPanel(tab).padding(.bottom, 10)
        } else {
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) {
                ToolButton(title: String(localized: "Add Photos"), symbol: "photo.badge.plus") { replacing = nil; picking = true }
                ForEach(Tab.allCases.filter { model.isCollage || ($0 != .layout && $0 != .style) }) { t in ToolButton(title: t.title, symbol: t.symbol) { withAnimation(Theme.spring) { tab = t } } }
            }.padding(.horizontal, 10).padding(.vertical, 12) }
        }
    }

    @State private var photoTab = 0
    private func photoPanel(_ e: Binding<CanvasElement>) -> some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) {
                ToolButton(title: String(localized: "Replace"), symbol: "arrow.triangle.2.circlepath") { replacing = e.wrappedValue.id; picking = true }
                ToolButton(title: String(localized: "Filter"), symbol: "camera.filters", active: photoTab == 1) { photoTab = 1 }
                ToolButton(title: String(localized: "Shape"), symbol: "square.on.circle", active: photoTab == 2) { photoTab = 2 }
                ToolButton(title: String(localized: "Border"), symbol: "square.dashed", active: photoTab == 3) { photoTab = 3 }
                ToolButton(title: String(localized: "Zoom"), symbol: "plus.magnifyingglass", active: photoTab == 0) { photoTab = 0 }
                ToolButton(title: String(localized: "Flip"), symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right") { model.editSelected { $0.flipped.toggle() }; model.commit() }
                ToolButton(title: String(localized: "Delete"), symbol: "trash") { model.removeSelected() }
            }.padding(.horizontal, 10) }
            Group {
                switch photoTab {
                case 1: filterStrip(e.wrappedValue.filterID) { id in model.editSelected { $0.filterID = id }; model.commit() }
                case 2: ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(ElementShape.allCases.filter { $0 != .line }, id: \.self) { s in Chip(title: s.rawValue.capitalized, active: e.wrappedValue.shape == s) { model.editSelected { $0.shape = s }; model.commit() } } }.padding(.horizontal) }
                    EditSlider(title: String(localized: "Corner"), value: e.corner.scaled(by: 100), onEnd: model.commit).padding(.horizontal)
                case 3: EditSlider(title: String(localized: "Border"), value: e.borderWidth.scaled(by: 1000), range: 0...60, onEnd: model.commit).padding(.horizontal); ColourRow(hex: e.borderColour, onPick: model.commit)
                default: EditSlider(title: String(localized: "Zoom"), value: e.zoom.scaled(by: 100), range: 100...500, defaultValue: 100, format: { "\(Int($0))%" }, onEnd: model.commit).padding(.horizontal)
                    Text(model.isGrid ? "Drag to move the picture. Drag onto another cell to swap." : "Double-tap a picture to replace it.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(.vertical, 10)
    }
    private func filterStrip(_ active: String?, _ pick: @escaping (String?) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 10) {
            Button { pick(nil) } label: { VStack { Image(systemName: "circle.slash").frame(width: 64, height: 64).background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12)); Text("None").font(.caption2) } }.buttonStyle(.plain)
            ForEach(FilterLibrary.shared.all) { f in Button { Haptics.select(); pick(f.id) } label: { VStack { FilterThumb(filter: f).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.brand, lineWidth: active == f.id ? 3 : 0)); Text(f.name).font(.caption2).lineLimit(1).frame(width: 66) } }.buttonStyle(.plain) }
        }.padding(.horizontal) }.frame(height: 92)
    }

    @ViewBuilder private func tabPanel(_ t: Tab) -> some View {
        switch t {
        case .layout:
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 12) {
                Button { model.edit { CollageLibrary.scatter(&$0) } } label: { VStack { Image(systemName: "rectangle.on.rectangle.angled").font(.title2).frame(width: 62, height: 62).background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12)); Text("Freestyle").font(.caption2) } }.buttonStyle(.plain)
                ForEach(CollageLibrary.layouts(for: max(2, model.doc.photoSlots.count))) { l in
                    Button { Haptics.select(); model.edit { d in for i in d.elements.indices where d.elements[i].kind == .photo { d.elements[i].borderWidth = 0 }; CollageLibrary.apply(l, to: &d) } } label: { LayoutIcon(layout: l).frame(width: 62, height: 62).padding(4).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.purple, lineWidth: model.doc.collage?.layoutID == l.id ? 3 : 0)) }.buttonStyle(.plain).accessibilityLabel("Layout \(l.id)")
                }
            }.padding(.horizontal) }
        case .style:
            VStack {
                let s = Binding(get: { model.doc.collage ?? .init() }, set: { v in model.doc.collage = v; if !v.freestyle, let l = CollageLibrary[v.layoutID] { CollageLibrary.apply(l, to: &model.doc) } else { for i in model.doc.elements.indices where model.doc.elements[i].kind == .photo { model.doc.elements[i].corner = v.corner } } })
                if model.isGrid { EditSlider(title: String(localized: "Spacing"), value: s.spacing.scaled(by: 1000), range: 0...80, defaultValue: 20, onEnd: model.commit) }
                EditSlider(title: String(localized: "Rounded corners"), value: s.corner.scaled(by: 100), onEnd: model.commit)
                EditSlider(title: String(localized: "Border"), value: Binding(get: { (model.doc.photoSlots.first?.borderWidth ?? 0) * 1000 }, set: { v in for i in model.doc.elements.indices where model.doc.elements[i].kind == .photo { model.doc.elements[i].borderWidth = v / 1000 } }), range: 0...50, onEnd: model.commit)
            }.padding(.horizontal)
        case .size:
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(SocialPreset.all) { p in Button { model.resize(width: p.w, height: p.h) } label: { VStack(spacing: 6) { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.brand, lineWidth: 2).aspectRatio(p.w / p.h, contentMode: .fit).frame(width: 40, height: 40); Text(p.id).font(.caption2).multilineTextAlignment(.center).lineLimit(2) }.frame(width: 78, height: 82).background(model.doc.width == p.w && model.doc.height == p.h ? Theme.purple.opacity(0.18) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain) } }.padding(.horizontal) }
                HStack { TextField("Width", text: $customW).keyboardType(.numberPad); Text("×"); TextField("Height", text: $customH).keyboardType(.numberPad); Button("Apply") { if let w = Double(customW), let h = Double(customH), (64...8192).contains(w), (64...8192).contains(h) { model.resize(width: w, height: h) } else { model.error = .exportFailed(String(localized: "Use a width and height between 64 and 8192 pixels.")) } } }.textFieldStyle(.roundedBorder).padding(.horizontal)
            }
        case .background:
            VStack(spacing: 10) {
                ColourRow(hex: Binding(get: { model.doc.background.colours.first ?? "FFFFFF" }, set: { model.doc.background = .init(colours: [$0]) }), onPick: model.commit)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) {
                    ForEach([["8B5CF6", "EC4899"], ["06B6D4", "8B5CF6"], ["FDE68A", "F472B6"], ["FFECD2", "FCB69F"], ["A1C4FD", "C2E9FB"], ["D4FC79", "96E6A1"], ["1E1B4B", "7C3AED"], ["F5F7FA", "C3CFE2"], ["FF7E5F", "FEB47B"]], id: \.self) { c in Button { model.edit { $0.background = .init(kind: .gradient, colours: c, angle: 60) }; Haptics.select() } label: { RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: c.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)).frame(width: 52, height: 52) }.buttonStyle(.plain).accessibilityLabel("Gradient background") }
                    ForEach(Samples.names.prefix(8), id: \.self) { n in Button { model.edit { $0.background = .init(kind: .image, imageFile: "sample:" + n) } } label: { AsyncThumb(key: "bg-\(n)") { Samples.image(n).flatMap { RenderContext.uiImage($0.fitted(longSide: 160)) } }.frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain).accessibilityLabel("\(n) background") }
                }.padding(.horizontal) }
                BackgroundPhotoButton { d in do { let n = try model.media.importImage(d); model.edit { $0.background = .init(kind: .image, imageFile: n) } } catch { model.error = error.asAppError } }
            }
        case .filters: filterStrip(model.doc.photoSlots.first?.filterID) { id in model.edit { d in for i in d.elements.indices where d.elements[i].kind == .photo { d.elements[i].filterID = id } } }
        case .text: GradientButton(title: "Add text", symbol: "plus") { var e = CanvasElement.text(String(localized: "Your text")); e.text?.colours = ["1E1B4B"]; e.text?.shadow = 0; e.h = TextRenderer.unitHeight(e, canvas: model.doc.size); model.add(e) }.padding()
        case .stickers: StickerPicker { model.add(.sticker($0, canvas: model.doc.size)) }.frame(height: 260)
        }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        model.busy = String(localized: "Adding…"); defer { model.busy = nil; replacing = nil }
        do {
            if let id = replacing, let item = items.first {
                if item.isVideo { guard let m = try await item.loadTransferable(type: PickedMovie.self) else { throw AppError.unreadableMedia }; model.replace(id, with: try model.media.importFile(m.url, prefix: "clip"), isVideo: true); try? FileManager.default.removeItem(at: m.url) }
                else { guard let d = try await item.loadTransferable(type: Data.self) else { throw AppError.unreadableMedia }; model.replace(id, with: try model.media.importImage(d), isVideo: false) }
                return
            }
            var files: [String] = []
            for i in items { if let d = try await i.loadTransferable(type: Data.self) { files.append(try model.media.importImage(d)) } }
            model.addPhotos(files)
        } catch { model.error = error.asAppError }
    }
}

struct BackgroundPhotoButton: View {
    var onData: (Data) -> Void; @State private var item: PhotosPickerItem?
    var body: some View { PhotosPicker(selection: $item, matching: .images) { Label("Use a photo", systemImage: "photo").font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 38).background(Color.primary.opacity(0.08), in: Capsule()) }.onChange(of: item) { _, i in guard let i else { return }; item = nil; Task { if let d = try? await i.loadTransferable(type: Data.self) { onData(d) } } } }
}
struct LayoutIcon: View { let layout: CollageLayout
    var body: some View { GeometryReader { g in ForEach(layout.rects.indices, id: \.self) { i in let r = layout.rects[i]; RoundedRectangle(cornerRadius: 2.5).fill(Theme.brand.opacity(0.85)).frame(width: max(r.w * g.size.width - 3, 1), height: max(r.h * g.size.height - 3, 1)).position(x: (r.x + r.w / 2) * g.size.width, y: (r.y + r.h / 2) * g.size.height) } } }
}
