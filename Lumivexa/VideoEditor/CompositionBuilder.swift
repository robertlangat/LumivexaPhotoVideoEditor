import AVFoundation

struct BuiltComposition { let asset: AVMutableComposition; let video: AVMutableVideoComposition; let audio: AVMutableAudioMix; let insets: [EditInstruction.Inset]; let sources: [EditInstruction.Source] }

/// Turns a `VideoProject` into something AVFoundation can play and export.
enum CompositionBuilder {
    static func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }

    static func build(_ p: VideoProject, media: MediaStore, size: CGSize, fps: Int, drawOverlays: Bool) async throws -> BuiltComposition {
        guard !p.clips.isEmpty else { throw AppError.missingMedia }
        let comp = AVMutableComposition(), mix = AVMutableAudioMix(); var params: [AVMutableAudioMixInputParameters] = []
        let lanes = (0..<2).compactMap { _ in comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) }
        let voices = (0..<2).compactMap { _ in comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
        guard lanes.count == 2, voices.count == 2 else { throw AppError.exportFailed("") }
        let gains = voices.map { AVMutableAudioMixInputParameters(track: $0) }
        var sources: [EditInstruction.Source] = []; var used = [false, false]
        let segments = p.segments

        for s in segments {
            let c = p.clips[s.index], lane = s.index % 2, url = media.url(c.activeFile)
            guard FileManager.default.fileExists(atPath: url.path) else { throw AppError.missingMedia }
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let v = try await asset.loadTracks(withMediaType: .video).first else { throw AppError.unsupportedFormat }
            let range = try await v.load(.timeRange), orientation = orientation(try await v.load(.preferredTransform))
            // Never ask for media past the end of the track; that is what makes black frames.
            let start = min(c.activeStart, max(range.duration.seconds - 0.04, 0)), len = min(c.sourceDuration, range.duration.seconds - start)
            let src = CMTimeRange(start: range.start + time(start), duration: time(len)), at = time(s.start), out = time(c.duration)
            try lanes[lane].insertTimeRange(src, of: v, at: at)
            lanes[lane].scaleTimeRange(CMTimeRange(start: at, duration: src.duration), toDuration: out)
            if !c.isMuted, let a = try await asset.loadTracks(withMediaType: .audio).first {
                let ar = try await a.load(.timeRange), piece = CMTimeRange(start: ar.start + time(start), duration: src.duration).intersection(ar)
                if piece.duration > .zero {
                    try voices[lane].insertTimeRange(piece, of: a, at: at); used[lane] = true
                    let scaled = CMTimeMultiplyByFloat64(piece.duration, multiplier: 1 / c.speed)
                    voices[lane].scaleTimeRange(CMTimeRange(start: at, duration: piece.duration), toDuration: scaled)
                    let g = gains[lane], vol = Float(c.volume), before = s.index > 0 ? p.overlap(after: s.index - 1) : 0
                    if before > 0 { g.setVolumeRamp(fromStartVolume: 0, toEndVolume: vol, timeRange: CMTimeRange(start: at, duration: time(before))) } else { g.setVolume(vol, at: at) }
                    if s.overlap > 0 { g.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0, timeRange: CMTimeRange(start: time(s.end - s.overlap), duration: time(s.overlap))) }
                }
            }
            sources.append(.init(track: lanes[lane].trackID, clip: c, orientation: orientation))
        }
        for i in 0..<2 { if used[i] { params.append(gains[i]) } else { comp.removeTrack(voices[i]) } }
        if segments.count == 1 { comp.removeTrack(lanes[1]) }
        let total = p.duration

        for a in p.audio where a.start < total {
            let url = media.url(a.file); guard FileManager.default.fileExists(atPath: url.path) else { throw AppError.missingMedia }
            let asset = AVURLAsset(url: url)
            guard let t = try await asset.loadTracks(withMediaType: .audio).first, let lane = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let full = try await t.load(.timeRange), len = min(a.duration, total - a.start, full.duration.seconds - a.trimStart); guard len > 0.02 else { comp.removeTrack(lane); continue }
            try lane.insertTimeRange(CMTimeRange(start: full.start + time(a.trimStart), duration: time(len)), of: t, at: time(a.start))
            let g = AVMutableAudioMixInputParameters(track: lane), vol = Float(a.volume); g.setVolume(vol, at: time(a.start))
            if a.fadeIn > 0 { g.setVolumeRamp(fromStartVolume: 0, toEndVolume: vol, timeRange: CMTimeRange(start: time(a.start), duration: time(min(a.fadeIn, len / 2)))) }
            if a.fadeOut > 0 { let f = min(a.fadeOut, len / 2); g.setVolumeRamp(fromStartVolume: vol, toEndVolume: 0, timeRange: CMTimeRange(start: time(a.start + len - f), duration: time(f))) }
            params.append(g)
        }
        var insets: [EditInstruction.Inset] = []
        for e in p.overlays where e.isVideo && e.start < total {
            guard let f = e.file else { continue }; let asset = AVURLAsset(url: media.url(f))
            guard let t = try await asset.loadTracks(withMediaType: .video).first, let lane = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let r = try await t.load(.timeRange), len = min((e.end ?? total) - e.start, total - e.start, r.duration.seconds); guard len > 0.04 else { comp.removeTrack(lane); continue }
            try lane.insertTimeRange(CMTimeRange(start: r.start, duration: time(len)), of: t, at: time(e.start))
            insets.append(.init(track: lane.trackID, element: e, orientation: orientation(try await t.load(.preferredTransform))))
        }
        mix.inputParameters = params
        return BuiltComposition(asset: comp, video: videoComposition(p, sources, insets, media: media, size: size, fps: fps, drawOverlays: drawOverlays), audio: mix, insets: insets, sources: sources)
    }

    /// Cheap to rebuild: used on its own when only the look changed, so playback doesn't restart.
    static func videoComposition(_ p: VideoProject, _ sources: [EditInstruction.Source], _ insets: [EditInstruction.Inset], media: MediaStore, size: CGSize, fps: Int, drawOverlays: Bool) -> AVMutableVideoComposition {
        let vc = AVMutableVideoComposition(); vc.customVideoCompositorClass = VideoCompositor.self; vc.renderSize = size; vc.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        vc.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; vc.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; vc.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let fresh = zip(sources, p.clips).map { EditInstruction.Source(track: $0.track, clip: $1, orientation: $0.orientation) }
        let insets = insets.compactMap { i in p.overlays.first { $0.id == i.element.id }.map { EditInstruction.Inset(track: i.track, element: $0, orientation: i.orientation) } }
        var list: [EditInstruction] = [], cursor = CMTime.zero
        func add(_ end: CMTime, _ a: EditInstruction.Source, _ b: EditInstruction.Source?, _ t: TransitionKind) {
            guard end > cursor else { return }
            let r = CMTimeRange(start: cursor, end: end)
            // Ask only for picture-in-picture tracks that exist in this stretch.
            list.append(EditInstruction(range: r, front: a, back: b, transition: t, insets: insets, project: p, media: media, drawOverlays: drawOverlays)); cursor = end
        }
        for s in p.segments where fresh.indices.contains(s.index) {
            add(time(s.end - s.overlap), fresh[s.index], nil, .none)
            if s.overlap > 0, fresh.indices.contains(s.index + 1) { add(time(s.end), fresh[s.index], fresh[s.index + 1], p.clips[s.index].transition.kind) }
        }
        vc.instructions = list; return vc
    }

    static func orientation(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        let deg = (Int((atan2(t.b, t.a) * 180 / .pi).rounded()) + 360) % 360, mirrored = t.a * t.d - t.b * t.c < 0
        switch deg { case 90: return mirrored ? .leftMirrored : .right; case 180: return mirrored ? .downMirrored : .down; case 270: return mirrored ? .rightMirrored : .left; default: return mirrored ? .upMirrored : .up }
    }
}
