import AVFoundation
import CoreImage
import Metal
import QuartzCore
import UIKit

enum CaptureAspect: String, CaseIterable, Identifiable { case square = "1:1", p34 = "3:4", l43 = "4:3", p916 = "9:16", l169 = "16:9", full = "Full"
    var id: String { rawValue }
    var ratio: Double? { switch self { case .square: 1; case .p34: 0.75; case .l43: 4 / 3; case .p916: 9 / 16; case .l169: 16 / 9; case .full: nil } }
}

/// The looks applied to live frames, stills and recordings alike.
struct CameraLook: Equatable { var filterID: String?; var filterIntensity = 100.0; var beauty: [String: Double] = [:]; var makeup: [String: MakeupLayer] = [:]
    var needsFaces: Bool { !beauty.isEmpty || !makeup.isEmpty }
    var state: EditState { var s = EditState(); s.filterID = filterID; s.filterIntensity = filterIntensity; s.beauty = beauty; s.makeup = makeup; return s }
}

struct CameraCapabilities: Equatable { var hasFront = false, hasBack = false, hasFlash = false, hasTorch = false; var maxZoom = 1.0; var minEV = -2.0, maxEV = 2.0; var modes: [VideoResolution: [Int]] = [:]; var slowMotion = 0 }

/// Owns the capture session. All session work happens on `queue`; frames arrive on `frames`.
final class CameraEngine: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera.session"), frames = DispatchQueue(label: "camera.frames", qos: .userInteractive), vision = DispatchQueue(label: "camera.vision", qos: .userInitiated)
    private let videoOut = AVCaptureVideoDataOutput(), audioOut = AVCaptureAudioDataOutput(), photoOut = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?, videoIn: AVCaptureDeviceInput?, audioIn: AVCaptureDeviceInput?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var photoHandlers: [Int64: PhotoHandler] = [:]
    private var sampleTimer: DispatchSourceTimer?
    private var observers: [NSObjectProtocol] = []

    // Shared with the frame queue, guarded by `lock`.
    private let lock = NSLock()
    private var _look = CameraLook(), _aspect = CaptureAspect.p34, _faces: [FaceGeometry] = [], _recorder: FrameRecorder?, _burst: ((CIImage) -> Void)?, _mirrorSaved = true, _front = true, _detecting = false, _angle: CGFloat = 90
    private let smoother = FaceSmoother()
    var look: CameraLook { get { lock.withLock { _look } } set { lock.withLock { _look = newValue } } }
    var aspect: CaptureAspect { get { lock.withLock { _aspect } } set { lock.withLock { _aspect = newValue } } }
    var mirrorSaved: Bool { get { lock.withLock { _mirrorSaved } } set { lock.withLock { _mirrorSaved = newValue } } }

    var onFrame: ((CIImage) -> Void)?
    var onFaces: ((Int) -> Void)?
    var onInterruption: (() -> Void)?
    private let media = MediaStore(folder: Files.temporary)

    // MARK: Setup
    func start(front: Bool, resolution: VideoResolution, fps: Int, slow: Bool, audio: Bool) async throws -> CameraCapabilities {
        #if targetEnvironment(simulator)
        startSample(front: front); return CameraCapabilities(hasFront: true, hasBack: true, maxZoom: 5, modes: [.p720: [24, 30, 60], .p1080: [24, 30, 60]])
        #else
        return try await withCheckedThrowingContinuation { c in queue.async { do { c.resume(returning: try self.configure(front: front, resolution: resolution, fps: fps, slow: slow, audio: audio)) } catch { c.resume(throwing: error) } } }
        #endif
    }
    func stop() { sampleTimer?.cancel(); sampleTimer = nil; queue.async { if self.session.isRunning { self.session.stopRunning() } } }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private static func find(_ p: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = p == .front ? [.builtInTrueDepthCamera, .builtInWideAngleCamera] : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: p).devices.first
    }
    static func format(_ d: AVCaptureDevice, height: Int, fps: Double) -> AVCaptureDevice.Format? {
        d.formats.filter { f in
            let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return Int(s.height) == height && Int(s.width) * 9 == Int(s.height) * 16 && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && $0.maxFrameRate >= fps } && CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        }.max { ($0.supportedMaxPhotoDimensions.map(\.width).max() ?? 0) < ($1.supportedMaxPhotoDimensions.map(\.width).max() ?? 0) }
    }

    private func configure(front: Bool, resolution: VideoResolution, fps: Int, slow: Bool, audio: Bool) throws -> CameraCapabilities {
        guard let cam = Self.find(front ? .front : .back) ?? Self.find(front ? .back : .front) else { throw AppError.cameraUnavailable }
        let isFront = cam.position == .front; lock.withLock { _front = isFront; _faces = [] }
        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        if let videoIn { session.removeInput(videoIn) }
        let input: AVCaptureDeviceInput
        do { input = try AVCaptureDeviceInput(device: cam) } catch { session.commitConfiguration(); throw AppError.cameraUnavailable }
        guard session.canAddInput(input) else { session.commitConfiguration(); throw AppError.cameraUnavailable }
        session.addInput(input); videoIn = input; device = cam
        if audio, audioIn == nil, let mic = AVCaptureDevice.default(for: .audio), let i = try? AVCaptureDeviceInput(device: mic), session.canAddInput(i) { session.addInput(i); audioIn = i }
        if !audio, let audioIn { session.removeInput(audioIn); self.audioIn = nil }
        if videoOut.sampleBufferDelegate == nil {
            videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]; videoOut.alwaysDiscardsLateVideoFrames = true
            videoOut.setSampleBufferDelegate(self, queue: frames); if session.canAddOutput(videoOut) { session.addOutput(videoOut) }
            audioOut.setSampleBufferDelegate(self, queue: frames); if session.canAddOutput(audioOut) { session.addOutput(audioOut) }
            if session.canAddOutput(photoOut) { session.addOutput(photoOut) }
            let nc = NotificationCenter.default
            observers = [
                nc.addObserver(forName: .AVCaptureSessionWasInterrupted, object: session, queue: nil) { [weak self] _ in self?.onInterruption?() },
                nc.addObserver(forName: .AVCaptureSessionInterruptionEnded, object: session, queue: nil) { [weak self] _ in self?.queue.async { self?.session.startRunning() } },
                nc.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: nil) { [weak self] _ in self?.queue.async { self?.session.startRunning() } },
            ]
        }

        var caps = CameraCapabilities(hasFront: Self.find(.front) != nil, hasBack: Self.find(.back) != nil, hasFlash: cam.hasFlash, hasTorch: cam.hasTorch, maxZoom: min(Double(cam.maxAvailableVideoZoomFactor), 10), minEV: Double(cam.minExposureTargetBias), maxEV: Double(cam.maxExposureTargetBias))
        for r in [VideoResolution.p720, .p1080, .p2160] { let ok = [24, 30, 60].filter { Self.format(cam, height: r.rawValue, fps: Double($0)) != nil }; if !ok.isEmpty { caps.modes[r] = ok } }
        caps.slowMotion = [240, 120].first { Self.format(cam, height: 1080, fps: Double($0)) != nil || Self.format(cam, height: 720, fps: Double($0)) != nil } ?? 0
        let rate = Double(slow ? caps.slowMotion : fps)
        let wanted = Self.format(cam, height: slow ? 1080 : resolution.rawValue, fps: rate) ?? Self.format(cam, height: 720, fps: rate) ?? Self.format(cam, height: 1080, fps: 30)
        if (try? cam.lockForConfiguration()) != nil {
            if let wanted {
                cam.activeFormat = wanted
                let use = wanted.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= rate && $0.minFrameRate <= rate } ? rate : 30
                let d = CMTime(value: 1, timescale: CMTimeScale(use)); cam.activeVideoMinFrameDuration = d; cam.activeVideoMaxFrameDuration = d
            }
            if cam.isSmoothAutoFocusSupported { cam.isSmoothAutoFocusEnabled = true }
            cam.unlockForConfiguration()
        }
        if let big = cam.activeFormat.supportedMaxPhotoDimensions.max(by: { $0.width < $1.width }) { photoOut.maxPhotoDimensions = big }
        photoOut.maxPhotoQualityPrioritization = .quality
        if let c = videoOut.connection(with: .video) {
            let angle = lock.withLock { _angle }
            if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = isFront }
            if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .standard }
        }
        session.commitConfiguration()
        rotation = AVCaptureDevice.RotationCoordinator(device: cam, previewLayer: nil)
        if !session.isRunning { session.startRunning() }
        return caps
    }

    /// Turns the live picture with the interface. iPhone stays portrait; iPad can be held any way round.
    func setInterface(_ o: UIInterfaceOrientation) {
        let front = lock.withLock { _front }
        // 0° is each sensor's own landscape: right-way-up for the rear camera, the opposite for the front.
        let angle: CGFloat = switch o { case .landscapeRight: front ? 180 : 0; case .landscapeLeft: front ? 0 : 180; case .portraitUpsideDown: 270; default: 90 }
        lock.withLock { _angle = angle }
        queue.async { if let c = self.videoOut.connection(with: .video), c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle } }
    }

    // MARK: Controls
    private func withDevice(_ f: @escaping (AVCaptureDevice) -> Void) { queue.async { guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }; f(d); d.unlockForConfiguration() } }
    func zoom(_ z: Double) { withDevice { $0.videoZoomFactor = min(max(z, $0.minAvailableVideoZoomFactor), $0.maxAvailableVideoZoomFactor) } }
    func exposure(_ ev: Double) { withDevice { $0.setExposureTargetBias(min(max(Float(ev), $0.minExposureTargetBias), $0.maxExposureTargetBias)) } }
    func torch(_ on: Bool) { withDevice { if $0.hasTorch && $0.isTorchModeSupported(.on) { $0.torchMode = on ? .on : .off } } }
    /// `unit` is a point on the upright, on-screen picture, top-left origin.
    func focus(_ unit: CGPoint) {
        let (front, angle) = lock.withLock { (_front, _angle) }
        withDevice { d in
            // Undo the mirroring, then the rotation, to get back to the sensor's own landscape space.
            let x = front ? 1 - unit.x : unit.x, y = unit.y
            let p = switch angle { case 0: CGPoint(x: x, y: y); case 180: CGPoint(x: 1 - x, y: 1 - y); case 270: CGPoint(x: 1 - y, y: x); default: CGPoint(x: y, y: 1 - x) }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = p; if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus } }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = p; if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
        }
    }

    // MARK: Stills
    func capture(flash: AVCaptureDevice.FlashMode, highQuality: Bool) async throws -> (original: CIImage, edited: CIImage) {
        let raw: CIImage
        #if targetEnvironment(simulator)
        guard let s = Samples.image("portrait") else { throw AppError.cameraUnavailable }; raw = s
        #else
        raw = try await withCheckedThrowingContinuation { (c: CheckedContinuation<CIImage, Error>) in
            queue.async {
                guard self.session.isRunning, self.photoOut.connection(with: .video)?.isActive == true else { c.resume(throwing: AppError.cameraUnavailable); return }
                let s = AVCapturePhotoSettings(); s.photoQualityPrioritization = highQuality ? .quality : .balanced; s.maxPhotoDimensions = self.photoOut.maxPhotoDimensions
                if self.photoOut.supportedFlashModes.contains(flash) { s.flashMode = flash }
                if let conn = self.photoOut.connection(with: .video) {
                    if let a = self.rotation?.videoRotationAngleForHorizonLevelCapture, conn.isVideoRotationAngleSupported(a) { conn.videoRotationAngle = a }
                    if conn.isVideoMirroringSupported { conn.automaticallyAdjustsVideoMirroring = false; conn.isVideoMirrored = self.lock.withLock { self._front && self._mirrorSaved } }
                }
                let h = PhotoHandler { [weak self] r in self?.queue.async { self?.photoHandlers[s.uniqueID] = nil }; c.resume(with: r) }
                self.photoHandlers[s.uniqueID] = h; self.photoOut.capturePhoto(with: s, delegate: h)
            }
        }
        #endif
        let look = look, aspect = aspect, media = media
        return try await Task.detached(priority: .userInitiated) {
            // Crop first, then run the exact recipe the preview showed on fresh landmarks at full size.
            let img = Self.crop(raw.atOrigin(), aspect)
            var inputs = RenderInputs(media: media); if look.needsFaces { inputs.faces = FaceDetector.detect(in: img) }
            guard let a = RenderContext.cgImage(img), let b = RenderContext.cgImage(PhotoRenderer.render(img, look.state, inputs)) else { throw AppError.unreadableMedia }
            return (CIImage(cgImage: a), CIImage(cgImage: b))
        }.value
    }
    /// Consecutive processed frames, for burst shooting.
    func burst(_ count: Int) async -> [CIImage] {
        await withCheckedContinuation { c in
            var out: [CIImage] = []; var skip = 0
            lock.withLock { _burst = { [weak self] img in
                skip += 1; guard skip % 3 == 0, out.count < count else { return }
                if let cg = RenderContext.cgImage(img) { out.append(CIImage(cgImage: cg)) }
                if out.count == count { self?.lock.withLock { self?._burst = nil }; c.resume(returning: out) }
            } }
        }
    }

    /// Centre crop. A sideways phone swaps the ratio, so 3:4 stays "the tall one" as framed.
    static func crop(_ i: CIImage, _ a: CaptureAspect) -> CIImage {
        guard let r = a.ratio else { return i }
        let e = i.extent, landscape = e.width > e.height, ratio = landscape ? 1 / r : r
        let w = min(e.width, e.height * ratio).rounded(.down), h = min(e.height, w / ratio).rounded(.down)
        return i.cropped(to: CGRect(x: (e.midX - w / 2).rounded(), y: (e.midY - h / 2).rounded(), width: w, height: h)).atOrigin()
    }

    // MARK: Video
    var isRecording: Bool { lock.withLock { _recorder != nil } }
    func startRecording(fps: Int, slowFactor: Double, audio: Bool) {
        let angle = rotation.map { $0.videoRotationAngleForHorizonLevelCapture - lock.withLock { _angle } } ?? 0
        let r = FrameRecorder(url: Files.temp("mp4"), fps: fps, slow: slowFactor, audio: audio && slowFactor == 1, rotation: angle, flip: lock.withLock { _front && !_mirrorSaved }); lock.withLock { _recorder = r }
    }
    func stopRecording() async throws -> URL {
        let r = lock.withLock { let r = _recorder; _recorder = nil; return r }
        guard let r else { throw AppError.cancelled }
        return try await withCheckedThrowingContinuation { c in frames.async { r.finish { c.resume(with: $0) } } }
    }

    private func process(_ image: CIImage, time: CMTime, buffer: CVPixelBuffer?) {
        let (look, aspect, faces, recorder, burst) = lock.withLock { (_look, _aspect, _faces, _recorder, _burst) }
        if look.needsFaces { detect(image) }
        var s = look.state; s.adjustments = [:]
        // A smaller preview leaves headroom, and a hot phone gets a smaller one still. Recordings always use the full frame.
        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let base = recorder == nil && burst == nil ? image.fitted(longSide: hot ? 960 : 1920) : image
        let out = Self.crop(PhotoRenderer.render(base, s, RenderInputs(faces: look.needsFaces ? faces : [], media: media), time: time.seconds, live: true), aspect)
        onFrame?(out); recorder?.append(out, time); burst?(out)
    }
    private func detect(_ image: CIImage) {
        guard lock.withLock({ if _detecting { return false }; _detecting = true; return true }) else { return }
        let small = image.fitted(longSide: 720)
        vision.async { [self] in
            let f = smoother.update(FaceDetector.detect(in: small, longSide: 720)); lock.withLock { _faces = f; _detecting = false }; onFaces?(f.count)
        }
    }

    /// Simulator only: a still picture stands in for the camera so every other step can run.
    private func startSample(front: Bool) {
        guard let s = Samples.image(front ? "portrait" : "sunset"), let cg = RenderContext.cgImage(s.fitted(longSide: 640)) else { return }
        lock.withLock { _front = front }
        let img = CIImage(cgImage: cg), t = DispatchSource.makeTimerSource(queue: frames); sampleTimer?.cancel()
        t.schedule(deadline: .now(), repeating: 1.0 / 4); t.setEventHandler { [weak self] in self?.process(img, time: CMClockGetTime(CMClockGetHostTimeClock()), buffer: nil) }; t.resume(); sampleTimer = t
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput b: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOut { lock.withLock { _recorder }?.append(audio: b); return }
        guard let px = CMSampleBufferGetImageBuffer(b) else { return }
        autoreleasepool { process(CIImage(cvPixelBuffer: px), time: CMSampleBufferGetPresentationTimeStamp(b), buffer: px) }
    }
}

private final class PhotoHandler: NSObject, AVCapturePhotoCaptureDelegate {
    private var done: ((Result<CIImage, Error>) -> Void)?
    init(_ done: @escaping (Result<CIImage, Error>) -> Void) { self.done = done }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let d = photo.fileDataRepresentation(), let i = CIImage(data: d, options: [.applyOrientationProperty: true]) { done?(.success(i)) } else { done?(.failure(error ?? AppError.cameraUnavailable)) }; done = nil
    }
}

/// Writes processed frames, so the file is exactly what the preview showed.
final class FrameRecorder {
    private let url: URL, fps: Int, slow: Double, wantsAudio: Bool, rotation: Double, flip: Bool
    private var writer: AVAssetWriter?, video: AVAssetWriterInput?, audio: AVAssetWriterInput?, adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var first: CMTime?, frames = 0, size = CGSize.zero
    init(url: URL, fps: Int, slow: Double, audio: Bool, rotation: Double, flip: Bool) { self.url = url; self.fps = fps; self.slow = slow; wantsAudio = audio; self.rotation = rotation; self.flip = flip }

    private func setup(_ e: CGRect) {
        size = CGSize(width: Int(e.width) / 2 * 2, height: Int(e.height) / 2 * 2)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
        let rate = Int(size.width * size.height * Double(max(fps, 30)) * 0.12)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: fps]])
        v.expectsMediaDataInRealTime = true; v.transform = CGAffineTransform(rotationAngle: rotation * .pi / 180)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height), kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        if w.canAdd(v) { w.add(v) }
        if wantsAudio { let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000]); a.expectsMediaDataInRealTime = true; if w.canAdd(a) { w.add(a); audio = a } }
        w.startWriting(); writer = w; video = v
    }
    func append(_ image: CIImage, _ t: CMTime) {
        if writer == nil { setup(image.extent) }
        guard let writer, writer.status == .writing, let video, let pool = adaptor?.pixelBufferPool else { return }
        if first == nil { first = t; writer.startSession(atSourceTime: .zero) }
        guard video.isReadyForMoreMediaData else { return }
        var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b); guard let b else { return }
        let img = flip ? image.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: image.extent.width, ty: 0)) : image
        RenderContext.shared.render(img, to: b, bounds: CGRect(origin: .zero, size: size), colorSpace: RenderContext.sRGB)
        if adaptor!.append(b, withPresentationTime: CMTimeMultiplyByFloat64(t - first!, multiplier: slow)) { frames += 1 }
    }
    func append(audio b: CMSampleBuffer) {
        guard let first, let audio, audio.isReadyForMoreMediaData, writer?.status == .writing else { return }
        let t = CMSampleBufferGetPresentationTimeStamp(b) - first; guard t >= .zero else { return }
        var info = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(b), presentationTimeStamp: t, decodeTimeStamp: .invalid), copy: CMSampleBuffer?
        // Keep per-sample duration; only the start moves.
        CMSampleBufferGetSampleTimingInfo(b, at: 0, timingInfoOut: &info); info.presentationTimeStamp = t; info.decodeTimeStamp = .invalid
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: 1, sampleTimingArray: &info, sampleBufferOut: &copy)
        if let copy { audio.append(copy) }
    }
    func finish(_ done: @escaping (Result<URL, Error>) -> Void) {
        guard let writer, writer.status == .writing, frames > 0 else { writer?.cancelWriting(); done(.failure(writer?.error.map { AppError.exportFailed($0.localizedDescription) } ?? AppError.cancelled)); return }
        video?.markAsFinished(); audio?.markAsFinished()
        writer.finishWriting { [self] in writer.status == .completed ? done(.success(url)) : done(.failure(AppError.exportFailed(writer.error?.localizedDescription ?? ""))) }
    }
}

/// Shows processed frames. Drawing happens on the caller's queue, never on the main thread; when the GPU falls
/// behind, `nextDrawable` holds the camera queue back and late frames are dropped before any work is done on them.
final class PreviewView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    init() {
        super.init(frame: .zero)
        metal.device = RenderContext.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = false; metal.isOpaque = true; metal.colorspace = RenderContext.sRGB; backgroundColor = .black
        target = metal
    }
    required init?(coder: NSCoder) { nil }
    /// Set once on the main thread; CAMetalLayer hands out drawables on any thread.
    private var target: CAMetalLayer?
    override func layoutSubviews() {
        super.layoutSubviews(); let s = window?.screen.scale ?? traitCollection.displayScale, size = CGSize(width: bounds.width * s, height: bounds.height * s)
        if size.width > 0, size.height > 0, size != metal.drawableSize { metal.drawableSize = size }
    }
    func show(_ img: CIImage) {
        guard let target, target.drawableSize.width > 1, let drawable = target.nextDrawable(), let buffer = RenderContext.queue?.makeCommandBuffer() else { return }
        let area = CGRect(x: 0, y: 0, width: drawable.texture.width, height: drawable.texture.height), k = area.width / img.extent.width
        let fitted = img.transformed(by: .init(scaleX: k, y: k)), placed = fitted.transformed(by: .init(translationX: 0, y: (area.height - fitted.extent.height) / 2)).composited(over: CIImage(color: .black).cropped(to: area))
        RenderContext.shared.render(placed, to: drawable.texture, commandBuffer: buffer, bounds: area, colorSpace: RenderContext.sRGB)
        buffer.present(drawable); buffer.commit()
    }
}
