import SwiftUI
import AVFoundation
import PhotosUI

@MainActor @Observable
final class CameraModel {
    enum Mode: String, CaseIterable { case photo = "Photo", burst = "Burst", video = "Video", slow = "Slow Mo" }
    enum Shot: Identifiable { case photo(CIImage, CIImage), burst([CIImage]), video(URL); var id: String { switch self { case .photo: "p"; case .burst: "b"; case .video(let u): u.path } } }
    @ObservationIgnored let engine = CameraEngine()
    @ObservationIgnored let preview = PreviewView()
    private let settings: AppSettings
    var look = CameraLook() { didSet { engine.look = look } }
    var aspect = CaptureAspect.p34 { didSet { engine.aspect = aspect } }
    var mode = Mode.photo { didSet { if (oldValue == .slow) != (mode == .slow) || (oldValue == .video) != (mode == .video) { Task { await start() } } } }
    var front = true
    var flash = AVCaptureDevice.FlashMode.off
    var torch = false { didSet { engine.torch(torch) } }
    var mic = true
    var zoom = 1.0 { didSet { engine.zoom(zoom) } }
    var ev = 0.0 { didSet { engine.exposure(ev) } }
    var resolution: VideoResolution { didSet { Task { await start() } } }
    var fps: Int { didSet { Task { await start() } } }
    var caps = CameraCapabilities(); var faces = 0
    var landscape = false
    var countdown: Int?; var recording = false; var seconds = 0; var working = false
    var error: AppError?; var shot: Shot?; var denied = false
    @ObservationIgnored private var clock: Task<Void, Never>?

    init(settings: AppSettings, beauty: Bool) {
        self.settings = settings; resolution = settings.videoResolution == .p1440 || settings.videoResolution == .p480 ? .p1080 : settings.videoResolution; fps = settings.frameRate
        if beauty { look.beauty = Dictionary(uniqueKeysWithValues: BeautyPreset.all[1].values.map { ($0.key.rawValue, $0.value) }) }
        engine.look = look; engine.aspect = aspect
        engine.onFrame = { [preview] in preview.show($0) }
        engine.onFaces = { [weak self] n in Task { @MainActor in if self?.faces != n { self?.faces = n } } }
        engine.onInterruption = { [weak self] in Task { @MainActor in guard let self, self.recording else { return }; await self.toggleRecording(); self.error = .recordingInterrupted } }
    }

    func start() async {
        engine.mirrorSaved = settings.mirrorSelfie
        #if !targetEnvironment(simulator)
        if await !AVCaptureDevice.requestAccess(for: .video) { denied = true; return }
        #endif
        denied = false; updateOrientation()
        var audio = false
        if mode == .video, mic { // Ask for the microphone only once a video is wanted.
            #if !targetEnvironment(simulator)
            audio = await AVCaptureDevice.requestAccess(for: .audio); if !audio { mic = false }
            #endif
        }
        do { caps = try await engine.start(front: front, resolution: resolution, fps: fps, slow: mode == .slow, audio: audio); updateOrientation(); if mode == .slow && caps.slowMotion == 0 { error = .unsupportedDevice(String(localized: "Slow motion with this camera")); mode = .video } }
        catch { self.error = error.asAppError }
    }
    func updateOrientation() {
        guard let o = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.interfaceOrientation else { return }
        landscape = o.isLandscape; engine.setInterface(o)
    }
    func flip() { front.toggle(); zoom = 1; torch = false; Haptics.firm(); Task { await start() } }

    func shutter() async {
        if recording { await toggleRecording(); return }
        guard !working, countdown == nil else { countdown = nil; return }
        if settings.cameraTimer > 0 {
            for n in stride(from: settings.cameraTimer, to: 0, by: -1) { countdown = n; Haptics.tap(); try? await Task.sleep(for: .seconds(1)); if countdown == nil { return } }
            countdown = nil
        }
        switch mode {
        case .photo:
            working = true; Haptics.firm()
            do { let r = try await engine.capture(flash: flash, highQuality: settings.cameraHighQuality); shot = .photo(r.original, r.edited) } catch { self.error = error.asAppError }
            working = false
        case .burst: working = true; Haptics.firm(); shot = .burst(await engine.burst(10)); working = false
        case .video, .slow: await toggleRecording()
        }
    }
    private func toggleRecording() async {
        if recording {
            recording = false; clock?.cancel(); UIApplication.shared.isIdleTimerDisabled = false
            do { shot = .video(try await engine.stopRecording()) } catch { self.error = error.asAppError }
        } else {
            do { try Files.requireSpace(200_000_000) } catch { self.error = .insufficientStorage; return }
            Haptics.firm(); seconds = 0; recording = true; UIApplication.shared.isIdleTimerDisabled = true
            engine.startRecording(fps: mode == .slow ? 30 : fps, slowFactor: mode == .slow ? Double(caps.slowMotion) / 30 : 1, audio: mic)
            clock = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { seconds += 1 } } }
        }
    }
    func stop() async { if recording { await toggleRecording() }; engine.stop() }
}

private struct PreviewHost: UIViewRepresentable { let view: PreviewView; func makeUIView(context: Context) -> PreviewView { view }; func updateUIView(_ v: PreviewView, context: Context) {} }

struct CameraView: View {
    let beauty: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var model: CameraModel?
    @State private var panel: Panel?
    @State private var focus: CGPoint?
    @State private var showEV = false
    @State private var zoomStart = 1.0
    @State private var pick: PhotosPickerItem?
    enum Panel: String, CaseIterable { case filters = "Filters", beauty = "Beauty", makeup = "Makeup" }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { g in Color.clear.onChange(of: g.size) { model?.updateOrientation() } }
            if let model { content(model) } else { ProgressView().tint(.white) }
        }
        .preferredColorScheme(.dark).statusBarHidden()
        .task { if model == nil { model = CameraModel(settings: settings, beauty: beauty); if beauty { panel = .beauty } }; await model?.start() }
        .onDisappear { let m = model; Task { await m?.stop() } }
        .onChange(of: phase) { _, p in guard let m = model else { return }; if p == .background { Task { await m.stop() } } else if p == .active, m.shot == nil { Task { await m.start() } } }
    }

    private func content(_ m: CameraModel) -> some View {
        @Bindable var m = m
        return VStack(spacing: 0) {
            top(m)
            ZStack {
                PreviewHost(view: m.preview).aspectRatio(previewRatio(m), contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay { if settings.cameraGrid { Grid3().stroke(.white.opacity(0.4), lineWidth: 0.7).allowsHitTesting(false) } }
                    .overlay { GeometryReader { g in
                        Color.clear.contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { t in focus = t.location; showEV = true; m.engine.focus(CGPoint(x: t.location.x / g.size.width, y: t.location.y / g.size.height)); Haptics.tap() })
                        if let f = focus { RoundedRectangle(cornerRadius: 6).strokeBorder(.yellow, lineWidth: 1.5).frame(width: 74, height: 74).position(f).allowsHitTesting(false).transition(.scale(scale: 1.5).combined(with: .opacity)).id("\(f.x)-\(f.y)") }
                    } }
                    .gesture(MagnifyGesture().onChanged { m.zoom = min(max(zoomStart * $0.magnification, 1), m.caps.maxZoom) }.onEnded { _ in zoomStart = m.zoom })
                    .accessibilityLabel("Camera preview").accessibilityIdentifier("camera-preview")
                if let n = m.countdown { Text("\(n)").font(.system(size: 120, weight: .bold, design: .rounded)).foregroundStyle(.white).shadow(radius: 10).contentTransition(.numericText()) }
                VStack {
                    if m.recording { Label(Duration.seconds(m.seconds).formatted(.time(pattern: .minuteSecond)), systemImage: "record.circle").font(.headline.monospacedDigit()).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 7).background(.red, in: Capsule()) }
                    Spacer()
                    HStack {
                        if m.look.needsFaces { Label(m.faces == 0 ? "Looking for a face" : "\(m.faces) tracked", systemImage: "face.dashed").font(.caption2.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule()) }
                        Spacer(); if m.zoom > 1.02 { Text("\(m.zoom, format: .number.precision(.fractionLength(1)))×").font(.caption.bold()).padding(8).background(.black.opacity(0.45), in: Capsule()) }
                    }
                    if showEV { HStack { Image(systemName: "sun.max"); Slider(value: $m.ev, in: max(m.caps.minEV, -3)...min(m.caps.maxEV, 3)).tint(.yellow).accessibilityLabel("Exposure"); Button { m.ev = 0; showEV = false; focus = nil } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Close exposure") }.padding(10).background(.black.opacity(0.45), in: Capsule()) }
                }.foregroundStyle(.white).padding(14)
                if m.denied { denied }
            }.frame(maxHeight: .infinity)
            if let panel { lookPanel(panel, m).background(.black.opacity(0.4)) }
            bottom(m)
        }
        .overlay { if m.working { ProgressView().controlSize(.large).tint(.white) } }
        .errorAlert($m.error)
        .fullScreenCover(item: $m.shot, onDismiss: { Task { await m.start() } }) { s in ShotReview(shot: s) }
        .onChange(of: pick) { _, item in if let item { pick = nil; router.open(item) { dismiss() } } }
    }

    private func previewRatio(_ m: CameraModel) -> CGFloat { let r = CGFloat(m.aspect.ratio ?? 9 / 16); return m.landscape ? 1 / r : r }

    private var denied: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.badge.ellipsis").font(.largeTitle); Text("Camera access is off").font(.headline)
            Text("Turn it on in Settings to take photos and videos. Editing works without it.").font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.borderedProminent)
        }.padding(26).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)).padding(30)
    }

    private func top(_ m: CameraModel) -> some View {
        @Bindable var m = m
        @Bindable var settings = settings
        return HStack(spacing: 10) {
            RoundIcon(symbol: "xmark", label: "Close") { dismiss() }.accessibilityIdentifier("camera-close")
            Spacer()
            if m.caps.hasFlash, m.mode == .photo { Menu { Picker("Flash", selection: $m.flash) { Label("Off", systemImage: "bolt.slash").tag(AVCaptureDevice.FlashMode.off); Label("On", systemImage: "bolt.fill").tag(AVCaptureDevice.FlashMode.on); Label("Auto", systemImage: "bolt.badge.automatic").tag(AVCaptureDevice.FlashMode.auto) } } label: { icon(m.flash == .off ? "bolt.slash" : m.flash == .on ? "bolt.fill" : "bolt.badge.automatic") }.accessibilityLabel("Flash") }
            if m.caps.hasTorch { RoundIcon(symbol: m.torch ? "flashlight.on.fill" : "flashlight.off.fill", label: "Torch") { m.torch.toggle() } }
            Menu { Picker("Timer", selection: $settings.cameraTimer) { Text("Off").tag(0); Text("3 seconds").tag(3); Text("5 seconds").tag(5); Text("10 seconds").tag(10) } } label: { icon(settings.cameraTimer == 0 ? "timer" : "\(settings.cameraTimer).circle.fill") }.accessibilityLabel("Timer")
            Menu { Picker("Aspect ratio", selection: $m.aspect) { ForEach(CaptureAspect.allCases) { Text($0.rawValue).tag($0) } } } label: { Text(m.aspect.rawValue).font(.footnote.bold()).frame(width: 46, height: 40).background(.ultraThinMaterial, in: Capsule()) }.accessibilityLabel("Aspect ratio")
            Menu {
                Toggle("Grid", isOn: $settings.cameraGrid); Toggle("Mirror selfies", isOn: $settings.mirrorSelfie).onChange(of: settings.mirrorSelfie) { m.engine.mirrorSaved = $1 }
                Toggle("Record sound", isOn: $m.mic)
                Picker("Video resolution", selection: $m.resolution) { ForEach(m.caps.modes.keys.sorted { $0.rawValue < $1.rawValue }) { Text($0.title).tag($0) } }.pickerStyle(.menu)
                Picker("Frame rate", selection: $m.fps) { ForEach(m.caps.modes[m.resolution] ?? [30], id: \.self) { Text("\($0) FPS").tag($0) } }.pickerStyle(.menu)
            } label: { icon("gearshape") }.accessibilityLabel("Camera options").disabled(m.recording)
        }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
    }
    private func icon(_ s: String) -> some View { Image(systemName: s).font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle()) }

    @ViewBuilder private func lookPanel(_ p: Panel, _ m: CameraModel) -> some View {
        @Bindable var m = m
        switch p {
        case .filters: FilterPicker(filterID: $m.look.filterID, intensity: $m.look.filterIntensity, onEnd: {})
        case .beauty: LookBeautyPanel(values: $m.look.beauty)
        case .makeup: LookMakeupPanel(layers: $m.look.makeup)
        }
    }
    private func bottom(_ m: CameraModel) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) { ForEach(Panel.allCases, id: \.self) { p in Chip(title: p.rawValue, active: panel == p) { withAnimation(Theme.spring) { panel = panel == p ? nil : p } } } }
            HStack {
                PhotosPicker(selection: $pick, matching: .any(of: [.images, .videos])) { Image(systemName: "photo.on.rectangle").font(.title3).frame(width: 54, height: 54).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16)) }.accessibilityLabel("Open gallery")
                Spacer()
                Button { Task { await m.shutter() } } label: {
                    ZStack {
                        Circle().strokeBorder(Theme.brand, lineWidth: 5).frame(width: 82, height: 82)
                        RoundedRectangle(cornerRadius: m.recording ? 9 : 34).fill(m.mode == .video || m.mode == .slow ? AnyShapeStyle(.red) : AnyShapeStyle(.white)).frame(width: m.recording ? 34 : 66, height: m.recording ? 34 : 66)
                        if m.mode == .burst { Image(systemName: "square.stack.3d.down.right").foregroundStyle(.black) }
                    }.animation(Theme.spring, value: m.recording)
                }.buttonStyle(PressStyle()).disabled(m.working || m.denied).accessibilityLabel(m.recording ? "Stop recording" : m.mode == .photo || m.mode == .burst ? "Take photo" : "Record video").accessibilityIdentifier("shutter")
                Spacer()
                Button { m.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.title3).frame(width: 54, height: 54).background(.ultraThinMaterial, in: Circle()) }.disabled(m.recording || !(m.caps.hasFront && m.caps.hasBack)).accessibilityLabel("Switch camera")
            }.padding(.horizontal, 28)
            HStack(spacing: 8) { ForEach(CameraModel.Mode.allCases, id: \.self) { x in Button { Haptics.select(); m.mode = x } label: { Text(LocalizedStringKey(x.rawValue)).font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7).foregroundStyle(m.mode == x ? Theme.pink : .white).background(m.mode == x ? Color.white.opacity(0.12) : .clear, in: Capsule()) }.accessibilityIdentifier("mode-\(x.rawValue)") } }.disabled(m.recording)
        }.foregroundStyle(.white).padding(.vertical, 12)
    }
}

struct Grid3: Shape { func path(in r: CGRect) -> Path { Path { p in for i in 1...2 { let t = CGFloat(i) / 3; p.move(to: CGPoint(x: r.width * t, y: 0)); p.addLine(to: CGPoint(x: r.width * t, y: r.height)); p.move(to: CGPoint(x: 0, y: r.height * t)); p.addLine(to: CGPoint(x: r.width, y: r.height * t)) } } } }

/// Beauty controls bound to a plain dictionary; shared by the camera and the video editor.
struct LookBeautyPanel: View {
    @Binding var values: [String: Double]; var onEnd: () -> Void = {}
    @State private var tool = BeautyTool.smooth
    var body: some View {
        VStack(spacing: 10) {
            EditSlider(title: tool.title, value: Binding(get: { values[tool.rawValue] ?? 0 }, set: { values[tool.rawValue] = $0 == 0 ? nil : $0 }), onEnd: onEnd).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) { HStack { Chip(title: String(localized: "Off"), active: values.isEmpty) { values = [:]; onEnd() }; ForEach(BeautyPreset.all) { p in let v = Dictionary(uniqueKeysWithValues: p.values.map { ($0.key.rawValue, $0.value) }); Chip(title: p.title, active: values == v) { values = v; onEnd() } } }.padding(.horizontal) }
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { ForEach(BeautyTool.allCases) { t in ToolButton(title: t.title, symbol: t.symbol, active: tool == t, marked: (values[t.rawValue] ?? 0) > 0) { tool = t } } }.padding(.horizontal, 10) }
        }.padding(.vertical, 10)
    }
}
struct LookMakeupPanel: View {
    @Binding var layers: [String: MakeupLayer]; var onEnd: () -> Void = {}
    @State private var tool = MakeupTool.lipstick
    private var layer: Binding<MakeupLayer> { Binding(get: { layers[tool.rawValue] ?? MakeupLayer(colour: tool.palette[0]) }, set: { layers[tool.rawValue] = $0.intensity == 0 ? nil : $0 }) }
    var body: some View {
        VStack(spacing: 10) {
            EditSlider(title: tool.title, value: layer.intensity.scaled(by: 100), onEnd: onEnd).padding(.horizontal)
            ColourRow(palette: tool.palette, hex: Binding(get: { layer.wrappedValue.colour }, set: { c in var l = layer.wrappedValue; l.colour = c; if l.intensity == 0 { l.intensity = 0.6 }; layer.wrappedValue = l }), onPick: onEnd)
            ScrollView(.horizontal, showsIndicators: false) { HStack { Chip(title: String(localized: "Off"), active: layers.isEmpty) { layers = [:]; onEnd() }; ForEach(MakeupPreset.all) { p in let v = Dictionary(uniqueKeysWithValues: p.layers.map { ($0.key.rawValue, $0.value) }); Chip(title: p.title, active: layers == v) { layers = v; onEnd() } } }.padding(.horizontal) }
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 4) { ForEach(MakeupTool.allCases) { t in ToolButton(title: t.title, symbol: t.symbol, active: tool == t, marked: layers[t.rawValue] != nil) { tool = t } } }.padding(.horizontal, 10) }
        }.padding(.vertical, 10)
    }
}

import AVKit
/// Look before saving: nothing reaches the photo library until Save is tapped.
struct ShotReview: View {
    let shot: CameraModel.Shot
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @State private var chosen: Set<Int> = [0]; @State private var page = 0; @State private var busy = false; @State private var error: AppError?; @State private var saved = false; @State private var images: [UIImage] = []; @State private var player: AVPlayer?
    var body: some View {
        VStack(spacing: 16) {
            HStack { RoundIcon(symbol: "xmark", label: "Discard") { cleanup(); dismiss() }.accessibilityIdentifier("review-close"); Spacer(); if images.count > 1 { Button(chosen.contains(page) ? "Selected" : "Select") { if chosen.remove(page) == nil { chosen.insert(page) } }.buttonStyle(.bordered) } }.padding(.horizontal)
            Group {
                if let player { VideoPlayer(player: player) }
                else { TabView(selection: $page) { ForEach(images.indices, id: \.self) { i in Image(uiImage: images[i]).resizable().scaledToFit().overlay(alignment: .topTrailing) { if images.count > 1 && chosen.contains(i) { Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.white, Theme.purple).padding() } }.tag(i) } }.tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never)) }
            }.frame(maxHeight: .infinity).accessibilityIdentifier("review-media")
            HStack(spacing: 12) {
                Button { edit() } label: { Label("Edit", systemImage: "slider.horizontal.3").font(.headline).frame(maxWidth: .infinity, minHeight: 52).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) }.buttonStyle(PressStyle()).accessibilityIdentifier("review-edit")
                GradientButton(title: saved ? "Saved" : "Save", symbol: saved ? "checkmark" : "square.and.arrow.down") { Task { await save() } }.disabled(busy || saved || (images.count > 1 && chosen.isEmpty))
            }.padding(.horizontal)
        }
        .padding(.vertical).background(Color.black.ignoresSafeArea()).foregroundStyle(.white).preferredColorScheme(.dark).errorAlert($error)
        .task { switch shot { case .photo(_, let e): images = await Self.draw([e]); case .burst(let l): images = await Self.draw(l); case .video(let u): let p = AVPlayer(url: u); player = p; p.play() } }
    }
    private static func draw(_ l: [CIImage]) async -> [UIImage] { await Task.detached { l.compactMap { RenderContext.uiImage($0.fitted(longSide: 2400)) } }.value }
    private func cleanup() { if case .video(let u) = shot { try? FileManager.default.removeItem(at: u) } }
    private func jpeg(_ i: CIImage) throws -> URL { try PhotoExporter.write(PhotoExporter.encode(i, format: .jpeg, quality: 0.95), ext: "jpg") }
    private func save() async {
        busy = true; defer { busy = false }
        do {
            switch shot {
            case .photo(let o, let e): try await PhotoLibrary.save(try jpeg(e), isVideo: false); if settings.saveOriginal { try await PhotoLibrary.save(try jpeg(o), isVideo: false) }
            case .burst(let l): for i in chosen.sorted() where l.indices.contains(i) { try await PhotoLibrary.save(try jpeg(l[i]), isVideo: false) }
            case .video(let u): try await PhotoLibrary.save(u, isVideo: true)
            }
            saved = true; Haptics.success()
        } catch { self.error = error.asAppError }
    }
    private func edit() {
        do {
            switch shot {
            case .photo(_, let e): try router.editPhoto(PhotoExporter.encode(e, format: .jpeg, quality: 0.97), tool: nil)
            case .burst(let l): try router.editPhoto(PhotoExporter.encode(l[min(page, l.count - 1)], format: .jpeg, quality: 0.97), tool: nil)
            case .video(let u): router.editVideo([u])
            }
            dismiss()
        } catch { self.error = error.asAppError }
    }
}
