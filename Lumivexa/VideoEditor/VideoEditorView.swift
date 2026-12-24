import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers

/// A copy of the picked movie in our own temporary folder.
struct PickedMovie: Transferable { let url: URL
    static var transferRepresentation: some TransferRepresentation { FileRepresentation(importedContentType: .movie) { r in let u = Files.temp(r.file.pathExtension.isEmpty ? "mov" : r.file.pathExtension); try FileManager.default.copyItem(at: r.file, to: u); return PickedMovie(url: u) } } }
extension PhotosPickerItem { var isVideo: Bool { supportedContentTypes.contains { $0.conforms(to: .movie) } } }

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class Host: UIView { override static var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> Host { let v = Host(); (v.layer as! AVPlayerLayer).player = player; (v.layer as! AVPlayerLayer).videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: Host, context: Context) {}
}

struct VideoEditorView: View {
    @State var model: VideoEditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var picks: [PhotosPickerItem] = []; @State private var use = Use.clips; @State private var picking = false; @State private var importAudio = false
    @State private var tool: Tool?; @State private var stickers = false; @State private var layers = false; @State private var export = false; @State private var cutStart: Double?
    enum Use { case clips, picture, inset, extract }
    enum Tool: String, Identifiable { case transition, speed, volume, filters, adjust, beauty, makeup, effects, crop, canvas, fades, audio, background; var id: String { rawValue } }

    var body: some View {
        VStack(spacing: 0) {
            top; preview; transport; ClipTimeline(model: model, onTransition: { id in model.selection = .clip(id); tool = .transition }).frame(height: 196); panel.panelBackground()
        }
        .background(Theme.background).statusBarHidden()
        .overlay { if let b = model.busy { BusyOverlay(title: b, progress: model.progress, onCancel: model.cancelJob) } }
        .errorAlert($model.error)
        .photosPicker(isPresented: $picking, selection: $picks, maxSelectionCount: use == .clips ? 20 : 1, matching: use == .clips ? .any(of: [.videos, .images]) : use == .picture ? .images : .videos)
        .onChange(of: picks) { _, p in if !p.isEmpty { picks = []; Task { await load(p) } } }
        .fileImporter(isPresented: $importAudio, allowedContentTypes: [.audio]) { r in switch r { case .success(let u): model.addAudio(u, name: u.deletingPathExtension().lastPathComponent, source: .imported); case .failure(let e): model.error = e.asAppError } }
        .sheet(isPresented: $stickers) { StickerSheet { model.addOverlay(.sticker($0, canvas: model.renderSize)) } }
        .sheet(isPresented: $layers) { LayersSheet(elements: $model.state.overlays, selection: $model.overlayID, onCommit: model.commit) }
        .fullScreenCover(isPresented: $export) { VideoExportView(project: model.state, media: model.media) }
        .task { if model.state.clips.isEmpty { if model.busy == nil { use = .clips; picking = true } } else { await model.rebuild() } }
        .onChange(of: phase) { _, p in if p != .active { if model.recording { model.stopVoice() }; if model.playing { model.togglePlay() }; model.commit() } }
        .onChange(of: model.selection) { tool = nil }
    }

    private var top: some View {
        HStack(spacing: 6) {
            RoundIcon(symbol: "xmark", label: "Close") { model.close(); dismiss() }.accessibilityIdentifier("editor-close"); Spacer()
            RoundIcon(symbol: "arrow.uturn.backward", label: "Undo") { model.undo() }.disabled(!model.history.canUndo).opacity(model.history.canUndo ? 1 : 0.35)
            RoundIcon(symbol: "arrow.uturn.forward", label: "Redo") { model.redo() }.disabled(!model.history.canRedo).opacity(model.history.canRedo ? 1 : 0.35)
            RoundIcon(symbol: "square.3.layers.3d", label: "Layers") { layers = true }; Spacer()
            Button { model.commit(); if model.playing { model.togglePlay() }; export = true } label: { Text("Export").font(.headline).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Theme.brand, in: Capsule()) }.disabled(model.state.clips.isEmpty).accessibilityIdentifier("editor-export")
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }
    private var preview: some View {
        GeometryReader { g in
            let a = model.state.frameAspect, w = min(g.size.width - 16, (g.size.height - 12) * a), size = CGSize(width: max(w, 10), height: max(w / a, 10)), t = model.time, total = model.state.duration
            ZStack {
                Color(hex: "0B0B12").onTapGesture { model.selection = nil }
                if model.state.clips.isEmpty { ContentUnavailableView { Label("Add a video to begin", systemImage: "film.stack") } actions: { Button("Choose videos") { use = .clips; picking = true }.buttonStyle(.borderedProminent) }.colorScheme(.dark) }
                else {
                    ZStack {
                        PlayerSurface(player: model.player).frame(width: size.width, height: size.height).accessibilityLabel("Video preview").accessibilityIdentifier("video-preview").onTapGesture { if model.overlayID != nil { model.selection = nil } else { model.togglePlay() } }
                        ElementCanvas(elements: $model.state.overlays, selection: $model.overlayID, size: size, media: model.media, interactive: !model.playing, poses: { e in
                            guard let p = ElementAnimator.pose(e, at: t, total: total) else { return nil }; return model.playing ? p : ElementPose() }, onCommit: model.commit, hideVideos: true)
                    }.frame(width: size.width, height: size.height)
                }
            }
        }.clipped()
    }
    private var transport: some View {
        HStack(spacing: 18) {
            Text(clock(model.time)).font(.caption.monospacedDigit()).frame(width: 58, alignment: .leading)
            Spacer()
            Button { model.seek(model.time - 1 / 30) } label: { Image(systemName: "backward.frame.fill") }.accessibilityLabel("Previous frame")
            Button { model.togglePlay() } label: { Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 48, height: 44) }.accessibilityLabel(model.playing ? "Pause" : "Play").accessibilityIdentifier("play")
            Button { model.seek(model.time + 1 / 30) } label: { Image(systemName: "forward.frame.fill") }.accessibilityLabel("Next frame")
            Spacer()
            Text(clock(model.state.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 58, alignment: .trailing).accessibilityIdentifier("video-duration")
        }.foregroundStyle(.primary).padding(.horizontal, 16).frame(height: 46)
    }
    private func clock(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60)) }

    // MARK: Panel
    @ViewBuilder private var panel: some View {
        if let tool { VStack(spacing: 0) { HStack { Spacer(); Button { model.commit(); self.tool = nil } label: { Image(systemName: "checkmark").font(.headline).frame(width: 44, height: 30) }.accessibilityLabel("Done").accessibilityIdentifier("tool-done") }.padding(.horizontal, 8); ScrollView { toolPanel(tool).padding(.bottom, 10) }.frame(maxHeight: 230).fixedSize(horizontal: false, vertical: true) } }
        else if case .overlay(let id) = model.selection, let e = model.state.overlays.first(where: { $0.id == id }) {
            let b = Binding<CanvasElement>(get: { model.state.overlays.first { $0.id == id } ?? e }, set: { v in if let i = model.state.overlays.firstIndex(where: { $0.id == id }) { model.state.overlays[i] = v } })
            VStack(spacing: 0) {
                HStack { Button("Delete", role: .destructive) { model.deleteSelection() }; Spacer(); Text("Drag its bar on the timeline to change when it shows.").font(.caption2).foregroundStyle(.secondary); Spacer(); Button("Done") { model.commit(); model.selection = nil }.bold() }.padding([.horizontal, .top])
                if e.kind == .text { TextPanel(element: b, canvas: model.renderSize, animated: true, onEnd: model.commit) } else { StickerPanel(element: b, animated: !e.isVideo, allowFace: e.kind == .sticker, onEnd: model.commit) }
            }
        } else { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { buttons }.padding(.horizontal, 10).padding(.vertical, 10) } }
    }
    @ViewBuilder private var buttons: some View {
        switch model.selection {
        case .clip:
            let c = model.clip
            ToolButton(title: String(localized: "Split"), symbol: "scissors") { model.split() }
            ToolButton(title: String(localized: "Speed"), symbol: "gauge.with.dots.needle.67percent", marked: c?.speed != 1) { tool = .speed }
            ToolButton(title: String(localized: "Volume"), symbol: "speaker.wave.2", marked: c?.isMuted == true) { tool = .volume }
            ToolButton(title: String(localized: "Transition"), symbol: "square.on.square", marked: c?.transition.kind != TransitionKind.none) { tool = .transition }
            ToolButton(title: String(localized: "Filters"), symbol: "camera.filters", marked: c?.filterID != nil) { tool = .filters }
            ToolButton(title: String(localized: "Adjust"), symbol: "slider.horizontal.3", marked: c?.adjustments.isEmpty == false) { tool = .adjust }
            ToolButton(title: String(localized: "Beauty"), symbol: "face.smiling", marked: c?.beauty.isEmpty == false) { tool = .beauty }
            ToolButton(title: String(localized: "Makeup"), symbol: "mouth", marked: c?.makeup.isEmpty == false) { tool = .makeup }
            ToolButton(title: String(localized: "Effects"), symbol: "sparkles", marked: c?.effects.isEmpty == false) { tool = .effects }
            ToolButton(title: String(localized: "Crop"), symbol: "crop.rotate", marked: c?.geometry.isIdentity == false) { tool = .crop }
            ToolButton(title: String(localized: "Blur BG"), symbol: "person.and.background.dotted", marked: (c?.backgroundBlur ?? 0) > 0) { tool = .background }
            ToolButton(title: String(localized: "Reverse"), symbol: "backward.fill", active: c?.isReversed == true) { model.reverse() }
            ToolButton(title: String(localized: "Freeze"), symbol: "snowflake") { model.freeze() }
            ToolButton(title: String(localized: "Duplicate"), symbol: "plus.square.on.square") { model.duplicateClip() }
            ToolButton(title: String(localized: "Delete"), symbol: "trash") { model.deleteSelection() }
        case .audio:
            ToolButton(title: String(localized: "Sound"), symbol: "slider.vertical.3") { tool = .audio }
            ToolButton(title: String(localized: "Delete"), symbol: "trash") { model.deleteSelection() }
        default:
            ToolButton(title: String(localized: "Add Clip"), symbol: "plus.rectangle.on.rectangle") { use = .clips; picking = true }
            ToolButton(title: String(localized: "Split"), symbol: "scissors") { model.split() }
            if let a = cutStart { ToolButton(title: String(localized: "Cut to Here"), symbol: "rectangle.split.3x1", active: true) { model.edit { $0.remove(from: min(a, model.time), to: max(a, model.time)) }; cutStart = nil } }
            else { ToolButton(title: String(localized: "Cut From"), symbol: "rectangle.split.3x1") { cutStart = model.time } }
            ToolButton(title: String(localized: "Text"), symbol: "textformat") { var e = CanvasElement.text(String(localized: "Your text")); e.h = TextRenderer.unitHeight(e, canvas: model.renderSize); model.addOverlay(e) }
            ToolButton(title: String(localized: "Stickers"), symbol: "face.dashed") { stickers = true }
            ToolButton(title: String(localized: "Picture"), symbol: "photo.on.rectangle") { use = .picture; picking = true }
            ToolButton(title: String(localized: "PiP Video"), symbol: "pip") { use = .inset; picking = true }
            ToolButton(title: String(localized: "Music"), symbol: "music.note") { importAudio = true }
            ToolButton(title: String(localized: "From Video"), symbol: "waveform") { use = .extract; picking = true }
            ToolButton(title: model.recording ? String(localized: "Stop") : String(localized: "Voice-over"), symbol: model.recording ? "stop.fill" : "mic", active: model.recording) { if model.recording { model.stopVoice() } else { Task { await model.startVoice() } } }
            ToolButton(title: String(localized: "Canvas"), symbol: "aspectratio") { tool = .canvas }
            ToolButton(title: String(localized: "Fades"), symbol: "circle.lefthalf.filled") { tool = .fades }
        }
    }
    private func clipValue<T>(_ k: WritableKeyPath<VideoClip, T>, _ d: T) -> Binding<T> { Binding(get: { model.clip?[keyPath: k] ?? d }, set: { v in model.editClip { $0[keyPath: k] = v } }) }

    @State private var adjust = AdjustmentKind.exposure
    @ViewBuilder private func toolPanel(_ t: Tool) -> some View {
        switch t {
        case .transition: transitionPanel
        case .speed: speedPanel
        case .volume: volumePanel
        case .filters: filtersPanel
        case .adjust: adjustPanel
        case .beauty: beautyPanel
        case .makeup: makeupPanel
        case .effects: effectsPanel
        case .crop: cropPanel
        case .background: backgroundPanel
        case .canvas: canvasPanel
        case .fades: fadesPanel
        case .audio: audioPanel
        }
    }
    @ViewBuilder private var transitionPanel: some View {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { ForEach(TransitionKind.allCases) { k in ToolButton(title: k.title, symbol: k.symbol, active: model.clip?.transition.kind == k) { model.editClip { $0.transition.kind = k }; model.commit(); if let c = model.clip, let s = model.state.segments.first(where: { model.state.clips[$0.index].id == c.id }) { model.seek(s.end - s.overlap - 0.4) } } } }.padding(.horizontal, 10) }
                EditSlider(title: String(localized: "Length"), value: clipValue(\.transition.duration, 0.6), range: 0.2...2, defaultValue: 0.6, format: { String(format: "%.1f s", $0) }, onEnd: model.commit).padding(.horizontal)
                if model.clip?.id == model.state.clips.last?.id { Text("This is the last clip. Transitions play into the next clip.").font(.caption).foregroundStyle(.secondary) }
            }
    }
    @ViewBuilder private var speedPanel: some View {
            VStack(spacing: 10) {
                // Log scale: half and double speed sit the same distance from normal.
                EditSlider(title: String(localized: "Speed"), value: Binding(get: { log2(model.clip?.speed ?? 1) }, set: { v in model.editClip { $0.speed = min(max((pow(2, v) * 20).rounded() / 20, 0.25), 4) } }), range: -2...2, format: { String(format: "%.2f×", pow(2, $0)) }, onEnd: model.commit).padding(.horizontal)
                HStack { ForEach([0.25, 0.5, 1, 1.5, 2, 4], id: \.self) { s in Chip(title: "\(s.formatted())×", active: model.clip?.speed == s) { model.editClip { $0.speed = s }; model.commit() } } }
            }
    }
    @ViewBuilder private var volumePanel: some View {
        VStack { EditSlider(title: String(localized: "Volume"), value: clipValue(\.volume, 1).scaled(by: 100), defaultValue: 100, onEnd: model.commit); Toggle("Mute this clip", isOn: Binding(get: { model.clip?.volume == 0 }, set: { v in model.editClip { $0.volume = v ? 0 : 1 }; model.commit() })); if model.clip?.hasAudio == false { Text("This clip has no sound.").font(.caption).foregroundStyle(.secondary) } }.padding(.horizontal)
    }
    @ViewBuilder private var filtersPanel: some View {
        FilterPicker(filterID: clipValue(\.filterID, nil), intensity: clipValue(\.filterIntensity, 100), onEnd: model.commit); Button("Apply to all clips") { if let c = model.clip { model.edit { s in for i in s.clips.indices { s.clips[i].filterID = c.filterID; s.clips[i].filterIntensity = c.filterIntensity } }; Haptics.success() } }.font(.subheadline.weight(.semibold))
    }
    @ViewBuilder private var adjustPanel: some View {
            VStack(spacing: 10) {
                EditSlider(title: adjust.title, value: Binding(get: { model.clip?.adjustments[adjust.rawValue] ?? 0 }, set: { v in model.editClip { $0.adjustments[adjust.rawValue] = v == 0 ? nil : v } }), range: adjust.range, onEnd: model.commit).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { ForEach(AdjustmentKind.allCases) { k in ToolButton(title: k.title, symbol: k.symbol, active: adjust == k, marked: model.clip?.adjustments[k.rawValue] != nil) { adjust = k } } }.padding(.horizontal, 10) }
            }
    }
    @ViewBuilder private var beautyPanel: some View {
        LookBeautyPanel(values: clipValue(\.beauty, [:]), onEnd: model.commit)
    }
    @ViewBuilder private var makeupPanel: some View {
        LookMakeupPanel(layers: clipValue(\.makeup, [:]), onEnd: model.commit)
    }
    @ViewBuilder private var effectsPanel: some View {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(CreativeEffect.allCases) { e in let on = model.clip?.effects[e.rawValue] != nil; Chip(title: e.title, active: on) { model.editClip { $0.effects[e.rawValue] = on ? nil : EffectLayer() }; model.commit() } } }.padding(.horizontal) }
                ForEach(CreativeEffect.allCases.filter { model.clip?.effects[$0.rawValue] != nil }) { e in EditSlider(title: e.title, value: Binding(get: { (model.clip?.effects[e.rawValue]?.intensity ?? 0) * 100 }, set: { v in model.editClip { $0.effects[e.rawValue] = EffectLayer(intensity: v / 100) } }), defaultValue: 70, onEnd: model.commit).padding(.horizontal) }
            }
    }
    @ViewBuilder private var cropPanel: some View {
            VStack(spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(PhotoToolPanel.aspects, id: \.0) { a in Chip(title: a.1 == nil ? String(localized: "Full") : a.0) { model.editClip { c in let turned = c.geometry.quarterTurns % 2 != 0, now = turned ? c.height / c.width : c.width / c.height; c.geometry.crop = a.1.map { SmartCrop.rect(around: CGRect(x: 0, y: 0, width: 1, height: 1), imageAspect: now, aspect: $0) } ?? .full }; model.commit() } } }.padding(.horizontal) }
                HStack(spacing: 4) {
                    ToolButton(title: String(localized: "Rotate"), symbol: "rotate.right") { model.editClip { $0.geometry.quarterTurns = ($0.geometry.quarterTurns + 1) % 4; $0.geometry.crop = .full }; model.commit() }
                    ToolButton(title: String(localized: "Flip H"), symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right") { model.editClip { $0.geometry.flipH.toggle() }; model.commit() }
                    ToolButton(title: String(localized: "Flip V"), symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") { model.editClip { $0.geometry.flipV.toggle() }; model.commit() }
                    ToolButton(title: String(localized: "Reset"), symbol: "arrow.counterclockwise") { model.editClip { $0.geometry = .init() }; model.commit() }
                }
                Group {
                    EditSlider(title: String(localized: "Position X"), value: Binding(get: { cropPosition(true) }, set: { v in model.editClip { $0.geometry.crop.x = v / 100 * (1 - $0.geometry.crop.w) } }), defaultValue: 50, onEnd: model.commit)
                    EditSlider(title: String(localized: "Position Y"), value: Binding(get: { cropPosition(false) }, set: { v in model.editClip { $0.geometry.crop.y = v / 100 * (1 - $0.geometry.crop.h) } }), defaultValue: 50, onEnd: model.commit)
                    EditSlider(title: String(localized: "Straighten"), value: clipValue(\.geometry.straighten, 0), range: -45...45, format: { String(format: "%.1f°", $0) }, onEnd: model.commit)
                }.padding(.horizontal)
            }
    }
    @ViewBuilder private var backgroundPanel: some View {
        VStack { EditSlider(title: String(localized: "Background blur"), value: clipValue(\.backgroundBlur, 0), onEnd: model.commit); Text("Keeps people sharp and blurs what's behind them.").font(.caption).foregroundStyle(.secondary) }.padding(.horizontal)
    }
    private static let canvases: [(String, Double?)] = [("Original", nil)] + PhotoToolPanel.aspects.filter { $0.1 != nil }
    private var fillBinding: Binding<Bool> { Binding(get: { model.state.fill }, set: { v in model.edit { $0.fill = v } }) }
    private var blurBinding: Binding<Bool> { Binding(get: { model.state.canvasBlur }, set: { v in model.edit { $0.canvasBlur = v } }) }
    @ViewBuilder private var canvasPanel: some View {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(Self.canvases, id: \.0) { a in Chip(title: a.0, active: model.state.aspect == a.1) { model.edit { $0.aspect = a.1 } } } }.padding(.horizontal) }
                Toggle("Fill the frame", isOn: fillBinding).padding(.horizontal)
                if !model.state.fill { Toggle("Blurred background", isOn: blurBinding).padding(.horizontal); if !model.state.canvasBlur { ColourRow(hex: $model.state.canvasColour, onPick: model.commit) } }
            }
    }
    @ViewBuilder private var fadesPanel: some View {
        VStack { EditSlider(title: String(localized: "Fade in"), value: $model.state.fadeIn, range: 0...3, format: { String(format: "%.1f s", $0) }, onEnd: model.commit); EditSlider(title: String(localized: "Fade out"), value: $model.state.fadeOut, range: 0...3, format: { String(format: "%.1f s", $0) }, onEnd: model.commit) }.padding(.horizontal)
    }
    @ViewBuilder private var audioPanel: some View {
            if case .audio(let id) = model.selection, let i = model.state.audio.firstIndex(where: { $0.id == id }) {
                let a = Binding<AudioItem>(get: { model.state.audio.first { $0.id == id } ?? model.state.audio[0] }, set: { v in if let j = model.state.audio.firstIndex(where: { $0.id == id }) { model.state.audio[j] = v } })
                VStack {
                    Text(model.state.audio[i].name).font(.headline)
                    EditSlider(title: String(localized: "Volume"), value: a.volume.scaled(by: 100), defaultValue: 100, onEnd: model.commit)
                    EditSlider(title: String(localized: "Skip into the sound"), value: Binding(get: { a.wrappedValue.trimStart }, set: { v in var n = a.wrappedValue; n.trimStart = min(v, n.length - 0.2); n.duration = min(n.duration, n.length - n.trimStart); a.wrappedValue = n }), range: 0...max(a.wrappedValue.length - 0.2, 0.3), format: { String(format: "%.1f s", $0) }, onEnd: model.commit)
                    EditSlider(title: String(localized: "Fade in"), value: a.fadeIn, range: 0...5, format: { String(format: "%.1f s", $0) }, onEnd: model.commit)
                    EditSlider(title: String(localized: "Fade out"), value: a.fadeOut, range: 0...5, format: { String(format: "%.1f s", $0) }, onEnd: model.commit)
                }.padding(.horizontal)
            }
    }
    private func cropPosition(_ x: Bool) -> Double { guard let c = model.clip?.geometry.crop else { return 50 }; let room = 1 - (x ? c.w : c.h); return room < 0.001 ? 50 : (x ? c.x : c.y) / room * 100 }

    private func load(_ items: [PhotosPickerItem]) async {
        do {
            switch use {
            case .picture: if let d = try await items.first?.loadTransferable(type: Data.self) { model.addPicture(d) }
            case .inset: if let m = try await items.first?.loadTransferable(type: PickedMovie.self) { model.addInsetVideo(m.url) }
            case .extract: if let m = try await items.first?.loadTransferable(type: PickedMovie.self) { model.extractAudio(m.url) }
            case .clips:
                model.busy = String(localized: "Loading…"); var urls: [URL] = []
                for i in items { if i.isVideo { if let m = try await i.loadTransferable(type: PickedMovie.self) { urls.append(m.url) } } else if let d = try await i.loadTransferable(type: Data.self), let img = CIImage(data: d, options: [.applyOrientationProperty: true]) { let u = Files.temp("mp4"); try await VideoTools.still(img, seconds: 4, to: u); urls.append(u) } }
                model.busy = nil; if !urls.isEmpty { model.addVideos(urls) }
            }
        } catch { model.busy = nil; model.error = error.asAppError }
    }
}
