import SwiftUI
import CoreImage

extension ElementRenderer {
    /// The element alone, unrotated, for on-screen dragging. Same drawing code as the export.
    static func standalone(_ e: CanvasElement, canvas: CGSize, media: MediaStore, typed: Double = 1) -> UIImage? {
        var flat = e; flat.rotation = 0; flat.opacity = 1; flat.x = 0; flat.y = 1; flat.flipped = false; flat.hidden = false; flat.faceAnchor = nil
        guard let l = layer(flat, canvas: canvas, media: media, pose: ElementPose(typed: typed)) else { return nil }
        // Whole-pixel, origin-symmetric frame so the picture sits exactly on the element's centre.
        let hw = ceil(max(abs(l.extent.minX), abs(l.extent.maxX))), hh = ceil(max(abs(l.extent.minY), abs(l.extent.maxY)))
        guard hw > 0, hh > 0, hw < 6000, hh < 6000 else { return nil }
        let r = CGRect(x: -hw, y: -hh, width: hw * 2, height: hh * 2)
        return RenderContext.shared.createCGImage(l.composited(over: CIImage(color: .clear).cropped(to: r)), from: r, format: .RGBA8, colorSpace: RenderContext.sRGB).map { UIImage(cgImage: $0) }
    }
}

private struct ElementBitmap: View {
    let element: CanvasElement; let canvas: CGSize; let media: MediaStore; let typed: Double
    @State private var image: UIImage?
    private var key: String {
        // Everything that changes pixels, nothing that only moves them.
        var e = element; e.x = 0; e.y = 0; e.rotation = 0; e.opacity = 1; e.start = 0; e.end = nil; e.animation = .none; e.hidden = false; e.flipped = false
        let data = (try? JSONEncoder.sorted.encode(e)) ?? Data()
        return String(decoding: data, as: UTF8.self) + "\(Int(canvas.width))x\(Int(canvas.height))-\(Int(typed * Double(element.text?.string.count ?? 0)))"
    }
    var body: some View {
        let px = CGSize(width: canvas.width * 2, height: canvas.height * 2), e = element, m = media, t = typed
        ZStack { if let image { Image(uiImage: image).resizable().frame(width: image.size.width / 2, height: image.size.height / 2) } }
            .task(id: key) {
                let i = await Task.detached(priority: .userInitiated) { ElementRenderer.standalone(e, canvas: px, media: m, typed: t) }.value
                if !Task.isCancelled { image = i }
            }
    }
}
extension JSONEncoder { static let sorted: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }() }

/// Interactive layers: tap to select, drag, pinch, rotate, corner handle, duplicate, flip, delete.
struct ElementCanvas: View {
    @Binding var elements: [CanvasElement]
    @Binding var selection: UUID?
    let size: CGSize
    let media: MediaStore
    var interactive = true
    /// Photo slots of a grid collage stay put; dragging pans the picture inside instead.
    var lockedPhotos = false
    var poses: ((CanvasElement) -> ElementPose?)?
    var onCommit: () -> Void = {}
    var onDoubleTap: (CanvasElement) -> Void = { _ in }
    var onSwap: ((UUID, UUID) -> Void)?
    /// Picture-in-picture is drawn by the player underneath; only its handles belong here.
    var hideVideos = false
    @State private var start: CanvasElement?
    @State private var swapTarget: UUID?

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle()).onTapGesture { selection = nil }.allowsHitTesting(interactive && selection != nil)
            ForEach(elements) { e in
                if !e.hidden, e.faceAnchor == nil, let pose = poses.map({ $0(e) }) ?? ElementPose() { item(e, pose) }
            }
            if interactive, let e = elements.first(where: { $0.id == selection }), !e.hidden, e.faceAnchor == nil { handles(e) }
        }.frame(width: size.width, height: size.height).coordinateSpace(.named("canvas"))
    }

    private func frame(_ e: CanvasElement) -> CGSize { CGSize(width: max(e.w * size.width, 24), height: max(e.h * size.height, 24)) }
    private func isLocked(_ e: CanvasElement) -> Bool { lockedPhotos && e.kind == .photo }

    private func item(_ e: CanvasElement, _ pose: ElementPose) -> some View {
        ZStack {
            if !(hideVideos && e.isVideo) { ElementBitmap(element: e, canvas: size, media: media, typed: pose.typed).scaleEffect(x: e.flipped ? -1 : 1) }
            Color.clear.frame(width: frame(e).width, height: frame(e).height).contentShape(Rectangle())
        }
        .fixedSize().overlay { if swapTarget == e.id { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.cyan, lineWidth: 4) } }
        .scaleEffect(pose.scale).rotationEffect(.degrees(e.rotation + pose.rotation)).opacity(e.opacity * pose.opacity)
        .position(x: (e.x + pose.dx) * size.width, y: (e.y + pose.dy) * size.height)
        .onTapGesture(count: 2) { selection = e.id; onDoubleTap(e) }
        .onTapGesture { Haptics.select(); selection = selection == e.id ? nil : e.id }
        .gesture(selection == e.id ? transform(e) : nil)
        .allowsHitTesting(interactive)
        .accessibilityElement().accessibilityLabel(label(e)).accessibilityAddTraits(.isButton).accessibilityIdentifier("element-\(e.kind.rawValue)")
    }
    private func label(_ e: CanvasElement) -> String {
        switch e.kind { case .text: String(localized: "Text: \(e.text?.string ?? "")"); case .sticker: String(localized: "Sticker"); case .photo: String(localized: "Photo"); case .image: String(localized: "Picture"); case .shape: String(localized: "Shape") }
    }

    private func change(_ id: UUID, _ f: (inout CanvasElement) -> Void) { if let i = elements.firstIndex(where: { $0.id == id }) { f(&elements[i]) } }

    private func transform(_ e: CanvasElement) -> some Gesture {
        let drag = DragGesture(minimumDistance: 2, coordinateSpace: .named("canvas")).onChanged { d in
            let s = begin(e)
            if isLocked(e) {
                if let onSwap, let target = elements.last(where: { $0.kind == .photo && $0.id != e.id && hit($0, d.location) }), !hit(s, d.location) { _ = onSwap; swapTarget = target.id } else {
                    swapTarget = nil
                    let f = frame(s), px: Double = s.panX + Double(d.translation.width / max(f.width, 1)) * 2, py: Double = s.panY + Double(d.translation.height / max(f.height, 1)) * 2
                    change(e.id) { $0.panX = min(max(px, -1), 1); $0.panY = min(max(py, -1), 1) }
                }
            } else {
                let nx: Double = s.x + Double(d.translation.width / size.width), ny: Double = s.y + Double(d.translation.height / size.height)
                change(e.id) { $0.x = snap(nx); $0.y = snap(ny) }
            }
        }.onEnded { _ in if let t = swapTarget { if let s = start { change(e.id) { $0.panX = s.panX; $0.panY = s.panY } }; onSwap?(e.id, t); swapTarget = nil }; end() }
        let pinch = MagnifyGesture().onChanged { g in let s = begin(e); change(e.id) { isLocked(e) ? ($0.zoom = min(max(s.zoom * g.magnification, 1), 5)) : scale(&$0, s, g.magnification) } }.onEnded { _ in end() }
        let turn = RotateGesture().onChanged { g in guard !isLocked(e) else { return }; let s = begin(e); change(e.id) { $0.rotation = snapAngle(s.rotation + g.rotation.degrees) } }.onEnded { _ in end() }
        return drag.simultaneously(with: pinch).simultaneously(with: turn)
    }
    private func hit(_ e: CanvasElement, _ p: CGPoint) -> Bool { abs(p.x - e.x * size.width) < frame(e).width / 2 && abs(p.y - e.y * size.height) < frame(e).height / 2 }
    private func begin(_ e: CanvasElement) -> CanvasElement { if let start, start.id == e.id { return start }; start = e; return e }
    private func end() { start = nil; onCommit() }
    private func snap(_ v: Double) -> Double { abs(v - 0.5) < 0.012 ? 0.5 : min(max(v, -0.1), 1.1) }
    private func snapAngle(_ a: Double) -> Double { let q = (a / 45).rounded() * 45; return abs(a - q) < 3 ? q : a }
    private func scale(_ e: inout CanvasElement, _ s: CanvasElement, _ k0: CGFloat) {
        let k = min(max(k0, 0.04 / max(s.w, 0.01)), 3 / max(s.w, 0.01)); e.w = s.w * k; e.h = s.h * k
        if var t = s.text { t.size = min(max(s.text!.size * k, 0.01), 0.8); e.text = t }
    }

    @ViewBuilder private func handles(_ e: CanvasElement) -> some View {
        let f = frame(e), c = CGPoint(x: e.x * size.width, y: e.y * size.height), locked = isLocked(e)
        ZStack {
            RoundedRectangle(cornerRadius: 4).strokeBorder(.white, style: .init(lineWidth: 1.5, dash: [6, 4])).shadow(color: .black.opacity(0.6), radius: 1).frame(width: f.width + 12, height: f.height + 12).allowsHitTesting(false)
            if !locked {
                handle("xmark", "Delete", -1, -1, f) { elements.removeAll { $0.id == e.id }; selection = nil; onCommit() }
                handle("plus.square.on.square", "Duplicate", 1, -1, f) { var n = e; n.id = UUID(); n.x += 0.05; n.y += 0.05; elements.append(n); selection = n.id; onCommit() }
                handle("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip", -1, 1, f) { change(e.id) { $0.flipped.toggle() }; onCommit() }
                resizeHandle(e, f, c)
            }
        }.rotationEffect(.degrees(e.rotation)).position(c)
    }
    private func resizeHandle(_ e: CanvasElement, _ f: CGSize, _ c: CGPoint) -> some View {
        let drag = DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas")).onChanged { d in resize(e, from: d.startLocation - c, to: d.location - c) }.onEnded { _ in end() }
        return Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Theme.brand, in: Circle()).padding(8).contentShape(Circle())
            .offset(x: f.width / 2 + 6, y: f.height / 2 + 6).gesture(drag).accessibilityLabel("Resize and rotate")
    }
    private func resize(_ e: CanvasElement, from a: CGPoint, to b: CGPoint) {
        let s = begin(e), k: CGFloat = b.length / max(a.length, 1), turn: Double = Double(atan2(b.y, b.x) - atan2(a.y, a.x)) * 180 / .pi
        change(e.id) { scale(&$0, s, k); $0.rotation = snapAngle(s.rotation + turn) }
    }
    private func handle(_ symbol: String, _ label: LocalizedStringKey, _ sx: CGFloat, _ sy: CGFloat, _ f: CGSize, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.black).frame(width: 28, height: 28).background(.white, in: Circle()).shadow(radius: 2).padding(8) }
            .buttonStyle(.plain).offset(x: sx * (f.width / 2 + 6), y: sy * (f.height / 2 + 6)).accessibilityLabel(label)
    }
}
