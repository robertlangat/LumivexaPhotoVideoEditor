import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// Everything one stretch of the timeline needs. Immutable, so render threads can share it.
final class EditInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    struct Source { let track: CMPersistentTrackID; let clip: VideoClip; let orientation: CGImagePropertyOrientation }
    struct Inset { let track: CMPersistentTrackID; let element: CanvasElement; let orientation: CGImagePropertyOrientation }
    let timeRange: CMTimeRange; let enablePostProcessing = false; let containsTweening = true; let passthroughTrackID = kCMPersistentTrackID_Invalid; let requiredSourceTrackIDs: [NSValue]?
    let front: Source; let back: Source?; let transition: TransitionKind; let insets: [Inset]; let project: VideoProject; let media: MediaStore; let drawOverlays: Bool
    init(range: CMTimeRange, front: Source, back: Source?, transition: TransitionKind, insets: [Inset], project: VideoProject, media: MediaStore, drawOverlays: Bool) {
        timeRange = range; self.front = front; self.back = back; self.transition = transition; self.insets = insets; self.project = project; self.media = media; self.drawOverlays = drawOverlays
        requiredSourceTrackIDs = ([front.track] + (back.map { [$0.track] } ?? []) + insets.map(\.track)).map { NSNumber(value: $0) }
    }
}

final class VideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    let sourcePixelBufferAttributes: [String: Any]? = [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA]]
    let requiredPixelBufferAttributesForRenderContext: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    private let queue = DispatchQueue(label: "video.compositor", qos: .userInitiated)
    private var smoothers: [UUID: FaceSmoother] = [:]
    private var lastTime = -1.0
    private let lock = NSLock(); private var cancelled = false

    func renderContextChanged(_ c: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() { lock.withLock { cancelled = true }; queue.async { self.lock.withLock { self.cancelled = false } } }
    func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            if lock.withLock({ cancelled }) { r.finishCancelledRequest(); return }
            autoreleasepool {
                guard let i = r.videoCompositionInstruction as? EditInstruction, let out = r.renderContext.newPixelBuffer() else { r.finish(with: AppError.unsupportedFormat); return }
                let t = r.compositionTime.seconds; if abs(t - lastTime) > 0.3 { smoothers.values.forEach { $0.reset() } }; lastTime = t
                let size = r.renderContext.size
                func frame(_ s: EditInstruction.Source) -> CIImage {
                    guard let b = r.sourceFrame(byTrackID: s.track) else { return CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)) }
                    return render(CIImage(cvPixelBuffer: b), s, i.project, i.media, size, t)
                }
                var img = frame(i.front)
                if let back = i.back { img = Transition.mix(i.transition, from: img, to: frame(back), progress: min(max((t - i.timeRange.start.seconds) / max(i.timeRange.duration.seconds, 0.001), 0), 1)) }
                let videos = Dictionary(uniqueKeysWithValues: i.insets.compactMap { n in r.sourceFrame(byTrackID: n.track).map { (n.element.id, CIImage(cvPixelBuffer: $0).oriented(n.orientation).atOrigin()) } })
                img = Self.overlays(img, i, videos, t, size)
                let total = i.project.duration
                if i.project.fadeIn > 0, t < i.project.fadeIn { img = img.mixed(with: .solid("000000", img.extent), amount: 1 - t / i.project.fadeIn) }
                if i.project.fadeOut > 0, t > total - i.project.fadeOut { img = img.mixed(with: .solid("000000", img.extent), amount: min(1, 1 - (total - t) / i.project.fadeOut)) }
                RenderContext.shared.render(img, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: RenderContext.sRGB)
                r.finish(withComposedVideoFrame: out)
            }
        }
    }

    private func render(_ raw: CIImage, _ s: EditInstruction.Source, _ p: VideoProject, _ media: MediaStore, _ size: CGSize, _ time: Double) -> CIImage {
        // Work at the size that is needed, not the size that was shot.
        var img = raw.oriented(s.orientation).atOrigin()
        let need = max(size.width, size.height) * 1.1; img = img.fitted(longSide: max(need, 480))
        let look = s.clip.look; var inputs = RenderInputs(media: media)
        if look.needsFaces { let sm = smoothers[s.clip.id] ?? FaceSmoother(); smoothers[s.clip.id] = sm; inputs.faces = sm.update(FaceDetector.detect(in: img, longSide: 720)) }
        if (look.adjustments[AdjustmentKind.whiteBalance.rawValue] ?? 0) > 0 { inputs.stats = ImageStats(img) }
        if s.clip.backgroundBlur > 0, let mask = try? Segmentation.person(img.fitted(longSide: 640), quality: .balanced) { inputs.mask = mask.applyingFilter("CIColorMatrix", parameters: ["inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0)]) }
        var state = look; if inputs.mask != nil { state.background.mode = .blur; state.background.blur = s.clip.backgroundBlur; state.background.feather = 60 }
        img = PhotoRenderer.render(img, state, inputs, time: time, live: true).atOrigin()
        return Self.place(img, p, size)
    }
    static func place(_ img: CIImage, _ p: VideoProject, _ size: CGSize) -> CIImage {
        let rect = CGRect(origin: .zero, size: size)
        if p.fill || abs(img.extent.width / img.extent.height - size.width / size.height) < 0.01 { return img.filling(rect).composited(over: .solid("000000", rect)) }
        let plate: CIImage = p.canvasBlur ? img.fitted(longSide: 360).filling(rect).blurred(max(size.width, size.height) * 0.03).applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.08]) : .solid(p.canvasColour, rect)
        return img.fitting(rect).composited(over: plate).cropped(to: rect)
    }
    static func overlays(_ base: CIImage, _ i: EditInstruction, _ videos: [UUID: CIImage], _ t: Double, _ size: CGSize) -> CIImage {
        let list = i.project.overlays.filter { i.drawOverlays || $0.isVideo || $0.faceAnchor != nil }; guard !list.isEmpty else { return base }
        var faces: [FaceGeometry] = []; if list.contains(where: { $0.faceAnchor != nil && t >= $0.start }) { faces = FaceDetector.detect(in: base, longSide: 720) }
        let total = i.project.duration, rect = CGRect(origin: .zero, size: size)
        return list.reduce(base) { out, e in
            guard let pose = ElementAnimator.pose(e, at: t, total: total), !(e.faceAnchor != nil && faces.isEmpty), !(e.isVideo && videos[e.id] == nil), let l = ElementRenderer.layer(e, canvas: size, media: i.media, pose: pose, faces: faces, video: videos[e.id]) else { return out }
            return l.composited(over: out).cropped(to: rect)
        }
    }
}

enum Transition {
    static func mix(_ k: TransitionKind, from a: CIImage, to b: CIImage, progress p0: Double) -> CIImage {
        let e = a.extent, p = CGFloat(p0), s = p * p * (3 - 2 * p), w = e.width, h = e.height
        func at(_ i: CIImage, _ x: CGFloat, _ y: CGFloat) -> CIImage { i.transformed(by: .init(translationX: x, y: y)) }
        func about(_ i: CIImage, _ scale: CGFloat, _ angle: CGFloat = 0) -> CIImage { i.transformed(by: CGAffineTransform(translationX: -e.midX, y: -e.midY).concatenating(CGAffineTransform(rotationAngle: angle).scaledBy(x: scale, y: scale)).concatenating(CGAffineTransform(translationX: e.midX, y: e.midY))) }
        func over(_ x: CIImage, _ y: CIImage) -> CIImage { x.composited(over: y).cropped(to: e) }
        func through(_ hex: String) -> CIImage { let c = CIImage.solid(hex, e); return p < 0.5 ? a.mixed(with: c, amount: p * 2) : c.mixed(with: b, amount: (p - 0.5) * 2) }
        switch k {
        case .none: return p < 0.5 ? a : b
        case .crossfade: return a.mixed(with: b, amount: s)
        case .dissolve:
            // Grain-by-grain, unlike the smooth crossfade.
            // Alpha is the one noise channel Core Image doesn't rescale when it un-premultiplies.
            guard let n = CIFilter.randomGenerator().outputImage else { return a.mixed(with: b, amount: s) }
            let g = max(min(w, h) / 220, 1), cells = n.transformed(by: .init(scaleX: g, y: g)).cropped(to: e), k: CGFloat = 8
            let m = cells.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: k), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: k), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: k), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: -k + s * (k + 1), y: -k + s * (k + 1), z: -k + s * (k + 1), w: 1)]).applyingFilter("CIColorClamp")
            return b.blended(over: a, mask: m)
        case .slideLeft: return over(at(b, w * (1 - s), 0), a)
        case .slideRight: return over(at(b, -w * (1 - s), 0), a)
        case .slideUp: return over(at(b, 0, -h * (1 - s)), a)
        case .slideDown: return over(at(b, 0, h * (1 - s)), a)
        case .push: return over(at(b, w * (1 - s), 0), at(a, -w * s, 0).composited(over: .solid("000000", e)))
        case .zoomIn: return about(a, 1 + s * 1.2).cropped(to: e).mixed(with: b, amount: s)
        case .zoomOut: return a.mixed(with: about(b, 2.2 - 1.2 * s).cropped(to: e), amount: s)
        case .flash: let c = CIImage.solid("FFFFFF", e), k = 1 - abs(p - 0.5) * 2; return (p < 0.5 ? a : b).mixed(with: c, amount: k * k)
        case .fadeBlack: return through("000000")
        case .fadeWhite: return through("FFFFFF")
        case .blur: let r = min(w, h) * 0.06 * (1 - abs(p - 0.5) * 2); return a.blurred(r).mixed(with: b.blurred(r), amount: s)
        case .spin:
            let first = p < 0.5, t = first ? s * 2 : (1 - s) * 2, i = first ? a : b
            return over(about(i, 1 - 0.35 * t, (first ? 1 : -1) * t * .pi / 2).opacity(1 - 0.4 * t), .solid("000000", e))
        case .swipe: let f = CIFilter.swipeTransition(); f.inputImage = a; f.targetImage = b; f.time = Float(p); f.extent = e; f.angle = 0; f.width = Float(w * 0.25); f.color = CIColor(red: 1, green: 1, blue: 1, alpha: 0.6); f.opacity = 0; return (f.outputImage ?? b).cropped(to: e)
        }
    }
}
