import SwiftUI
import AVFoundation
import CoreImage

@MainActor @Observable
final class VideoEditorModel {
    enum Selection: Equatable { case clip(UUID), audio(UUID), overlay(UUID) }
    let project: ProjectRecord
    @ObservationIgnored let media: MediaStore
    @ObservationIgnored private let service: ProjectService
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var built: BuiltComposition?
    @ObservationIgnored private var builtFor: VideoProject?
    @ObservationIgnored private var rebuildTask: Task<Void, Never>?; @ObservationIgnored private var saveTask: Task<Void, Never>?; @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var recorder: AVAudioRecorder?; @ObservationIgnored private var recordStart = 0.0; @ObservationIgnored private var recordFile = ""

    private(set) var history: History<VideoProject>
    var state: VideoProject { didSet { if state != oldValue { schedulePreview() } } }
    var time = 0.0; var playing = false; var scrubbing = false
    var selection: Selection?
    var busy: String?; var progress: Double?; var error: AppError?; var recording = false
    static let previewShort = 540

    init(project: ProjectRecord, service: ProjectService) {
        self.project = project; self.service = service; media = service.media(project.id)
        let s = service.load(VideoProject.self, project.id) ?? VideoProject(); state = s; history = History(s)
        player.actionAtItemEnd = .pause
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in MainActor.assumeIsolated {
            guard let self, !self.scrubbing else { return }; self.time = min(max(t.seconds, 0), self.state.duration); if self.player.rate == 0, self.playing { self.playing = false }
        } }
    }
    func close() { if recording { stopVoice() }; player.pause(); if let observer { player.removeTimeObserver(observer) }; observer = nil; player.replaceCurrentItem(with: nil); commit(); saveNow() }

    var clip: VideoClip? { if case .clip(let id) = selection { return state.clips.first { $0.id == id } }; return nil }
    var clipAtPlayhead: VideoClip? { state.segment(at: time).map { state.clips[$0.index] } }
    var overlayID: UUID? { get { if case .overlay(let id) = selection { return id }; return nil } set { selection = newValue.map { .overlay($0) } } }
    var renderSize: CGSize { state.renderSize(short: Self.previewShort) }

    // MARK: History
    func commit() { guard state != history.current else { return }; history.commit(state); saveTask?.cancel(); saveTask = Task { [weak self] in try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { self?.saveNow() } } }
    func edit(_ f: (inout VideoProject) -> Void) { var s = state; f(&s); state = s; commit() }
    func editClip(_ f: (inout VideoClip) -> Void) { guard let id = clip?.id, let i = state.clips.firstIndex(where: { $0.id == id }) else { return }; f(&state.clips[i]) }
    func undo() { history.undo(); state = history.current; tidy() }
    func redo() { history.redo(); state = history.current; tidy() }
    private func tidy() {
        switch selection { case .clip(let i) where !state.clips.contains { $0.id == i }, .audio(let i) where !state.audio.contains { $0.id == i }, .overlay(let i) where !state.overlays.contains { $0.id == i }: selection = nil; default: break }
        time = min(time, state.duration); Haptics.tap(); saveNow()
    }
    func saveNow() {
        saveTask?.cancel(); service.save(history.current, for: project.id)
        guard let c = state.clips.first else { return }; let u = media.url(c.file), at = c.trimStart, id = project.id, s = history.current
        Task { [service] in if let f = try? await VideoTools.frame(u, at: at, maxSide: 480) { service.save(s, for: id, thumbnail: f) } }
    }

    // MARK: Preview
    private func schedulePreview() {
        // Look-only changes swap the render recipe; structural ones rebuild the timeline.
        if let built, let old = builtFor, Self.structure(old) == Self.structure(state), let item = player.currentItem {
            item.videoComposition = CompositionBuilder.videoComposition(state, built.sources, built.insets, media: media, size: renderSize, fps: 30, drawOverlays: false)
            if !playing { seek(time) }; return
        }
        rebuildTask?.cancel(); rebuildTask = Task { [weak self] in try? await Task.sleep(for: .milliseconds(120)); if !Task.isCancelled { await self?.rebuild() } }
    }
    /// What the player item depends on, with every render-only setting neutralised.
    static func structure(_ p: VideoProject) -> VideoProject {
        var s = p; s.overlays = p.overlays.filter(\.isVideo).map { e in var n = CanvasElement(kind: e.kind); n.id = e.id; n.file = e.file; n.isVideo = true; n.start = e.start; n.end = e.end; return n }
        for i in s.clips.indices { let c = p.clips[i]; var n = VideoClip(file: c.file, length: c.length); n.id = c.id; n.reversedFile = c.reversedFile; n.isReversed = c.isReversed; n.trimStart = c.trimStart; n.trimEnd = c.trimEnd; n.speed = c.speed; n.volume = c.volume; n.hasAudio = c.hasAudio; n.transition.duration = p.overlap(after: i); n.transition.kind = p.overlap(after: i) > 0 ? .crossfade : .none; s.clips[i] = n }
        s.aspect = p.frameAspect; s.fill = false; s.canvasBlur = false; s.canvasColour = ""; s.fadeIn = 0; s.fadeOut = 0; return s
    }
    func rebuild() async {
        guard !state.clips.isEmpty else { player.replaceCurrentItem(with: nil); built = nil; builtFor = nil; return }
        let s = state
        do {
            let b = try await CompositionBuilder.build(s, media: media, size: renderSize, fps: 30, drawOverlays: false); guard s == state else { schedulePreview(); return }
            built = b; builtFor = s; let item = AVPlayerItem(asset: b.asset); item.videoComposition = b.video; item.audioMix = b.audio; item.audioTimePitchAlgorithm = .spectral
            let resume = playing; player.replaceCurrentItem(with: item); await player.seek(to: CompositionBuilder.time(min(time, s.duration)), toleranceBefore: .zero, toleranceAfter: .zero); if resume { player.play() }
        } catch { self.error = error.asAppError }
    }
    func seek(_ t: Double) { let t = min(max(t, 0), max(state.duration - 0.02, 0)); time = t; player.seek(to: CompositionBuilder.time(t), toleranceBefore: .zero, toleranceAfter: .zero) }
    func togglePlay() { guard !state.clips.isEmpty else { return }; if playing { player.pause(); playing = false } else { if time >= state.duration - 0.08 { seek(0) }; try? AVAudioSession.sharedInstance().setCategory(.playback); player.play(); playing = true } }

    // MARK: Jobs
    func run(_ title: String, tracks: Bool = false, _ work: @escaping @MainActor () async throws -> Void) {
        player.pause(); playing = false; busy = title; progress = tracks ? 0 : nil
        job = Task { do { try await work() } catch { if let e = error.asAppError { self.error = e } }; busy = nil; progress = nil }
    }
    func cancelJob() { job?.cancel(); busy = nil; progress = nil }
    private func track(_ p: Double) { if progress != nil { progress = p } }

    func addVideos(_ urls: [URL], removeAfter: Bool = true) {
        run(String(localized: "Adding videos…")) { [self] in
            var new: [VideoClip] = []
            for u in urls { let f = try media.importFile(u, prefix: "clip"); if removeAfter { try? FileManager.default.removeItem(at: u) }; new.append(try await VideoTools.clip(f, media: media)) }
            edit { $0.clips.append(contentsOf: new) }; if let l = new.last { selection = .clip(l.id) }
        }
    }
    func addPhoto(_ data: Data) {
        run(String(localized: "Adding photo…")) { [self] in
            guard let i = CIImage(data: data, options: [.applyOrientationProperty: true]) else { throw AppError.unreadableMedia }
            let f = "still-\(UUID().uuidString).mp4"; try await VideoTools.still(i, seconds: 4, to: media.url(f)); let c = try await VideoTools.clip(f, media: media); edit { $0.clips.append(c) }
        }
    }
    func split() { var s = state; if s.split(at: time) { state = s; commit(); Haptics.firm() } else { Haptics.error() } }
    func deleteSelection() {
        guard let sel = selection else { return }; selection = nil
        edit { s in switch sel { case .clip(let i): s.clips.removeAll { $0.id == i }; case .audio(let i): s.audio.removeAll { $0.id == i }; case .overlay(let i): s.overlays.removeAll { $0.id == i } } }; time = min(time, state.duration)
    }
    func duplicateClip() { guard let c = clip, let i = state.clips.firstIndex(where: { $0.id == c.id }) else { return }; var n = c; n.id = UUID(); edit { $0.clips.insert(n, at: i + 1) }; selection = .clip(n.id) }
    func freeze() {
        guard let seg = state.segment(at: time) else { return }; let c = state.clips[seg.index], at = time
        run(String(localized: "Freezing frame…")) { [self] in
            let local = c.activeStart + (at - seg.start) * c.speed, cg = try await VideoTools.frame(media.url(c.activeFile), at: min(local, c.length - 0.05)), f = "freeze-\(UUID().uuidString).mp4"
            try await VideoTools.still(CIImage(cgImage: cg), seconds: 2, to: media.url(f)); var n = try await VideoTools.clip(f, media: media)
            n.trimEnd = min(n.length, 2); n.geometry = c.geometry; n.filterID = c.filterID; n.filterIntensity = c.filterIntensity; n.adjustments = c.adjustments; n.beauty = c.beauty; n.makeup = c.makeup; n.effects = c.effects
            var s = state; let cut = s.split(at: at), j = cut ? seg.index + 1 : (at - seg.start < seg.duration / 2 ? seg.index : seg.index + 1); s.clips.insert(n, at: j); state = s; commit(); selection = .clip(n.id)
        }
    }
    func reverse() {
        guard let c = clip else { return }
        if c.reversedFile != nil { editClip { $0.isReversed.toggle() }; commit(); return }
        run(String(localized: "Reversing…"), tracks: true) { [self] in
            let f = "reversed-\(UUID().uuidString).mp4", src = media.url(c.file), dst = media.url(f)
            try await VideoTools.reverse(src, to: dst) { p in Task { @MainActor [weak self] in self?.track(p) } }
            edit { s in for i in s.clips.indices where s.clips[i].file == c.file { s.clips[i].reversedFile = f; if s.clips[i].id == c.id { s.clips[i].isReversed = true } } }
        }
    }

    // MARK: Sound
    func addAudio(_ url: URL, name: String, source: AudioItem.Source) {
        run(String(localized: "Adding sound…")) { [self] in
            let secure = url.startAccessingSecurityScopedResource(); defer { if secure { url.stopAccessingSecurityScopedResource() } }
            let f = try media.importFile(url, prefix: "audio"), d = try await AVURLAsset(url: media.url(f)).load(.duration).seconds; guard d > 0 else { throw AppError.unsupportedFormat }
            let a = AudioItem(file: f, name: name, source: source, length: d, duration: min(d, max(state.duration - time, 1)), start: time); edit { $0.audio.append(a) }; selection = .audio(a.id)
        }
    }
    func extractAudio(_ url: URL) {
        run(String(localized: "Extracting sound…")) { [self] in
            let t = Files.temp("m4a"); try await VideoTools.extractAudio(url, to: t); try? FileManager.default.removeItem(at: url)
            let f = try media.importFile(t, prefix: "audio"); try? FileManager.default.removeItem(at: t); let d = try await AVURLAsset(url: media.url(f)).load(.duration).seconds
            let a = AudioItem(file: f, name: String(localized: "Extracted sound"), source: .extracted, length: d, duration: min(d, max(state.duration - time, 1)), start: time); edit { $0.audio.append(a) }; selection = .audio(a.id)
        }
    }
    func startVoice() async {
        guard await AVAudioApplication.requestRecordPermission() else { error = .permissionDenied(String(localized: "the microphone")); return }
        do {
            let s = AVAudioSession.sharedInstance(); try s.setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothA2DP]); try s.setActive(true)
            recordFile = "voice-\(UUID().uuidString).m4a"; recordStart = time
            let r = try AVAudioRecorder(url: media.url(recordFile), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue])
            guard r.record() else { throw AppError.unsupportedDevice(String(localized: "Voice recording")) }
            // Video plays silently so the speakers don't leak into the recording.
            recorder = r; recording = true; player.isMuted = true; player.play(); playing = true
        } catch { self.error = error.asAppError }
    }
    func stopVoice() {
        guard let r = recorder else { return }; let d = r.currentTime; r.stop(); recorder = nil; recording = false; player.pause(); player.isMuted = false; playing = false; try? AVAudioSession.sharedInstance().setCategory(.playback)
        guard d > 0.3 else { return }; let a = AudioItem(file: recordFile, name: String(localized: "Voice-over"), source: .voice, length: d, duration: d, start: recordStart); edit { $0.audio.append(a) }; selection = .audio(a.id)
    }

    // MARK: Overlays
    func addOverlay(_ e: CanvasElement) { var e = e; e.start = min(time, max(state.duration - 0.5, 0)); e.end = min(e.start + 3, state.duration); if e.animation == .none { e.animation = .pop }; edit { $0.overlays.append(e) }; overlayID = e.id }
    func addPicture(_ data: Data) { do { let f = try media.importImage(data); guard let i = media.image(f) else { throw AppError.unreadableMedia }; addOverlay(inset(f, i.extent.size, video: false)) } catch { self.error = error.asAppError } }
    func addInsetVideo(_ url: URL) { run(String(localized: "Adding video…")) { [self] in let f = try media.importFile(url, prefix: "pip"); try? FileManager.default.removeItem(at: url); let i = try await VideoTools.info(media.url(f)); var e = inset(f, i.size, video: true); e.animation = .fade; addOverlay(e); if let id = overlayID { edit { s in if let k = s.overlays.firstIndex(where: { $0.id == id }) { s.overlays[k].end = min(s.overlays[k].start + i.duration, s.duration) } } } } }
    private func inset(_ f: String, _ s: CGSize, video: Bool) -> CanvasElement { var e = CanvasElement(kind: .photo); e.file = f; e.isVideo = video; let c = renderSize; e.w = 0.42; e.h = 0.42 * c.width * s.height / s.width / c.height; e.x = 0.72; e.y = 0.26; e.corner = 0.12; e.borderWidth = 0.006; return e }
}
