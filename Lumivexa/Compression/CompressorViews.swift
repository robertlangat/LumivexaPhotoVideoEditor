import SwiftUI
import PhotosUI
import AVFoundation
import CoreImage

enum CompressionLevel: String, CaseIterable, Identifiable { case low, medium, high, custom, target
    var id: String { rawValue }
    var title: String { switch self { case .low: String(localized: "Low"); case .medium: String(localized: "Medium"); case .high: String(localized: "High"); case .custom: String(localized: "Custom"); case .target: String(localized: "Target size") } } }

/// Pure sizing rules, kept apart from the interface so they can be tested.
struct VideoCompressionPlan: Equatable {
    var info: (bytes: Int64, duration: Double, short: Int, fps: Double, hasAudio: Bool)
    static func == (a: Self, b: Self) -> Bool { a.info.bytes == b.info.bytes && a.info.duration == b.info.duration }
    func settings(level: CompressionLevel, codec: VideoExportSettings.Codec, customShort: Int, customFPS: Int, customMbps: Double, targetMB: Double, aspect: Double) -> VideoExportSettings {
        var s = VideoExportSettings(); s.codec = codec; s.fps = max(1, min(Int(info.fps.rounded()), 60)); s.short = info.short
        let source = Double(info.bytes) * 8 / max(info.duration, 0.1)
        switch level {
        case .low: s.bitrate = Int(source * 0.7); s.audioBitrate = 128_000
        case .medium: s.short = min(info.short, 1080); s.bitrate = Int(source * 0.42); s.audioBitrate = 128_000
        case .high: s.short = min(info.short, 720); s.fps = min(s.fps, 30); s.bitrate = Int(source * 0.2); s.audioBitrate = 96_000
        case .custom: s.short = min(customShort, info.short); s.fps = customFPS; s.bitrate = Int(customMbps * 1_000_000)
        case .target:
            s.audioBitrate = 96_000; s.bitrate = VideoExportSettings.bitrate(forTarget: Int64(targetMB * 1_000_000), duration: info.duration, audio: info.hasAudio ? 96_000 : 0)
            // Fewer pixels look better than starved ones.
            for r in [1080, 720, 480, 360] where r < s.short { let long = aspect >= 1 ? Double(s.short) * aspect : Double(s.short) / aspect; if Double(s.bitrate) / (long * Double(s.short) * Double(s.fps)) < 0.04 { s.short = r } }
        }
        s.bitrate = max(s.bitrate, 150_000); if !info.hasAudio { s.audioBitrate = 0 }
        return s
    }
}

struct VideoCompressorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pick: PhotosPickerItem?; @State private var source: URL?; @State private var info: VideoTools.Info?; @State private var poster: UIImage?
    @State private var level = CompressionLevel.medium; @State private var codec = VideoExportSettings.Codec.h264; @State private var short = 720; @State private var fps = 30; @State private var mbps = 3.0; @State private var target = 15.0
    @State private var progress: Double?; @State private var result: (URL, Int64, CGSize)?; @State private var error: AppError?; @State private var loading = false; @State private var task: Task<Void, Never>?; @State private var saved = false
    private var settings: VideoExportSettings? { info.map { i in VideoCompressionPlan(info: (i.bytes, i.duration, Int(min(i.size.width, i.size.height)), i.fps, i.hasAudio)).settings(level: level, codec: codec, customShort: short, customFPS: fps, customMbps: mbps, targetMB: target, aspect: i.size.width / i.size.height) } }
    private var estimate: Int64 { guard let i = info, let s = settings else { return 0 }; return VideoExportSettings.estimatedBytes(bitrate: s.bitrate, audio: s.audioBitrate, duration: i.duration) }
    private func outSize(_ i: VideoTools.Info, _ s: VideoExportSettings) -> CGSize { let k = Double(s.short) / min(i.size.width, i.size.height); return CGSize(width: (i.size.width * k).rounded(), height: (i.size.height * k).rounded()) }

    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 20) {
                PhotosPicker(selection: $pick, matching: .videos) { if let poster { Image(uiImage: poster).resizable().scaledToFit().frame(maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 20)) } else { EmptyPick(title: "Choose a video", symbol: "film.stack") } }.accessibilityIdentifier("pick-video")
                if let i = info, let s = settings {
                    if let r = result { SizeResult(before: i.bytes, after: r.1); facts([("Original", "\(Int(i.size.width)) × \(Int(i.size.height))"), ("New", "\(Int(r.2.width)) × \(Int(r.2.height))")])
                        GradientButton(title: saved ? "Saved to Photos" : "Save to Photos", symbol: "square.and.arrow.down") { Task { do { try await PhotoLibrary.save(r.0, isVideo: true); saved = true; Haptics.success() } catch { self.error = error.asAppError } } }.disabled(saved)
                        ShareLink(item: r.0) { Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity, minHeight: 50).background(Theme.card, in: RoundedRectangle(cornerRadius: 18)) }
                        Button("Try other settings") { result = nil; saved = false }
                        Text("Your original video is untouched.").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(CompressionLevel.allCases) { l in Chip(title: l.title, active: level == l) { level = l } } } }
                        if level == .custom {
                            Picker("Resolution", selection: $short) { ForEach([360, 480, 720, 1080, 1440, 2160].filter { $0 <= Int(min(i.size.width, i.size.height)) }, id: \.self) { Text("\($0)p").tag($0) } }.pickerStyle(.segmented)
                            Picker("Frame rate", selection: $fps) { ForEach([24, 30, 60], id: \.self) { Text("\($0) FPS").tag($0) } }.pickerStyle(.segmented)
                            EditSlider(title: String(localized: "Bitrate"), value: $mbps, range: 0.3...40, defaultValue: 3, format: { String(format: "%.1f Mbps", $0) })
                        }
                        if level == .target { EditSlider(title: String(localized: "Target size"), value: $target, range: 1...max(Double(i.bytes) / 1_000_000, 2), defaultValue: 15, format: { String(format: "%.0f MB", $0) }); Text("15 MB suits most messaging apps; 25 MB suits email.").font(.caption).foregroundStyle(.secondary) }
                        if VideoExportSettings.hevcSupported { Picker("Encoding", selection: $codec) { Text("H.264 · plays everywhere").tag(VideoExportSettings.Codec.h264); Text("HEVC · smaller").tag(VideoExportSettings.Codec.hevc) }.pickerStyle(.segmented) }
                        let o = outSize(i, s); facts([("Original size", i.bytes.fileSize), ("Estimated", min(estimate, i.bytes * 2).fileSize), ("Original", "\(Int(i.size.width)) × \(Int(i.size.height))"), ("New", "\(Int(o.width)) × \(Int(o.height)) · \(s.fps) FPS")])
                        GradientButton(title: "Compress video", symbol: "arrow.down.right.and.arrow.up.left", action: run).accessibilityIdentifier("compress")
                    }
                }
            }.padding().frame(maxWidth: 620).frame(maxWidth: .infinity) }
            .background(Theme.background).navigationTitle("Compress Video").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { task?.cancel(); if let source { try? FileManager.default.removeItem(at: source) }; dismiss() } } }
        }
        .overlay { if let progress { BusyOverlay(title: String(localized: "Compressing…"), progress: progress) { task?.cancel() } } else if loading { BusyOverlay(title: String(localized: "Opening…")) } }
        .errorAlert($error).onChange(of: pick) { _, i in if let i { pick = nil; Task { await load(i) } } }
    }
    private func facts(_ l: [(LocalizedStringKey, String)]) -> some View { LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 14) { ForEach(l.indices, id: \.self) { i in VStack(alignment: .leading, spacing: 3) { Text(l[i].0).font(.caption).foregroundStyle(.secondary); Text(l[i].1).font(.subheadline.weight(.semibold).monospacedDigit()) } } }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 18)) }
    private func load(_ i: PhotosPickerItem) async {
        loading = true; defer { loading = false }
        do { guard let m = try await i.loadTransferable(type: PickedMovie.self) else { throw AppError.unreadableMedia }; let n = try await VideoTools.info(m.url); if let source { try? FileManager.default.removeItem(at: source) }
            source = m.url; info = n; result = nil; saved = false; poster = (try? await VideoTools.frame(m.url, at: min(0.5, n.duration / 2), maxSide: 900)).map { UIImage(cgImage: $0) }; short = min(720, Int(min(n.size.width, n.size.height))); target = min(15, Double(n.bytes) / 2_000_000)
        } catch { self.error = error.asAppError }
    }
    private func run() {
        guard let source, let info, let s = settings else { return }; progress = 0
        task = Task {
            do {
                let media = MediaStore(folder: source.deletingLastPathComponent()); let c = try await VideoTools.clip(source.lastPathComponent, media: media); var p = VideoProject(); p.clips = [c]
                let u = try await VideoExporter().export(p, media: media, settings: s) { v in Task { @MainActor in if progress != nil { progress = v } } }
                result = (u, Files.size(u), outSize(info, s)); Haptics.success(); AdService.shared.recordExport(.compressedVideo)
            } catch { self.error = error.asAppError }
            progress = nil
        }
    }
}

struct EmptyPick: View { let title: LocalizedStringKey, symbol: String
    var body: some View { VStack(spacing: 14) { Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(Theme.brand); Text(title).font(.headline).foregroundStyle(.primary) }.frame(maxWidth: .infinity, minHeight: 220).background(Theme.card, in: RoundedRectangle(cornerRadius: 24)).overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.purple.opacity(0.4), style: .init(lineWidth: 1.5, dash: [8, 6]))) } }
struct SizeResult: View { let before: Int64, after: Int64
    var body: some View { let cut = 1 - Double(after) / Double(max(before, 1))
        VStack(spacing: 8) { Text(cut > 0.005 ? "\(Int((cut * 100).rounded()))% smaller" : "Already well compressed").font(Theme.title(30)).foregroundStyle(Theme.brand); Text("\(before.fileSize) → \(after.fileSize)").font(.headline.monospacedDigit()); if cut <= 0.005 { Text("This file can't get smaller at this quality. Keep the original or pick a stronger setting.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) } }.frame(maxWidth: .infinity).padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 20)) } }

struct PhotoCompressorView: View {
    struct Item: Identifiable { let id = UUID(); let image: CIImage; let thumb: UIImage?; let before: Int64; var after: Int64?; var url: URL? }
    @Environment(\.dismiss) private var dismiss
    @State private var picks: [PhotosPickerItem] = []; @State private var items: [Item] = []; @State private var format = PhotoFormat.jpeg; @State private var quality = 70.0; @State private var side: Int?; @State private var useTarget = false; @State private var targetKB = 500.0
    @State private var progress: Double?; @State private var error: AppError?; @State private var task: Task<Void, Never>?; @State private var saved = false; @State private var custom = ""; @State private var estimate: Int64?
    private var done: Bool { !items.isEmpty && items.allSatisfy { $0.after != nil } }
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 20) {
                PhotosPicker(selection: $picks, maxSelectionCount: 100, matching: .images) { if items.isEmpty { EmptyPick(title: "Choose photos", symbol: "photo.stack") } else { Label("Choose other photos", systemImage: "photo.stack").font(.subheadline.weight(.semibold)) } }
                if !items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(items) { i in VStack(spacing: 4) { if let t = i.thumb { Image(uiImage: t).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14)) }; Text(i.after.map { "\(i.before.fileSize) → \($0.fileSize)" } ?? i.before.fileSize).font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary); Text("\(Int(i.image.extent.width))×\(Int(i.image.extent.height))").font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary) } } } }
                    if done {
                        SizeResult(before: items.reduce(0) { $0 + $1.before }, after: items.reduce(0) { $0 + ($1.after ?? 0) })
                        GradientButton(title: saved ? "Saved to Photos" : "Save to Photos", symbol: "square.and.arrow.down") { Task { do { for i in items { if let u = i.url { try await PhotoLibrary.save(u, isVideo: false) } }; saved = true; Haptics.success() } catch { self.error = error.asAppError } } }.disabled(saved)
                        ShareLink(items: items.compactMap(\.url)) { Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity, minHeight: 50).background(Theme.card, in: RoundedRectangle(cornerRadius: 18)) }
                        Button("Try other settings") { for i in items.indices { items[i].after = nil; items[i].url = nil }; saved = false }
                        Text("Compressed photos are saved as new files. Your originals are untouched.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else {
                        Picker("Format", selection: $format) { ForEach(PhotoFormat.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                        Toggle("Aim for a file size", isOn: $useTarget)
                        if useTarget { EditSlider(title: String(localized: "Size per photo"), value: $targetKB, range: 50...5000, defaultValue: 500, format: { $0 >= 1000 ? String(format: "%.1f MB", $0 / 1000) : "\(Int($0)) KB" }) } else if format.supportsQuality { EditSlider(title: String(localized: "Quality"), value: $quality, range: 10...100, defaultValue: 70, format: { "\(Int($0))%" }) }
                        ScrollView(.horizontal, showsIndicators: false) { HStack { Chip(title: String(localized: "Original size"), active: side == nil) { side = nil; custom = "" }; ForEach([3000, 2048, 1600, 1080], id: \.self) { n in Chip(title: "\(n) px", active: side == n) { side = n } } } }
                        TextField("Custom longest side, in pixels", text: $custom).keyboardType(.numberPad).textFieldStyle(.roundedBorder).onChange(of: custom) { if let n = Int(custom), n >= 16 { side = n } }
                        HStack { Text("Original total"); Spacer(); Text(items.reduce(0) { $0 + $1.before }.fileSize).bold() }; if let estimate { HStack { Text("Estimated total"); Spacer(); Text(estimate.fileSize).bold() } }
                        GradientButton(title: "Compress \(items.count) photos", symbol: "arrow.down.right.and.arrow.up.left", action: run)
                    }
                }
            }.padding().frame(maxWidth: 620).frame(maxWidth: .infinity) }
            .background(Theme.background).navigationTitle("Compress Photos").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { task?.cancel(); dismiss() } } }
        }
        .overlay { if let progress { BusyOverlay(title: String(localized: "Working…"), progress: progress) { task?.cancel() } } }.errorAlert($error)
        .onChange(of: picks) { _, p in if !p.isEmpty { picks = []; load(p) } }
        .task(id: "\(format.rawValue)\(Int(quality))\(side ?? 0)\(useTarget)\(Int(targetKB))\(items.count)") { await updateEstimate() }
    }
    private func load(_ p: [PhotosPickerItem]) {
        progress = 0
        task = Task { var out: [Item] = []
            for (n, i) in p.enumerated() { if Task.isCancelled { break }; if let d = try? await i.loadTransferable(type: Data.self), let img = CIImage(data: d, options: [.applyOrientationProperty: true]) { let t = await Task.detached { RenderContext.uiImage(img.atOrigin().fitted(longSide: 240)) }.value; out.append(Item(image: img.atOrigin(), thumb: t, before: Int64(d.count))) }; progress = Double(n + 1) / Double(p.count) }
            items = out; saved = false; progress = nil; if out.isEmpty && !p.isEmpty { error = .unreadableMedia } }
    }
    private func updateEstimate() async {
        guard let f = items.first, !done else { return }; if useTarget { estimate = Int64(targetKB * 1000) * Int64(items.count); return }
        try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return }; let fm = format, q = quality / 100, s = side, all = items.map(\.image)
        estimate = await Task.detached { let small = f.image.fitted(longSide: 1200); guard let d = try? PhotoExporter.encode(small, format: fm, quality: q) else { return nil }; let per = Double(d.count) / Double(small.extent.width * small.extent.height); return Int64(all.reduce(0.0) { t, i in let k = s.map { min(1, Double($0) / Double(max(i.extent.width, i.extent.height))) } ?? 1; return t + per * Double(i.extent.width * i.extent.height) * k * k * 0.9 }) }.value
    }
    private func run() {
        progress = 0; let fm = format, q = quality / 100, s = side, target = useTarget ? Int(targetKB * 1000) : nil
        task = Task {
            for i in items.indices { do { let img = items[i].image
                let r = try await Task.detached { let x = s.map { img.fitted(longSide: CGFloat($0)) } ?? img, d = try target.map { try PhotoExporter.encode(x, format: fm, targetBytes: $0) } ?? PhotoExporter.encode(x, format: fm, quality: q); return (try PhotoExporter.write(d, ext: fm.ext), Int64(d.count)) }.value
                try Task.checkCancellation(); items[i].url = r.0; items[i].after = r.1; progress = Double(i + 1) / Double(items.count) } catch { self.error = error.asAppError; break } }
            if done { Haptics.success(); AdService.shared.recordExport(.compressedPhoto) }; progress = nil
        }
    }
}
