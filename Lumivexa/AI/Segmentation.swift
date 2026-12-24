import Vision
import CoreImage

/// Subject cut-outs with Apple's on-device models.
enum Segmentation {
    /// Greyscale mask the size of `image` (white = subject).
    static func mask(for image: CIImage, anySubject: Bool) throws -> CIImage {
        let source = image.atOrigin().fitted(longSide: 1536)
        if anySubject, let m = try? foreground(source) { return stretch(m, to: image.extent) }
        if let m = try person(source, quality: .accurate) { return stretch(m, to: image.extent) }
        throw AppError.noSubject
    }

    private static func foreground(_ image: CIImage) throws -> CIImage {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(ciImage: image)
        try handler.perform([request])
        guard let r = request.results?.first, !r.allInstances.isEmpty else { throw AppError.noSubject }
        return CIImage(cvPixelBuffer: try r.generateScaledMaskForImage(forInstances: r.allInstances, from: handler))
    }

    static func person(_ image: CIImage, quality: VNGeneratePersonSegmentationRequest.QualityLevel) throws -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest(); request.qualityLevel = quality; request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try VNImageRequestHandler(ciImage: image).perform([request])
        guard let buffer = request.results?.first?.pixelBuffer else { return nil }
        let mask = CIImage(cvPixelBuffer: buffer)
        return ImageStats(mask).meanRGB.x > 0.004 ? mask : nil
    }

    private static func stretch(_ mask: CIImage, to e: CGRect) -> CIImage {
        // One-channel buffers arrive as red only; copy red to every channel so it works as a mask anywhere.
        let grey = mask.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
        return grey.transformed(by: .init(scaleX: e.width / mask.extent.width, y: e.height / mask.extent.height)).transformed(by: .init(translationX: e.minX, y: e.minY)).cropped(to: e)
    }
}

enum SmartCrop {
    /// Best crop of the requested shape around what people look at first. Unit rect, top-left origin.
    static func suggest(for image: CIImage, aspect: Double?) -> UnitRect {
        let small = image.atOrigin().fitted(longSide: 768)
        let attention = VNGenerateAttentionBasedSaliencyImageRequest(), faces = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(ciImage: small).perform([attention, faces])
        var focus = CGRect.null
        for o in attention.results?.first?.salientObjects ?? [] { focus = focus.union(o.boundingBox) }
        for f in faces.results ?? [] { focus = focus.union(f.boundingBox.insetBy(dx: -f.boundingBox.width * 0.4, dy: -f.boundingBox.height * 0.5)) }
        if focus.isNull { focus = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6) }
        focus.origin.y = 1 - focus.maxY
        return rect(around: focus.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)), imageAspect: image.extent.width / image.extent.height, aspect: aspect)
    }

    static func rect(around focus: CGRect, imageAspect: Double, aspect: Double?) -> UnitRect {
        let target = (aspect ?? imageAspect) / imageAspect                    // unit-space aspect
        var w = min(1, max(focus.width * 1.25, focus.height * 1.25 * target)), h = w / target
        if h > 1 { h = 1; w = target }
        if w > 1 { w = 1; h = 1 / target }
        let x = min(max(focus.midX - w / 2, 0), 1 - w), y = min(max(focus.midY - h * 0.48, 0), 1 - h)
        return UnitRect(x: x, y: y, w: w, h: h)
    }
}
