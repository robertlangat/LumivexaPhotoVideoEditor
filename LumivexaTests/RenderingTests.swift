import XCTest
import CoreImage
@testable import Lumivexa

final class RenderingTests: XCTestCase {
    func testMetalKernelsLoad() { XCTAssertTrue(Kernels.allLoaded) }

    func testUntouchedPhotoIsUnchanged() { let i = Fixture.photo; XCTAssertEqual(Pixels(PhotoRenderer.render(i, EditState(), Fixture.inputs())).meanDifference(Pixels(i)), 0, accuracy: 0.01) }

    func testEveryAdjustmentDoesSomething() {
        let i = Fixture.photo.fitted(longSide: 300), base = Pixels(i); var inputs = Fixture.inputs(); inputs.stats = ImageStats(i)
        for k in AdjustmentKind.allCases { var s = EditState(); s[k] = 80; let p = Pixels(PhotoRenderer.render(i, s, inputs)); XCTAssertEqual([p.w, p.h], [base.w, base.h]); XCTAssertGreaterThan(p.meanDifference(base), 0.4, k.rawValue) }
    }
    func testEveryCreativeEffectDoesSomething() {
        let i = Fixture.photo.fitted(longSide: 300), base = Pixels(i)
        for e in CreativeEffect.allCases { let p = Pixels(EffectsEngine.apply(e, intensity: 0.9, to: i)); XCTAssertEqual([p.w, p.h], [base.w, base.h], e.rawValue); XCTAssertGreaterThan(p.meanDifference(base), 0.25, e.rawValue); XCTAssertEqual(p[p.w / 2, p.h / 2].w, 255, e.rawValue) }
    }
    func testCurvesHSLAndBalance() {
        XCTAssertEqual(ColourMath.curve(CurveSet.line, 0.37), 0.37, accuracy: 1e-9)
        var p = GradeParameters(); p.hsl = (0..<8).map { _ in .zero }; p.hsl[0] = SIMD3(0, -1, 0)
        let red = ColourMath.grade(SIMD3(0.8, 0.2, 0.2), p), blue = ColourMath.grade(SIMD3(0.2, 0.3, 0.8), p)
        XCTAssertLessThan(red.max() - red.min(), 0.05); XCTAssertEqual(blue.z, 0.8, accuracy: 0.01)
        var b = GradeParameters(); b.balance = [.zero, SIMD3(0.5, 0, 0), .zero]; let g = ColourMath.grade(SIMD3(repeating: 0.5), b); XCTAssertGreaterThan(g.x, g.y + 0.05)
    }

    // MARK: Geometry
    func testGeometryRoundTrip() {
        var g = GeometryState(); g.quarterTurns = 1; g.straighten = 12; g.flipH = true; g.perspectiveV = 0.3; g.crop = UnitRect(x: 0.1, y: 0.2, w: 0.6, h: 0.5)
        let t = GeometryTransform(g, source: CGSize(width: 1200, height: 800))
        for p in [CGPoint(x: 0.2, y: 0.3), CGPoint(x: 0.9, y: 0.1)] { let q = t.toOutput(t.toSource(p)); XCTAssertEqual(q.x, p.x, accuracy: 1e-6); XCTAssertEqual(q.y, p.y, accuracy: 1e-6) }
    }
    func testStraightenLeavesNoEmptyCorners() {
        let white = CIImage.solid("FFFFFF", CGRect(x: 0, y: 0, width: 300, height: 200))
        for a in [-45.0, -10, 7, 30] { var s = EditState(); s.geometry.straighten = a; s.geometry.perspectiveH = 0.4; let p = Pixels(PhotoRenderer.render(white, s, Fixture.inputs())); for (x, y) in [(2, 2), (p.w - 3, 2), (2, p.h - 3), (p.w - 3, p.h - 3)] { XCTAssertGreaterThan(p[x, y].x, 250, "\(a)°") } }
    }
    func testRotateAndCropSize() {
        var s = EditState(); s.geometry.quarterTurns = 1; s.geometry.crop = UnitRect(x: 0, y: 0, w: 0.5, h: 1)
        let i = Fixture.photo, e = PhotoRenderer.render(i, s, Fixture.inputs()).extent; XCTAssertEqual(e.width, i.extent.height * 0.5, accuracy: 1); XCTAssertEqual(e.height, i.extent.width, accuracy: 1)
    }
    func testClockwiseRotationMovesTopLeftToTopRight() {
        let e = CGRect(x: 0, y: 0, width: 100, height: 100), i = CIImage.solid("FF0000", CGRect(x: 0, y: 50, width: 50, height: 50)).composited(over: .solid("0000FF", e))
        var s = EditState(); s.geometry.quarterTurns = 1; let p = Pixels(PhotoRenderer.render(i, s, Fixture.inputs())); XCTAssertGreaterThan(p[75, 25].x, 200); XCTAssertLessThan(p[25, 25].x, 60)
    }

    // MARK: Faces
    func testEveryBeautyToolChangesTheFaceAndLeavesTheBackdropAlone() {
        let (img, face) = Fixture.face(), base = Pixels(img), corner = CGRect(x: 0, y: 0, width: 90, height: 90)
        for t in BeautyTool.allCases where t != .teeth && t != .texture { let p = Pixels(BeautyEngine.apply([t.rawValue: 100], faces: [face], to: img)); XCTAssertGreaterThan(p.meanDifference(base, in: CGRect(x: 150, y: 90, width: 300, height: 430)), 0.02, t.rawValue); XCTAssertEqual(p.meanDifference(base, in: corner), 0, accuracy: 0.05, t.rawValue) }
    }
    func testSmoothingKeepsTextureAndEyes() {
        let (img, face) = Fixture.face(), base = Pixels(img), p = Pixels(BeautyEngine.apply([BeautyTool.smooth.rawValue: 100], faces: [face], to: img))
        func roughness(_ q: Pixels) -> Double { var s = 0.0; for y in 300..<380 { for x in 270..<330 { s += Double(abs(q[x, y].y - q[x + 1, y].y)) } }; return s }
        XCTAssertLessThan(roughness(p), roughness(base) * 0.9); XCTAssertGreaterThan(roughness(p), roughness(base) * 0.15)
        XCTAssertLessThan(p.meanDifference(base, in: CGRect(x: 214, y: 246, width: 40, height: 14)), 2.5)
    }
    func testEveryMakeupToolPaintsWhereItShould() {
        let (img, face) = Fixture.face(), base = Pixels(img)
        for t in MakeupTool.allCases { let p = Pixels(MakeupEngine.apply([t.rawValue: MakeupLayer(colour: t.palette[0], opacity: 1, intensity: 1)], faces: [face], to: img)); XCTAssertGreaterThan(p.meanDifference(base), 0.004, t.rawValue); XCTAssertEqual(p.meanDifference(base, in: CGRect(x: 0, y: 0, width: 90, height: 90)), 0, accuracy: 0.05, t.rawValue) }
        let lips = Pixels(MakeupEngine.apply(["lipstick": MakeupLayer(colour: "C2183F", opacity: 1, intensity: 1)], faces: [face], to: img)); XCTAssertGreaterThan(lips.meanDifference(base, in: CGRect(x: 270, y: 402, width: 60, height: 8)), 8); XCTAssertEqual(lips.meanDifference(base, in: CGRect(x: 180, y: 220, width: 240, height: 60)), 0, accuracy: 0.1)
    }
    func testNoFaceMeansNoChange() { let i = Fixture.photo; XCTAssertEqual(Pixels(BeautyEngine.apply(["smooth": 100], faces: [], to: i)).meanDifference(Pixels(i)), 0) }

    // MARK: Retouch
    func testObjectRemovalRebuildsTheTexture() {
        // Diagonal stripes with a red square on top.
        let w = 160, h = 120; var px = [UInt8](repeating: 255, count: w * h * 4), clean = px, mask = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { let v: UInt8 = (x + y) / 8 % 2 == 0 ? 210 : 70, i = (y * w + x) * 4; for c in 0..<3 { px[i + c] = v; clean[i + c] = v }; if (65..<92).contains(x) && (45..<72).contains(y) { px[i] = 255; px[i + 1] = 0; px[i + 2] = 0; mask[y * w + x] = 255 } } }
        let out = Inpainter.fill(.init(width: w, height: h, rgba: px), mask: mask); var err = 0, n = 0
        for i in 0..<(w * h) { if mask[i] > 0 { err += abs(Int(out.rgba[i * 4 + 1]) - Int(clean[i * 4 + 1])); n += 1 } else { XCTAssertEqual(out.rgba[i * 4], px[i * 4]) } }
        XCTAssertLessThan(Double(err) / Double(n), 35)
    }
    func testRemovalPatchAndCloneRender() throws {
        let m = Fixture.media(), i = Fixture.photo; let op = try RetouchEngine.makePatch(RetouchOp(kind: .remove, points: [.init(0.5, 0.5), .init(0.55, 0.5)], radius: 0.04), on: i, media: m); XCTAssertTrue(m.exists(op.patchFile))
        var s = EditState(); s.retouch = [op]; let a = Pixels(i), b = Pixels(PhotoRenderer.render(i, s, RenderInputs(media: m))); XCTAssertGreaterThan(b.meanDifference(a), 0.01); XCTAssertEqual(b.meanDifference(a, in: CGRect(x: 0, y: 0, width: 80, height: 80)), 0, accuracy: 0.05)
        s.retouch = [RetouchOp(kind: .clone, points: [.init(0.2, 0.2)], radius: 0.05, offset: .init(0.4, 0.3))]; XCTAssertGreaterThan(Pixels(PhotoRenderer.render(i, s, RenderInputs(media: m))).meanDifference(a), 0.05)
    }
    func testBackgroundReplacementUsesTheMask() {
        let i = Fixture.photo, e = i.extent; var n = Fixture.inputs(); n.mask = CIImage.solid("FFFFFF", CGRect(x: 0, y: 0, width: e.width / 2, height: e.height)).composited(over: .solid("000000", e))
        var s = EditState(); s.background.mode = .colour; s.background.colours = ["00FF00", "000000"]; s.background.feather = 0; var p = Pixels(PhotoRenderer.render(i, s, n)); XCTAssertEqual(p[p.w - 10, 50], SIMD4(0, 255, 0, 255)); XCTAssertNotEqual(p[10, 50], SIMD4(0, 255, 0, 255))
        s.background.mode = .transparent; p = Pixels(PhotoRenderer.render(i, s, n)); XCTAssertEqual(p[p.w - 10, 50].w, 0); XCTAssertEqual(p[10, 50].w, 255)
    }
    func testFramesBrushesAndLayers() {
        let i = Fixture.photo.fitted(longSide: 400), base = Pixels(i)
        for f in FrameStyle.allCases where f != .none { var s = EditState(); s.frame.style = f; XCTAssertNotNil(RenderContext.cgImage(PhotoRenderer.render(i, s, Fixture.inputs())), f.rawValue) }
        for b in BrushKind.allCases where b != .restore { var s = EditState(); s.strokes = [BrushStroke(kind: b, points: [.init(0.3, 0.5), .init(0.6, 0.55), .init(0.7, 0.4)], radius: 0.06)]; let p = Pixels(PhotoRenderer.render(i, s, Fixture.inputs())); XCTAssertTrue(p.meanDifference(base) > 0.02 || p[Int(Double(p.w) * 0.6), Int(Double(p.h) * 0.53)].w < 10, b.rawValue) }
        var t = CanvasElement.text("Hello"); t.text?.curve = 0.5; t.text?.colours = ["8B5CF6", "EC4899"]; t.text?.outlineWidth = 0.4; var s = EditState(); s.elements = [t, .sticker(StickerLibrary.shared.all[0].id, canvas: i.extent.size)]; XCTAssertGreaterThan(Pixels(PhotoRenderer.render(i, s, Fixture.inputs())).meanDifference(base), 1)
    }

    // MARK: Intelligence
    func testAutoEnhanceBrightensADarkPhoto() {
        let dark = Fixture.photo.applyingFilter("CIExposureAdjust", parameters: ["inputEV": -2]), a = ImageStats(dark); var s = EditState(); a.automaticAdjustments().forEach { s[$0] = $1 }; var n = Fixture.inputs(); n.stats = a
        XCTAssertGreaterThan(ImageStats(PhotoRenderer.render(dark, s, n)).meanLuma, a.meanLuma + 0.08)
        var low = EditState(); low.lowLight = 100; XCTAssertGreaterThan(ImageStats(PhotoRenderer.render(dark, low, n)).meanLuma, a.meanLuma + 0.04)
    }
    func testSmartCropKeepsTheFocusInside() { let f = CGRect(x: 0.7, y: 0.6, width: 0.15, height: 0.2), r = SmartCrop.rect(around: f, imageAspect: 1.5, aspect: 1); XCTAssertTrue(r.cg.insetBy(dx: -0.01, dy: -0.01).contains(f)); XCTAssertEqual(r.w * 1.5 / r.h, 1, accuracy: 0.001) }
    func testUpscalerQuadruplesWithTheRealModel() async throws {
        let small = Fixture.bake(Fixture.photo.fitted(longSide: 120)); let out = try await Upscaler.shared.enhance(small, scale: 4) { _ in }
        XCTAssertEqual(out.extent.width, small.extent.width * 4, accuracy: 3)
        // Same scene, so shrinking it again must land close to where we started.
        let back = out.transformed(by: .init(scaleX: small.extent.width / out.extent.width, y: small.extent.height / out.extent.height), highQualityDownsample: true); XCTAssertLessThan(Pixels(back.cropped(to: small.extent)).meanDifference(Pixels(small)), 12)
        let a = XCTAttachment(image: RenderContext.uiImage(out)!); a.lifetime = .keepAlways; a.name = "upscaled"; add(a)
    }
    func testUpscalerTilesCoverEverything() { for n in [100, 256, 257, 700, 2048] { let g = Upscaler.grid(length: n, tile: 256, overlap: 16); XCTAssertEqual(g.first, 0); XCTAssertGreaterThanOrEqual(g.last! + 256, n); for (a, b) in zip(g, g.dropFirst()) { XCTAssertLessThanOrEqual(b - a, 224) } } }
}
