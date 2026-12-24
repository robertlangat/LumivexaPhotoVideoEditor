import SwiftUI
import PhotosUI

struct PhotoEditorView: View {
    @State var model: PhotoEditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var zoomStart: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize = .zero
    @State private var comparing = false
    @State private var split: CGFloat?
    @State private var brush = BrushSettings()
    @State private var stroke: [CGPoint] = []
    @State private var showLayers = false
    @State private var showExport = false
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            canvas.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: "0B0B12")).clipped()
            panel.panelBackground()
        }
        .background(Theme.background)
        .overlay { if let b = model.busy { BusyOverlay(title: b, progress: model.progress, onCancel: model.cancel) } }
        .animation(Theme.spring, value: model.tool)
        .task { await model.load() }
        .errorAlert($model.error)
        .sheet(isPresented: $showLayers) { LayersSheet(elements: $model.state.elements, selection: $model.selection, onCommit: model.commit) }
        .fullScreenCover(isPresented: $showExport) { PhotoExportView(title: model.project.name) { try await model.fullResolution() } }
        .confirmationDialog("Reset all changes?", isPresented: $confirmReset, titleVisibility: .visible) { Button("Reset everything", role: .destructive) { model.resetAll() } } message: { Text("You can still undo this.") }
        .statusBarHidden()
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            RoundIcon(symbol: "xmark", label: "Close") { model.commit(); model.saveNow(); dismiss() }.accessibilityIdentifier("editor-close")
            Spacer()
            RoundIcon(symbol: "arrow.uturn.backward", label: "Undo") { model.undo() }.disabled(!model.history.canUndo).opacity(model.history.canUndo ? 1 : 0.35).accessibilityIdentifier("editor-undo")
            RoundIcon(symbol: "arrow.uturn.forward", label: "Redo") { model.redo() }.disabled(!model.history.canRedo).opacity(model.history.canRedo ? 1 : 0.35).accessibilityIdentifier("editor-redo")
            Menu {
                Button("Before and after slider", systemImage: "rectangle.lefthalf.inset.filled.arrow.left") { withAnimation { split = split == nil ? 0.5 : nil } }
                Button("Layers", systemImage: "square.3.layers.3d") { showLayers = true }
                Button("Fit to screen", systemImage: "arrow.down.right.and.arrow.up.left") { withAnimation { zoom = 1; pan = .zero } }
                Button("Reset all changes", systemImage: "arrow.counterclockwise", role: .destructive) { confirmReset = true }
            } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle()) }.accessibilityLabel("More")
            Spacer()
            Button { model.commit(); showExport = true } label: { Text("Export").font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Theme.brand, in: Capsule()) }.accessibilityIdentifier("editor-export")
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }

    // MARK: Canvas
    private var brushing: Bool { model.tool == .retouch || model.tool == .brush || (model.tool == .background && brush.cutActive) }

    private var canvas: some View {
        GeometryReader { g in
            let area = CGSize(width: max(g.size.width - 24, 10), height: max(g.size.height - 24, 10)), out = model.outputSize
            let k = min(area.width / out.width, area.height / out.height), size = CGSize(width: out.width * k, height: out.height * k)
            ZStack {
                if let img = model.preview {
                    ZStack {
                        Checkerboard().frame(width: size.width, height: size.height).opacity(model.state.background.mode == .transparent || model.state.strokes.contains { $0.kind == .erase } ? 1 : 0)
                        Image(decorative: comparing ? (model.before ?? img) : img, scale: 1).resizable().interpolation(.high).frame(width: size.width, height: size.height)
                            .accessibilityElement().accessibilityLabel("Edited photo").accessibilityIdentifier("editor-image")
                        if let split, let before = model.before { SplitCompare(before: before, size: size, position: Binding(get: { split }, set: { self.split = $0 })) }
                        if model.tool == .crop { CropOverlay(crop: $model.state.geometry.crop, size: size, aspect: brush.cropAspect.map { $0 / (out.width / out.height) }, onEnd: model.commit) }
                        else if !comparing && split == nil {
                            ElementCanvas(elements: $model.state.elements, selection: $model.selection, size: size, media: model.media, interactive: !brushing, onCommit: model.commit, onDoubleTap: { e in model.tool = e.kind == .text ? .text : .stickers })
                        }
                        if brushing { brushLayer(size) }
                    }
                    .scaleEffect(zoom).offset(pan)
                } else { ProgressView().tint(.white).controlSize(.large) }
            }
            .frame(width: g.size.width, height: g.size.height).contentShape(Rectangle())
            .gesture(canvasDrag, including: brushing || model.tool == .crop ? .subviews : .all)
            .simultaneousGesture(MagnifyGesture().onChanged { zoom = min(max(zoomStart * $0.magnification, 1), 8) }.onEnded { _ in zoomStart = zoom; if zoom == 1 { withAnimation { pan = .zero; panStart = .zero } } }, including: model.selection == nil && model.tool != .crop ? .all : .subviews)
            .overlay(alignment: .bottomTrailing) {
                if model.tool != .crop { Image(systemName: "circle.lefthalf.filled").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 42, height: 42).background(.black.opacity(0.5), in: Circle()).padding(12)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !comparing { comparing = true; Haptics.tap() } }.onEnded { _ in comparing = false }).accessibilityLabel("Hold to view the original").accessibilityAddTraits(.isButton).accessibilityAction { comparing.toggle() } }
            }
            .overlay(alignment: .top) { if comparing { Text("Original").font(.footnote.bold()).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.55), in: Capsule()).padding(10) } }
        }
    }
    private var canvasDrag: some Gesture {
        DragGesture(minimumDistance: 6).onChanged { d in guard zoom > 1 else { return }; pan = CGSize(width: panStart.width + d.translation.width, height: panStart.height + d.translation.height) }.onEnded { _ in panStart = pan }
    }

    private func brushLayer(_ size: CGSize) -> some View {
        let r = brush.size / 100 * 0.09 * max(size.width, size.height)
        return ZStack {
            Color.clear.contentShape(Rectangle())
            if stroke.count > 0 {
                Path { p in p.addPath(Path(RetouchEngine.smooth(stroke))) }.stroke(brush.previewColour(model.tool).opacity(0.55), style: .init(lineWidth: r * 2, lineCap: .round, lineJoin: .round))
                if model.tool == .retouch, brush.retouch == .clone, let last = stroke.last, let o = cloneOffset(size) { Circle().strokeBorder(.white, lineWidth: 2).frame(width: r * 2, height: r * 2).position(x: last.x + o.width, y: last.y + o.height) }
            }
            if let c = brush.cloneSource, model.tool == .retouch, brush.retouch == .clone, stroke.isEmpty { Image(systemName: "plus.circle").font(.title2).foregroundStyle(.white, Theme.cyan).position(x: c.x * size.width, y: c.y * size.height) }
        }
        .gesture(DragGesture(minimumDistance: 0).onChanged { d in
            if model.tool == .retouch, brush.retouch == .clone, brush.cloneSource == nil { return }
            if stroke.last.map({ $0.distance(d.location) > 2 }) ?? true { stroke.append(d.location) }
        }.onEnded { d in finishStroke(size, r, d.location) })
        .accessibilityLabel("Brush area")
    }
    private func cloneOffset(_ size: CGSize) -> CGSize? { guard let c = brush.cloneSource, let f = stroke.first else { return nil }; return CGSize(width: c.x * size.width - f.x, height: c.y * size.height - f.y) }

    private func finishStroke(_ size: CGSize, _ r: CGFloat, _ end: CGPoint) {
        defer { stroke = [] }
        let t = model.transform, unit = { (p: CGPoint) in t.toSource(CGPoint(x: p.x / size.width, y: p.y / size.height)) }
        if model.tool == .retouch, brush.retouch == .clone, brush.cloneSource == nil { brush.cloneSource = CGPoint(x: end.x / size.width, y: end.y / size.height); Haptics.firm(); return }
        guard !stroke.isEmpty else { return }
        let pts = stroke.map { UnitPoint2(unit($0)) }
        // Brush size in the original's own scale, so it matches what was drawn at any crop.
        let long = max(model.sourceSize.width, model.sourceSize.height), perPoint = t.output.width / size.width, radius = r * perPoint / t.magnification / long
        if model.tool == .retouch {
            var op = RetouchOp(kind: brush.retouch, points: pts, radius: radius)
            if let o = cloneOffset(size), let f = stroke.first { let a = unit(f), b = unit(CGPoint(x: f.x + o.width, y: f.y + o.height)); op.offset = UnitPoint2(b.x - a.x, b.y - a.y) }
            model.addRetouch(op)
        } else {
            let kind = model.tool == .background ? (brush.cutRestores ? BrushKind.restore : .erase) : brush.kind
            model.edit { $0.strokes.append(BrushStroke(kind: kind, points: pts, radius: radius, colour: brush.colour, strength: brush.strength / 100)) }
        }
    }

    // MARK: Panels
    private var panel: some View {
        VStack(spacing: 0) {
            if let id = model.selection, let i = model.state.elements.firstIndex(where: { $0.id == id }) {
                HStack { Text(model.state.elements[i].kind == .text ? "Text" : "Layer").font(.headline); Spacer(); Button("Done") { model.commit(); model.selection = nil }.bold() }.padding([.horizontal, .top])
                // Index lookups go through the id so a deletion can't leave a stale binding.
                let binding = Binding<CanvasElement>(get: { model.state.elements.first { $0.id == id } ?? CanvasElement(kind: .shape) }, set: { v in if let j = model.state.elements.firstIndex(where: { $0.id == id }) { model.state.elements[j] = v } })
                if model.state.elements[i].kind == .text { TextPanel(element: binding, canvas: model.outputSize, onEnd: model.commit) } else { StickerPanel(element: binding, onEnd: model.commit) }
            } else if let tool = model.tool {
                HStack {
                    Text(tool.title).font(.headline); Spacer()
                    Button { model.commit(); brush.cloneSource = nil; brush.cutActive = false; model.tool = nil } label: { Image(systemName: "checkmark").font(.headline).frame(width: 40, height: 32) }.accessibilityLabel("Done").accessibilityIdentifier("tool-done")
                }.padding(.horizontal).padding(.top, 8)
                PhotoToolPanel(model: model, tool: tool, brush: $brush)
            }
            if model.tool == nil && model.selection == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) { ForEach(PhotoTool.allCases) { t in ToolButton(title: t.title, symbol: t.symbol) { model.tool = t } } }.padding(.horizontal, 10).padding(.vertical, 12)
                }
            }
        }
    }
}

struct BrushSettings {
    var size = 35.0
    var strength = 60.0
    var kind = BrushKind.light
    var colour = "EC4899"
    var retouch = RetouchKind.remove
    var cloneSource: CGPoint?
    var cutActive = false
    var cutRestores = false
    var cropAspect: Double?
    func previewColour(_ t: PhotoTool?) -> Color { t == .brush && (kind == .draw || kind == .neon) ? Color(hex: colour) : (t == .background && cutRestores ? .green : Theme.pink) }
}

struct Checkerboard: View {
    var body: some View { Canvas { c, s in let n: CGFloat = 12; for y in 0...Int(s.height / n) { for x in 0...Int(s.width / n) { c.fill(Path(CGRect(x: CGFloat(x) * n, y: CGFloat(y) * n, width: n, height: n)), with: .color((x + y) % 2 == 0 ? Color(white: 0.92) : Color(white: 0.78))) } } }.accessibilityHidden(true) }
}

struct SplitCompare: View {
    let before: CGImage; let size: CGSize; @Binding var position: CGFloat
    var body: some View {
        ZStack(alignment: .leading) {
            Image(decorative: before, scale: 1).resizable().frame(width: size.width, height: size.height).mask(alignment: .leading) { Rectangle().frame(width: size.width * position) }
            Rectangle().fill(.white).frame(width: 2, height: size.height).offset(x: size.width * position - 1)
            Image(systemName: "arrow.left.and.right").font(.footnote.bold()).foregroundStyle(.black).frame(width: 36, height: 36).background(.white, in: Circle()).shadow(radius: 4).offset(x: size.width * position - 18)
            VStack { HStack { tag("Before"); Spacer(); tag("After") }; Spacer() }.padding(8)
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { position = min(max($0.location.x / size.width, 0), 1) })
        .accessibilityElement(children: .ignore).accessibilityLabel("Before and after").accessibilityValue(Text(position, format: .percent)).accessibilityAdjustableAction { position = min(max(position + ($0 == .increment ? 0.1 : -0.1), 0), 1) }
    }
    private func tag(_ t: LocalizedStringKey) -> some View { Text(t).font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.5), in: Capsule()) }
}

struct CropOverlay: View {
    @Binding var crop: UnitRect; let size: CGSize; let aspect: Double?; var onEnd: () -> Void   // aspect in unit space
    @State private var start: UnitRect?
    var body: some View {
        let r = CGRect(x: crop.x * size.width, y: crop.y * size.height, width: crop.w * size.width, height: crop.h * size.height)
        ZStack {
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRect(r) }.fill(.black.opacity(0.55), style: FillStyle(eoFill: true)).allowsHitTesting(false)
            Path { p in for i in 1...2 { let t = CGFloat(i) / 3; p.move(to: CGPoint(x: r.minX + r.width * t, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * t, y: r.maxY)); p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * t)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * t)) } }.stroke(.white.opacity(0.5), lineWidth: 0.7).allowsHitTesting(false)
            Rectangle().strokeBorder(.white, lineWidth: 1.5).contentShape(Rectangle()).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                .gesture(DragGesture().onChanged { d in let s = begin(); crop.x = min(max(s.x + d.translation.width / size.width, 0), 1 - s.w); crop.y = min(max(s.y + d.translation.height / size.height, 0), 1 - s.h) }.onEnded { _ in start = nil; onEnd() })
                .accessibilityLabel("Crop area")
            ForEach(0..<4, id: \.self) { i in
                let right = i % 2 == 1, bottom = i > 1
                Circle().fill(.white).frame(width: 18, height: 18).shadow(radius: 3).padding(13).contentShape(Rectangle()).position(x: right ? r.maxX : r.minX, y: bottom ? r.maxY : r.minY)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in resize(d.translation, right, bottom) }.onEnded { _ in start = nil; onEnd() }).accessibilityHidden(true)
            }
        }.frame(width: size.width, height: size.height)
    }
    private func begin() -> UnitRect { if let start { return start }; start = crop; return crop }
    private func resize(_ t: CGSize, _ right: Bool, _ bottom: Bool) {
        let s = begin(), dx = t.width / size.width, dy = t.height / size.height
        let ax = right ? s.x : s.x + s.w, ay = bottom ? s.y : s.y + s.h                     // fixed corner
        var w = max(right ? s.w + dx : s.w - dx, 0.06), h = max(bottom ? s.h + dy : s.h - dy, 0.06)
        if let aspect { h = w / aspect }
        w = min(w, right ? 1 - ax : ax); h = min(h, bottom ? 1 - ay : ay)
        if let aspect { if w / h > aspect { w = h * aspect } else { h = w / aspect } }
        crop = UnitRect(x: right ? ax : ax - w, y: bottom ? ay : ay - h, w: w, h: h)
    }
}
