import SwiftUI
import AVFoundation

struct VideoExportView: View {
    let project: VideoProject; let media: MediaStore
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var s = VideoExportSettings(); @State private var quality = 80.0
    @State private var progress: Double?; @State private var error: AppError?; @State private var result: (URL, Int64, UIImage?, String)?; @State private var task: Task<Void, Never>?
    private var size: CGSize { project.renderSize(short: s.short) }
    private var bitrate: Int { VideoExportSettings.recommendedBitrate(size: size, fps: s.fps, codec: s.codec, quality: quality / 100) }

    var body: some View {
        NavigationStack {
            Group {
                if let r = result { ExportDoneView(url: r.0, preview: r.2, isVideo: true, bytes: r.1, detail: r.3) { AdService.shared.exportFinished(); dismiss() } } else {
                    ScrollView { VStack(alignment: .leading, spacing: 22) {
                        choice("Resolution") { ForEach(VideoResolution.allCases.filter { $0 != .p2160 || VideoExportSettings.supports4K() }) { r in Chip(title: r.title, active: s.short == r.rawValue) { s.short = r.rawValue } } }
                        choice("Frame rate") { ForEach([24, 30, 60], id: \.self) { f in Chip(title: "\(f) FPS", active: s.fps == f) { s.fps = f } } }
                        choice("Format") { ForEach(VideoExportSettings.Container.allCases) { c in Chip(title: c.rawValue, active: s.container == c) { s.container = c } } }
                        choice("Encoding") { ForEach(VideoExportSettings.Codec.allCases.filter { $0 == .h264 || VideoExportSettings.hevcSupported }) { c in Chip(title: c.rawValue, active: s.codec == c) { s.codec = c } } }
                        EditSlider(title: String(localized: "Quality"), value: $quality, range: 20...100, defaultValue: 80, format: { "\(Int($0))%" })
                        HStack { stat("Resolution", "\(Int(size.width)) × \(Int(size.height))"); Spacer(); stat("Length", Duration.seconds(project.duration).formatted(.time(pattern: .minuteSecond))); Spacer(); stat("Estimated size", VideoExportSettings.estimatedBytes(bitrate: bitrate, audio: s.audioBitrate, duration: project.duration).fileSize) }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                        GradientButton(title: "Export video", symbol: "arrow.down.circle.fill", action: export).accessibilityIdentifier("export-video")
                        Label("No watermark. No limits.", systemImage: "checkmark.seal").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }.padding().frame(maxWidth: 620).frame(maxWidth: .infinity) }
                }
            }.background(Theme.background).navigationTitle(result == nil ? "Export" : "").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { if result == nil { Button("Cancel") { task?.cancel(); dismiss() } } } }
        }
        .overlay { if let progress { BusyOverlay(title: String(localized: "Exporting…"), progress: progress) { task?.cancel() } } }
        .errorAlert($error).interactiveDismissDisabled(progress != nil)
        .onAppear { s.short = settings.videoResolution == .p2160 && !VideoExportSettings.supports4K() ? 1080 : settings.videoResolution.rawValue; s.fps = settings.frameRate }
    }
    private func choice<C: View>(_ t: LocalizedStringKey, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 10) { Text(t).font(.headline); ScrollView(.horizontal, showsIndicators: false) { HStack { c() } } } }
    private func stat(_ t: LocalizedStringKey, _ v: String) -> some View { VStack(alignment: .leading, spacing: 3) { Text(t).font(.caption).foregroundStyle(.secondary); Text(v).font(.subheadline.weight(.semibold).monospacedDigit()) } }
    private func export() {
        var s = s; s.bitrate = bitrate; progress = 0; UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            // Lets a short export finish if the person switches apps.
            let bg = UIApplication.shared.beginBackgroundTask { task?.cancel() }
            do {
                let url = try await VideoExporter().export(project, media: media, settings: s) { p in Task { @MainActor in if progress != nil { progress = p } } }
                let thumb = try? await VideoTools.frame(url, at: min(0.5, project.duration / 2), maxSide: 900); result = (url, Files.size(url), thumb.map { UIImage(cgImage: $0) }, "\(s.container.rawValue) · \(Int(size.width)) × \(Int(size.height)) · \(s.fps) FPS"); AdService.shared.recordExport(.video)
            } catch { self.error = error.asAppError }
            progress = nil; UIApplication.shared.isIdleTimerDisabled = false; UIApplication.shared.endBackgroundTask(bg)
        }
    }
}

struct CanvasVideoExportView: View {
    let doc: CanvasDocument; let media: MediaStore
    @Environment(\.dismiss) private var dismiss
    @State private var short = 1080; @State private var progress: Double?; @State private var error: AppError?; @State private var task: Task<Void, Never>?; @State private var result: (URL, Int64, UIImage?)?
    var body: some View {
        NavigationStack {
            Group { if let r = result { ExportDoneView(url: r.0, preview: r.2, isVideo: true, bytes: r.1, detail: "MP4") { AdService.shared.exportFinished(); dismiss() } } else {
                VStack(alignment: .leading, spacing: 20) { Text("This design contains video, so it exports as a video up to 60 seconds long.").foregroundStyle(.secondary); HStack { ForEach([720, 1080, 1440, 2160], id: \.self) { n in Chip(title: VideoResolution(rawValue: n)?.title ?? "", active: short == n) { short = n } } }; GradientButton(title: "Export video", symbol: "arrow.down.circle.fill", action: export); Spacer() }.padding()
            } }.background(Theme.background).navigationTitle(result == nil ? "Export" : "").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { if result == nil { Button("Cancel") { task?.cancel(); dismiss() } } } }
        }.overlay { if let progress { BusyOverlay(title: String(localized: "Exporting…"), progress: progress) { task?.cancel() } } }.errorAlert($error)
    }
    private func export() { progress = 0; let d = doc, m = media, n = short; task = Task { do { let u = try await CanvasVideoExporter.export(d, media: m, short: n) { p in Task { @MainActor in if progress != nil { progress = p } } }; let t = try? await VideoTools.frame(u, at: 0.3, maxSide: 900); result = (u, Files.size(u), t.map { UIImage(cgImage: $0) }); AdService.shared.recordExport(.design) } catch { self.error = error.asAppError }; progress = nil } }
}
