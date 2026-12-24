import SwiftUI
import AVFoundation

/// Clips, overlays and sound on one zoomable, scrollable time axis.
struct ClipTimeline: View {
    @Bindable var model: VideoEditorModel
    var onTransition: (UUID) -> Void
    @State private var scale: CGFloat = 48          // points per second
    @State private var scaleStart: CGFloat = 48
    @State private var trimming: VideoClip?
    @State private var movingItem: (UUID, Double, Double)?   // id, start, end at gesture start
    @State private var dropTarget: UUID?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) { ruler; clips; overlays; sounds }
                    .padding(.horizontal, 20).padding(.vertical, 6).frame(minWidth: CGFloat(model.state.duration) * scale + 240, alignment: .leading)
                    .overlay(alignment: .topLeading) { playhead }
            }
            .simultaneousGesture(MagnifyGesture().onChanged { scale = min(max(scaleStart * $0.magnification, 8), 260) }.onEnded { _ in scaleStart = scale })
            .onChange(of: Int(model.time * 2)) { if model.playing { withAnimation(.linear(duration: 0.4)) { proxy.scrollTo(Int(model.time), anchor: .center) } } }
        }.background(Color.primary.opacity(0.04)).coordinateSpace(.named("timeline"))
    }
    private func x(_ t: Double) -> CGFloat { CGFloat(t) * scale }

    private var ruler: some View {
        let step = scale > 120 ? 1 : scale > 40 ? 2 : scale > 18 ? 5 : 10, n = Int(model.state.duration) + 2
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) { ForEach(0..<max(n, 1), id: \.self) { i in ZStack(alignment: .topLeading) { Color.clear; Rectangle().fill(.secondary).frame(width: 1, height: i % step == 0 ? 9 : 4); if i % step == 0 { Text("\(i)s").font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary).fixedSize().offset(x: 4) } }.frame(width: scale, height: 18).id(i) } }
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { d in model.scrubbing = true; if model.playing { model.togglePlay() }; model.seek(Double(d.location.x / scale)) }.onEnded { _ in model.scrubbing = false }).accessibilityHidden(true)
    }
    private var playhead: some View {
        VStack(spacing: 0) { Capsule().fill(Theme.pink).frame(width: 12, height: 16); Rectangle().fill(Theme.pink).frame(width: 2) }
            .frame(width: 30).contentShape(Rectangle()).offset(x: 20 + x(model.time) - 15)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline")).onChanged { d in
                if movingItem == nil { movingItem = (UUID(), model.time, 0); model.scrubbing = true; if model.playing { model.togglePlay() } }
                model.seek(movingItem!.1 + Double(d.translation.width / scale))
            }.onEnded { _ in movingItem = nil; model.scrubbing = false })
            .accessibilityElement().accessibilityLabel("Playhead").accessibilityValue(String(format: "%.1f seconds", model.time)).accessibilityAdjustableAction { model.seek(model.time + ($0 == .increment ? 0.5 : -0.5)) }.accessibilityIdentifier("playhead")
    }

    private var clips: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 58)
            ForEach(model.state.segments, id: \.index) { s in
                let c = model.state.clips[s.index], sel = model.selection == .clip(c.id), w = max(x(s.duration), 14)
                ClipStrip(clip: c, url: model.media.url(c.activeFile), width: w)
                    .frame(width: w, height: 54).clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(sel ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(dropTarget == c.id ? Theme.cyan : .white.opacity(0.35)), lineWidth: sel || dropTarget == c.id ? 3 : 1))
                    .overlay(alignment: .bottomLeading) { HStack(spacing: 4) { if c.speed != 1 { Text("\(c.speed.formatted())×") }; if c.isReversed { Image(systemName: "backward.fill") }; if c.isMuted { Image(systemName: "speaker.slash.fill") } }.font(.system(size: 9, weight: .bold)).foregroundStyle(.white).padding(4).shadow(radius: 2) }
                    .onTapGesture { Haptics.select(); model.selection = sel ? nil : .clip(c.id) }
                    .draggable(c.id.uuidString) { ClipStrip(clip: c, url: model.media.url(c.activeFile), width: 80).frame(width: 80, height: 54).clipShape(RoundedRectangle(cornerRadius: 9)) }
                    .dropDestination(for: String.self) { ids, at in
                        guard let id = ids.first.flatMap(UUID.init), id != c.id else { return false }
                        model.edit { p in let after = at.x > w / 2; let i = p.clips.firstIndex { $0.id == c.id } ?? 0; p.move(id, before: after ? (i + 1 < p.clips.count ? p.clips[i + 1].id : nil) : c.id) }; Haptics.firm(); return true
                    } isTargeted: { dropTarget = $0 ? c.id : (dropTarget == c.id ? nil : dropTarget) }
                    .overlay { if sel { HStack(spacing: 0) { trimHandle(c, true); Spacer(minLength: 0); trimHandle(c, false) } } }
                    .offset(x: x(s.start), y: 2).zIndex(sel ? 1 : 0)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Clip \(s.index + 1)").accessibilityValue(String(format: "%.1f seconds", s.duration)).accessibilityAddTraits(sel ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("clip-\(s.index)")
                    .accessibilityAction(named: "Move earlier") { if s.index > 0 { let t = model.state.clips[s.index - 1].id; model.edit { $0.move(c.id, before: t) } } }
                    .accessibilityAction(named: "Move later") { model.edit { $0.move(c.id, before: s.index + 2 < $0.clips.count ? $0.clips[s.index + 2].id : nil) } }
                if s.index < model.state.clips.count - 1 {
                    Button { Haptics.tap(); onTransition(c.id) } label: { Image(systemName: c.transition.kind == .none ? "plus" : c.transition.kind.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.black).frame(width: 22, height: 22).background(.white, in: RoundedRectangle(cornerRadius: 6)).shadow(radius: 2) }.buttonStyle(.plain).offset(x: x(s.end - s.overlap / 2) - 11, y: 18).zIndex(2).accessibilityLabel("Transition after clip \(s.index + 1)").accessibilityIdentifier("transition-\(s.index)")
                }
            }
        }
    }
    private func trimHandle(_ c: VideoClip, _ leading: Bool) -> some View {
        Capsule().fill(.white).frame(width: 4, height: 22).frame(width: 18, height: 54).background(Theme.purple).contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("timeline")).onChanged { d in
                let s = trimming ?? c; trimming = s; var dt = Double(d.translation.width / scale) * s.speed
                // A reversed clip shows the end of the source first.
                let front = leading != s.isReversed; if s.isReversed { dt = -dt }
                model.editClip { if front { $0.trimStart = min(max(s.trimStart + dt, 0), s.trimEnd - 0.1 * s.speed) } else { $0.trimEnd = max(min(s.trimEnd + dt, s.length), s.trimStart + 0.1 * s.speed) } }
            }.onEnded { _ in trimming = nil; model.commit(); Haptics.tap() })
            .accessibilityLabel(leading ? "Trim start" : "Trim end")
    }

    private var overlays: some View { VStack(alignment: .leading, spacing: 4) { ForEach(model.state.overlays) { e in
        let end = e.end ?? model.state.duration, sel = model.selection == .overlay(e.id)
        bar(icon(e), title(e), e.kind == .text ? Theme.purple : e.kind == .sticker ? Theme.pink : Theme.cyan, sel, e.id, e.start, end) { id, a, b in if let i = model.state.overlays.firstIndex(where: { $0.id == id }) { model.state.overlays[i].start = a; model.state.overlays[i].end = b } } select: { model.selection = sel ? nil : .overlay(e.id); if !sel, model.time < e.start || model.time > end { model.seek(e.start + min(0.7, (end - e.start) / 2)) } }
    } } }
    private var sounds: some View { VStack(alignment: .leading, spacing: 4) { ForEach(model.state.audio) { a in
        let sel = model.selection == .audio(a.id)
        bar(a.source == .voice ? "mic.fill" : "music.note", a.name, .green, sel, a.id, a.start, a.end, limit: a.length - a.trimStart) { id, s, e in if let i = model.state.audio.firstIndex(where: { $0.id == id }) { model.state.audio[i].start = s; model.state.audio[i].duration = min(e - s, a.length - a.trimStart) } } select: { model.selection = sel ? nil : .audio(a.id) }
    } } }
    private func icon(_ e: CanvasElement) -> String { e.isVideo ? "pip" : e.kind == .text ? "textformat" : e.kind == .sticker ? "face.smiling" : "photo" }
    private func title(_ e: CanvasElement) -> String { e.kind == .text ? e.text?.string ?? "" : e.kind == .sticker ? String(localized: "Sticker") : String(localized: "Picture") }

    private func bar(_ symbol: String, _ name: String, _ colour: Color, _ sel: Bool, _ id: UUID, _ start: Double, _ end: Double, limit: Double = .infinity, update: @escaping (UUID, Double, Double) -> Void, select: @escaping () -> Void) -> some View {
        let w = max(x(end - start), 22), total = model.state.duration
        func edge(_ leading: Bool) -> some View {
            Rectangle().fill(.white.opacity(0.85)).frame(width: 3, height: 14).frame(width: 16, height: 26).contentShape(Rectangle()).highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("timeline")).onChanged { d in
                let s = movingItem ?? (id, start, end); movingItem = s; let dt = Double(d.translation.width / scale)
                leading ? update(id, min(max(s.1 + dt, max(0, s.2 - limit)), s.2 - 0.2), s.2) : update(id, s.1, max(min(s.2 + dt, max(total, s.2), s.1 + limit), s.1 + 0.2))
            }.onEnded { _ in movingItem = nil; model.commit() })
        }
        return HStack(spacing: 5) { Image(systemName: symbol); Text(name).lineLimit(1); Spacer(minLength: 0) }.font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).padding(.leading, sel ? 18 : 8).frame(width: w, height: 26).background(colour.opacity(sel ? 1 : 0.7), in: RoundedRectangle(cornerRadius: 7)).clipped()
            .overlay { if sel { RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 1.5); HStack(spacing: 0) { edge(true); Spacer(minLength: 0); edge(false) } } }
            .onTapGesture { Haptics.select(); select() }
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("timeline")).onChanged { d in let s = movingItem ?? (id, start, end); movingItem = s; let a = min(max(s.1 + Double(d.translation.width / scale), 0), max(total - 0.2, 0)); update(id, a, a + s.2 - s.1) }.onEnded { _ in movingItem = nil; model.commit() }, including: sel ? .all : .subviews)
            .offset(x: x(start)).accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(sel ? [.isButton, .isSelected] : .isButton)
    }
}

struct ClipStrip: View {
    let clip: VideoClip; let url: URL; let width: CGFloat
    var body: some View {
        let n = max(1, min(Int((width / 48).rounded(.up)), 60)), step = clip.sourceDuration / Double(n), u = url
        HStack(spacing: 0) { ForEach(0..<n, id: \.self) { i in
            let t = ((clip.activeStart + (Double(i) + 0.5) * step) * 2).rounded() / 2   // half-second grid keeps thumbnails cached while trimming
            AsyncThumb(key: "v-\(u.lastPathComponent)-\(t)") { let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 160, height: 160); return (try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil)).map { UIImage(cgImage: $0) } }.frame(width: width / CGFloat(n), height: 54).clipped()
        } }
    }
}
