import Vision
import CoreImage

/// Landmarks for one face in unit coordinates (bottom-left origin, like Core Image).
/// Lives in memory only while editing; never written to disk and never used to identify anyone.
struct FaceGeometry: Equatable {
    var box: CGRect
    var contour: [CGPoint], leftEye: [CGPoint], rightEye: [CGPoint], leftBrow: [CGPoint], rightBrow: [CGPoint]
    var nose: [CGPoint], noseCrest: [CGPoint], outerLips: [CGPoint], innerLips: [CGPoint]
    var leftPupil: CGPoint, rightPupil: CGPoint

    init?(_ o: VNFaceObservation) {
        guard let l = o.landmarks, let contour = l.faceContour, let le = l.leftEye, let re = l.rightEye, let lips = l.outerLips, let nose = l.nose else { return nil }
        let b = o.boundingBox
        func map(_ r: VNFaceLandmarkRegion2D?) -> [CGPoint] { r?.normalizedPoints.map { CGPoint(x: b.minX + $0.x * b.width, y: b.minY + $0.y * b.height) } ?? [] }
        box = b
        self.contour = map(contour); leftEye = map(le); rightEye = map(re); leftBrow = map(l.leftEyebrow); rightBrow = map(l.rightEyebrow)
        self.nose = map(nose); noseCrest = map(l.noseCrest); outerLips = map(lips); innerLips = map(l.innerLips)
        leftPupil = map(l.leftPupil).first ?? leftEye.centroid; rightPupil = map(l.rightPupil).first ?? rightEye.centroid
        guard self.contour.count >= 5, leftEye.count >= 4, rightEye.count >= 4, outerLips.count >= 6 else { return nil }
    }

    init(box: CGRect, contour: [CGPoint], leftEye: [CGPoint], rightEye: [CGPoint], leftBrow: [CGPoint], rightBrow: [CGPoint], nose: [CGPoint], noseCrest: [CGPoint], outerLips: [CGPoint], innerLips: [CGPoint]) {
        self.box = box; self.contour = contour; self.leftEye = leftEye; self.rightEye = rightEye; self.leftBrow = leftBrow; self.rightBrow = rightBrow
        self.nose = nose; self.noseCrest = noseCrest; self.outerLips = outerLips; self.innerLips = innerLips
        leftPupil = leftEye.centroid; rightPupil = rightEye.centroid
    }

    func mapped(_ f: (CGPoint) -> CGPoint) -> FaceGeometry {
        var g = self
        g.contour = contour.map(f); g.leftEye = leftEye.map(f); g.rightEye = rightEye.map(f); g.leftBrow = leftBrow.map(f); g.rightBrow = rightBrow.map(f)
        g.nose = nose.map(f); g.noseCrest = noseCrest.map(f); g.outerLips = outerLips.map(f); g.innerLips = innerLips.map(f)
        g.leftPupil = f(leftPupil); g.rightPupil = f(rightPupil)
        g.box = CGRect(origin: f(box.origin), size: .zero).union(CGRect(origin: f(CGPoint(x: box.maxX, y: box.maxY)), size: .zero))
        return g
    }
    func inPixels(_ rect: CGRect) -> FaceGeometry { mapped { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) } }

    /// Exponential smoothing against the previous frame, so beauty effects don't shimmer in video.
    func smoothed(from old: FaceGeometry, keep: CGFloat) -> FaceGeometry {
        func mix(_ a: [CGPoint], _ b: [CGPoint]) -> [CGPoint] { a.count == b.count ? zip(a, b).map { $0.lerp($1, 1 - keep) } : b }
        var g = self
        g.contour = mix(old.contour, contour); g.leftEye = mix(old.leftEye, leftEye); g.rightEye = mix(old.rightEye, rightEye)
        g.leftBrow = mix(old.leftBrow, leftBrow); g.rightBrow = mix(old.rightBrow, rightBrow); g.nose = mix(old.nose, nose); g.noseCrest = mix(old.noseCrest, noseCrest)
        g.outerLips = mix(old.outerLips, outerLips); g.innerLips = mix(old.innerLips, innerLips)
        g.leftPupil = old.leftPupil.lerp(leftPupil, 1 - keep); g.rightPupil = old.rightPupil.lerp(rightPupil, 1 - keep)
        return g
    }

    // Derived measures (valid in whichever space the points are in)
    var eyeMid: CGPoint { leftEye.centroid.lerp(rightEye.centroid, 0.5) }
    var eyeSpan: CGFloat { leftEye.centroid.distance(rightEye.centroid) }
    var mouth: CGPoint { outerLips.centroid }
    var chin: CGPoint { contour.max { $0.distance(eyeMid) < $1.distance(eyeMid) } ?? mouth }
    /// Unit vector from chin to forehead; follows head tilt.
    var up: CGPoint { (eyeMid - chin).unit }
    var right: CGPoint { CGPoint(x: up.y, y: -up.x) }
    var faceWidth: CGFloat { max((contour.first ?? .zero).distance(contour.last ?? .zero), eyeSpan * 1.6) }
    var roll: CGFloat { atan2(right.y, right.x) }

    /// Jaw contour closed over an estimated forehead.
    var oval: [CGPoint] {
        guard let a = contour.first, let b = contour.last else { return [] }
        let top = eyeMid + up * (eyeMid.distance(chin) * 0.62), centre = a.lerp(b, 0.5)
        var arc: [CGPoint] = []
        let rx = b.distance(centre), axis = (b - centre).unit, h = max((top - centre).dot(up), rx * 0.4)
        for i in 1..<12 { let t = CGFloat(i) / 12 * .pi; arc.append(centre + axis * (rx * cos(t)) + up * (h * sin(t))) }
        return contour + arc
    }
}

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    func dot(_ b: CGPoint) -> CGFloat { x * b.x + y * b.y }
    var length: CGFloat { hypot(x, y) }
    var unit: CGPoint { let l = length; return l > 0 ? CGPoint(x: x / l, y: y / l) : CGPoint(x: 0, y: 1) }
    func distance(_ b: CGPoint) -> CGFloat { hypot(x - b.x, y - b.y) }
    func lerp(_ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: x + (b.x - x) * t, y: y + (b.y - y) * t) }
}

extension Array where Element == CGPoint {
    var centroid: CGPoint { isEmpty ? .zero : reduce(.zero, +) * (1 / CGFloat(count)) }
    var bounds: CGRect {
        guard let f = first else { return .null }
        return dropFirst().reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
    func expanded(_ k: CGFloat) -> [CGPoint] { let c = centroid; return map { c + ($0 - c) * k } }
}

enum FaceDetector {
    /// Detects faces in an upright picture. Synchronous; call off the main thread.
    static func detect(in image: CIImage, longSide: CGFloat = 1280) -> [FaceGeometry] {
        // Hand Vision a finished bitmap. Lending it the shared drawing context would stall every preview while its model loads.
        guard let small = RenderContext.cgImage(image.atOrigin().fitted(longSide: longSide)) else { return [] }
        let request = VNDetectFaceLandmarksRequest()
        request.constellation = .constellation76Points
        do { try VNImageRequestHandler(cgImage: small, options: [:]).perform([request]) } catch { return [] }
        return (request.results ?? []).compactMap(FaceGeometry.init).sorted { $0.box.width > $1.box.width }
    }
    static func detect(in buffer: CVPixelBuffer) -> [FaceGeometry] {
        let request = VNDetectFaceLandmarksRequest()
        request.constellation = .constellation76Points
        do { try VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request]) } catch { return [] }
        return (request.results ?? []).compactMap(FaceGeometry.init)
    }
}

/// Keeps faces steady between video frames.
final class FaceSmoother {
    private var last: [FaceGeometry] = []
    private var misses = 0
    func update(_ faces: [FaceGeometry]) -> [FaceGeometry] {
        if faces.isEmpty { misses += 1; if misses > 6 { last = [] }; return last }
        misses = 0
        last = faces.map { face in
            guard let old = last.min(by: { $0.eyeMid.distance(face.eyeMid) < $1.eyeMid.distance(face.eyeMid) }), old.eyeMid.distance(face.eyeMid) < face.box.width * 0.5 else { return face }
            // Follow fast motion closely, hold still when the head is still.
            let motion = old.eyeMid.distance(face.eyeMid) / max(face.box.width, 0.001)
            return face.smoothed(from: old, keep: max(0.15, 0.72 - motion * 9))
        }
        return last
    }
    func reset() { last = []; misses = 0 }
}
