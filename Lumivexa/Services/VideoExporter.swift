import AVFoundation
import CoreImage
import UIKit

struct VideoExportSettings: Equatable {
    enum Codec: String, CaseIterable, Identifiable { case h264 = "H.264", hevc = "HEVC"; var id: String { rawValue }; var type: AVVideoCodecType { self == .h264 ? .h264 : .hevc } }
    enum Container: String, CaseIterable, Identifiable { case mp4 = "MP4", mov = "MOV"; var id: String { rawValue }; var type: AVFileType { self == .mp4 ? .mp4 : .mov }; var ext: String { rawValue.lowercased() } }
    var short = 1080, fps = 30, codec = Codec.h264, container = Container.mp4, bitrate = 10_000_000, audioBitrate = 160_000

    static func recommendedBitrate(size: CGSize, fps: Int, codec: Codec, quality: Double = 0.8) -> Int {
        let perPixel = 0.045 + 0.13 * quality   // bits per pixel per frame
        return Int(size.width * size.height * Double(fps) * perPixel * (codec == .hevc ? 0.62 : 1))
    }
    static func estimatedBytes(bitrate: Int, audio: Int, duration: Double) -> Int64 { Int64(Double(bitrate + audio) * duration / 8 * 1.01) }
    static func bitrate(forTarget bytes: Int64, duration: Double, audio: Int) -> Int { max(Int(Double(bytes) * 8 * 0.95 / max(duration, 0.1)) - audio, 80_000) }
    static var hevcSupported: Bool { AVAssetExportSession.allExportPresets().contains(AVAssetExportPresetHEVCHighestQuality) }
    static func supports4K() -> Bool { UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.physicalMemory > 2_800_000_000 }
}

/// Frame-accurate reader → compositor → writer. One path for the editor and the compressor.
final class VideoExporter: @unchecked Sendable {
    private let lock = NSLock(); private var cancelled = false; private var reader: AVAssetReader?
    func cancel() { lock.withLock { cancelled = true; reader?.cancelReading() } }
    private var isCancelled: Bool { lock.withLock { cancelled } }

    func export(_ project: VideoProject, media: MediaStore, settings s: VideoExportSettings, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await withTaskCancellationHandler { try await run(project, media, s, progress) } onCancel: { self.cancel() }
    }

    private func run(_ p: VideoProject, _ media: MediaStore, _ s: VideoExportSettings, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let duration = p.duration; try Files.requireSpace(VideoExportSettings.estimatedBytes(bitrate: s.bitrate, audio: s.audioBitrate, duration: duration))
        let size = p.renderSize(short: s.short), built = try await CompositionBuilder.build(p, media: media, size: size, fps: s.fps, drawOverlays: true)
        let url = Files.temp(s.container.ext), reader = try AVAssetReader(asset: built.asset), writer = try AVAssetWriter(outputURL: url, fileType: s.container.type)
        lock.withLock { self.reader = reader }
        reader.timeRange = CMTimeRange(start: .zero, duration: CompositionBuilder.time(duration))
        let vOut = AVAssetReaderVideoCompositionOutput(videoTracks: built.asset.tracks(withMediaType: .video), videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        vOut.videoComposition = built.video; vOut.alwaysCopiesSampleData = false; guard reader.canAdd(vOut) else { throw AppError.unsupportedFormat }; reader.add(vOut)
        var compression: [String: Any] = [AVVideoAverageBitRateKey: s.bitrate, AVVideoExpectedSourceFrameRateKey: s.fps, AVVideoMaxKeyFrameIntervalDurationKey: 2]
        if s.codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let vSettings: [String: Any] = [AVVideoCodecKey: s.codec.type, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]
        guard writer.canApply(outputSettings: vSettings, forMediaType: .video) else { throw AppError.unsupportedDevice("\(s.codec.rawValue) \(Int(size.width))×\(Int(size.height))") }
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings); vIn.expectsMediaDataInRealTime = false; writer.add(vIn)
        var aIn: AVAssetWriterInput?, aOut: AVAssetReaderAudioMixOutput?
        let sound = built.asset.tracks(withMediaType: .audio)
        if !sound.isEmpty {
            let o = AVAssetReaderAudioMixOutput(audioTracks: sound, audioSettings: nil); o.audioMix = built.audio; o.audioTimePitchAlgorithm = .spectral
            if reader.canAdd(o) { reader.add(o); aOut = o; let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: s.audioBitrate]); i.expectsMediaDataInRealTime = false; writer.add(i); aIn = i }
        }
        guard reader.startReading() else { throw AppError.exportFailed(reader.error?.localizedDescription ?? "") }
        guard writer.startWriting() else { throw AppError.exportFailed(writer.error?.localizedDescription ?? "") }
        writer.startSession(atSourceTime: .zero)
        let keepGoing = { [self] in !isCancelled }
        let meter = ProgressMeter(progress)
        await withTaskGroup(of: Void.self) { g in
            g.addTask { await Self.pump(vOut, vIn, "export.video", keepGoing) { b in meter.report(min(CMSampleBufferGetPresentationTimeStamp(b).seconds / max(duration, 0.01), 0.99)) } }
            if let aOut, let aIn { g.addTask { await Self.pump(aOut, aIn, "export.audio", keepGoing) { _ in } } }
        }
        if isCancelled { writer.cancelWriting(); try? FileManager.default.removeItem(at: url); throw CancellationError() }
        if reader.status == .failed { writer.cancelWriting(); try? FileManager.default.removeItem(at: url); throw AppError.exportFailed(reader.error?.localizedDescription ?? "") }
        writer.endSession(atSourceTime: CompositionBuilder.time(duration))
        await writer.finishWriting()
        guard writer.status == .completed else { let e = writer.error as NSError?; try? FileManager.default.removeItem(at: url); throw e?.code == AVError.diskFull.rawValue ? AppError.insufficientStorage : AppError.exportFailed(e?.localizedDescription ?? "") }
        progress(1); return url
    }

    static func pump(_ out: AVAssetReaderOutput, _ input: AVAssetWriterInput, _ label: String, _ go: @escaping () -> Bool, _ tick: @escaping (CMSampleBuffer) -> Void) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            var finished = false
            input.requestMediaDataWhenReady(on: DispatchQueue(label: label)) {
                while input.isReadyForMoreMediaData, !finished {
                    let more: Bool = autoreleasepool { guard go(), let b = out.copyNextSampleBuffer() else { return false }; tick(b); return input.append(b) }
                    if !more { finished = true; input.markAsFinished(); c.resume() }
                }
            }
        }
    }
}

/// Passes on whole percentage points only. A 60 FPS export would otherwise redraw the screen thousands of times.
final class ProgressMeter: @unchecked Sendable {
    private let send: @Sendable (Double) -> Void; private var last = -1
    init(_ send: @escaping @Sendable (Double) -> Void) { self.send = send }
    func report(_ p: Double) { let n = Int(p * 100); if n > last { last = n; send(p) } }
}

/// One-off conversions the editor needs.
enum VideoTools {
    struct Info { var duration = 0.0, size = CGSize.zero, fps = 30.0, hasAudio = false, bytes: Int64 = 0, bitrate = 0.0 }
    static func info(_ url: URL) async throws -> Info {
        let a = AVURLAsset(url: url); guard let v = try await a.loadTracks(withMediaType: .video).first else { throw AppError.unsupportedFormat }
        let (n, t, f, r) = try await v.load(.naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate), box = CGRect(origin: .zero, size: n).applying(t)
        let d = try await v.load(.timeRange).duration.seconds; guard d > 0, box.width != 0 else { throw AppError.unsupportedFormat }
        return Info(duration: d, size: CGSize(width: abs(box.width), height: abs(box.height)), fps: Double(f), hasAudio: try await !a.loadTracks(withMediaType: .audio).isEmpty, bytes: Files.size(url), bitrate: Double(r))
    }
    static func clip(_ file: String, media: MediaStore) async throws -> VideoClip { let i = try await info(media.url(file)); var c = VideoClip(file: file, length: i.duration); c.width = i.size.width; c.height = i.size.height; c.hasAudio = i.hasAudio; return c }

    static func frame(_ url: URL, at t: Double, maxSide: CGFloat = 0) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url)); g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = maxSide > 0 ? .positiveInfinity : .zero; g.requestedTimeToleranceAfter = maxSide > 0 ? .positiveInfinity : .zero
        if maxSide > 0 { g.maximumSize = CGSize(width: maxSide, height: maxSide) }
        return try await g.image(at: CompositionBuilder.time(t)).image
    }

    /// A still picture as a video clip; used for photos on the timeline and freeze frames.
    static func still(_ image: CIImage, seconds: Double, to url: URL) async throws {
        let img = image.atOrigin().fitted(longSide: 1920), size = CGSize(width: max(Int(img.extent.width) / 2 * 2, 2), height: max(Int(img.extent.height) / 2 * 2, 2))
        let (w, input, adaptor) = try writer(url, size, bitrate: 8_000_000); w.startWriting(); w.startSession(atSourceTime: .zero)
        let b = try buffer(adaptor); RenderContext.shared.render(img, to: b, bounds: CGRect(origin: .zero, size: size), colorSpace: RenderContext.sRGB)
        for i in 0...Int(seconds * 30) { while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }; adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) }
        input.markAsFinished(); await w.finishWriting(); if w.status != .completed { throw AppError.exportFailed(w.error?.localizedDescription ?? "") }
    }

    /// Plays a file backwards. Reads short windows from the end, so memory use doesn't grow with length. Sound is dropped.
    static func reverse(_ source: URL, to url: URL, progress: @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: source); guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw AppError.unsupportedFormat }
        let (natural, t, rate, range) = try await track.load(.naturalSize, .preferredTransform, .estimatedDataRate, .timeRange), total = range.duration.seconds
        let (w, input, adaptor) = try writer(url, natural, bitrate: max(Int(rate), 4_000_000)); input.transform = t; w.startWriting(); w.startSession(atSourceTime: .zero)
        let area = natural.width * natural.height, window = area > 4_000_000 ? 0.25 : 0.6; var end = total
        while end > 0.0005 {
            try Task.checkCancellation(); let start = max(end - window, 0)
            let r = try AVAssetReader(asset: asset); r.timeRange = CMTimeRange(start: range.start + CompositionBuilder.time(start), end: range.start + CompositionBuilder.time(end))
            let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]); o.alwaysCopiesSampleData = false; r.add(o); r.startReading()
            var frames: [(CVPixelBuffer, Double)] = []
            while let s = o.copyNextSampleBuffer() { let at = (CMSampleBufferGetPresentationTimeStamp(s) - range.start).seconds; if at >= start - 0.0001, at < end - 0.0001, let b = CMSampleBufferGetImageBuffer(s) { frames.append((b, at)) } }
            if r.status == .failed { throw AppError.exportFailed(r.error?.localizedDescription ?? "") }
            for (b, at) in frames.reversed() { while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }; if !adaptor.append(b, withPresentationTime: CompositionBuilder.time(max(total - at - 1 / 60, 0))) { break } }
            end = start; progress(1 - end / total)
        }
        input.markAsFinished(); w.endSession(atSourceTime: CompositionBuilder.time(total)); await w.finishWriting(); if w.status != .completed { throw AppError.exportFailed(w.error?.localizedDescription ?? "") }
    }

    static func extractAudio(_ source: URL, to url: URL) async throws {
        let a = AVURLAsset(url: source); guard try await !a.loadTracks(withMediaType: .audio).isEmpty else { throw AppError.exportFailed(String(localized: "This video has no sound.")) }
        guard let e = AVAssetExportSession(asset: a, presetName: AVAssetExportPresetAppleM4A) else { throw AppError.unsupportedFormat }
        e.outputURL = url; e.outputFileType = .m4a; await e.export(); if e.status != .completed { throw AppError.exportFailed(e.error?.localizedDescription ?? "") }
    }

    static func writer(_ url: URL, _ size: CGSize, bitrate: Int) throws -> (AVAssetWriter, AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor) {
        try? FileManager.default.removeItem(at: url)
        let w = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mov" ? .mov : .mp4)
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate]]); i.expectsMediaDataInRealTime = false
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height), kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        guard w.canAdd(i) else { throw AppError.unsupportedFormat }; w.add(i); return (w, i, a)
    }
    static func buffer(_ a: AVAssetWriterInputPixelBufferAdaptor) throws -> CVPixelBuffer { var b: CVPixelBuffer?; if let p = a.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, p, &b) }; guard let b else { throw AppError.insufficientStorage }; return b }
}

/// Exports a template or collage whose slots hold video. Clips shorter than the longest one loop.
enum CanvasVideoExporter {
    static func export(_ d: CanvasDocument, media: MediaStore, short: Int, fps: Int = 30, progress: @Sendable (Double) -> Void) async throws -> URL {
        let slots = d.elements.filter { $0.isVideo && !$0.hidden && $0.file != nil }; guard !slots.isEmpty else { throw AppError.missingMedia }
        var gens: [(UUID, AVAssetImageGenerator, Double)] = [], longest = 0.0, soundURL: URL?
        for s in slots {
            let u = media.url(s.file!), i = try await VideoTools.info(u), g = AVAssetImageGenerator(asset: AVURLAsset(url: u))
            g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60); g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60); g.maximumSize = CGSize(width: 1920, height: 1920)
            gens.append((s.id, g, i.duration)); if i.duration > longest { longest = i.duration }; if soundURL == nil, i.hasAudio { soundURL = u }
        }
        longest = min(longest, 60)
        // Everything that doesn't move is flattened once: layers before the first video, and each run between videos.
        let k = Double(short) / min(d.width, d.height), size = CGSize(width: (d.width * k / 2).rounded() * 2, height: (d.height * k / 2).rounded() * 2), rect = CGRect(origin: .zero, size: size)
        enum Part { case flat(CIImage), video(CanvasElement) }
        var parts: [Part] = [], run = CanvasRenderer.background(d.background, size: size, media: media)
        func bake() { if let cg = RenderContext.cgImage(run.cropped(to: rect)) { parts.append(.flat(CIImage(cgImage: cg))) }; run = CIImage(color: .clear).cropped(to: rect) }
        for e in d.elements where !e.hidden { if slots.contains(where: { $0.id == e.id }) { bake(); parts.append(.video(e)) } else if let l = ElementRenderer.layer(e, canvas: size, media: media) { run = l.composited(over: run).cropped(to: rect) } }
        bake()
        let silent = Files.temp("mp4"), (w, input, adaptor) = try VideoTools.writer(silent, size, bitrate: VideoExportSettings.recommendedBitrate(size: size, fps: fps, codec: .h264)); w.startWriting(); w.startSession(atSourceTime: .zero)
        let count = max(Int(longest * Double(fps)), 1)
        for n in 0..<count {
            try Task.checkCancellation(); let t = Double(n) / Double(fps); var frames: [UUID: CIImage] = [:]
            for (id, g, len) in gens { if let cg = try? await g.image(at: CompositionBuilder.time(t.truncatingRemainder(dividingBy: max(len - 0.05, 0.05)))).image { frames[id] = CIImage(cgImage: cg) } }
            let img = parts.reduce(CIImage(color: .black).cropped(to: rect)) { out, p in switch p { case .flat(let i): return i.composited(over: out); case .video(let e): return (ElementRenderer.layer(e, canvas: size, media: media, video: frames[e.id])?.composited(over: out).cropped(to: rect)) ?? out } }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            let b = try VideoTools.buffer(adaptor); RenderContext.shared.render(img, to: b, bounds: rect, colorSpace: RenderContext.sRGB); adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))); progress(Double(n) / Double(count) * 0.95)
        }
        input.markAsFinished(); await w.finishWriting(); guard w.status == .completed else { throw AppError.exportFailed(w.error?.localizedDescription ?? "") }
        guard let soundURL else { return silent }
        let comp = AVMutableComposition(), va = AVURLAsset(url: silent), sa = AVURLAsset(url: soundURL)
        guard let v = try await va.loadTracks(withMediaType: .video).first, let a = try await sa.loadTracks(withMediaType: .audio).first, let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: 1), let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: 2) else { return silent }
        let vr = try await v.load(.timeRange), ar = try await a.load(.timeRange); try cv.insertTimeRange(vr, of: v, at: .zero); try ca.insertTimeRange(CMTimeRange(start: ar.start, duration: min(ar.duration, vr.duration)), of: a, at: .zero)
        let out = Files.temp("mp4"); guard let e = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { return silent }
        e.outputURL = out; e.outputFileType = .mp4; await e.export(); if e.status == .completed { try? FileManager.default.removeItem(at: silent); return out }; return silent
    }
}
