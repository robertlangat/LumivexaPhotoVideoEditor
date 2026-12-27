import XCTest
import CoreImage
import AVFoundation
@testable import Lumivexa

final class ProjectAndExportTests: XCTestCase {
    func testUndoRedo() {
        var h = History(1); h.commit(2); h.commit(3); h.commit(3); h.undo(); XCTAssertEqual(h.current, 2); h.undo(); XCTAssertEqual(h.current, 1); XCTAssertFalse(h.canUndo); h.redo(); h.redo(); XCTAssertEqual(h.current, 3); XCTAssertFalse(h.canRedo); h.undo(); h.commit(9); XCTAssertFalse(h.canRedo)
    }
    @MainActor func testProjectSaveRestoreDuplicateDelete() throws {
        let root = Fixture.folder(); var s = EditState(); s.filterID = "teal_drama"; s[.contrast] = 22; s.elements = [.text("Hi")]; s.beauty = ["smooth": 30]
        let a = ProjectService(inMemory: true, root: root), p = try a.create(.photo, name: "Trip"); try a.media(p.id).write(Data([1, 2, 3]), as: "source.img"); a.save(s, for: p.id)
        // A second service over the same folder stands in for a restart.
        let b = ProjectService(inMemory: true, root: root); XCTAssertEqual(b.load(EditState.self, p.id), s)
        a.rename(p, to: "Coast"); XCTAssertEqual(a.project(p.id)?.name, "Coast"); let d = try a.duplicate(p); XCTAssertEqual(a.load(EditState.self, d.id), s); XCTAssertTrue(a.media(d.id).exists("source.img")); a.delete(p); XCTAssertEqual(a.all().count, 1); XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(p.id.uuidString).path))
    }
    func testDocumentsRoundTrip() throws { for t in TemplateLibrary.shared.all.prefix(20) { let d = try JSONDecoder().decode(CanvasDocument.self, from: JSONEncoder().encode(t.document)); XCTAssertEqual(d, t.document) } }

    func testPhotoFormatsKeepFullResolution() throws {
        let i = Fixture.photo; for f in [PhotoFormat.jpeg, .png] { let d = try PhotoExporter.encode(i, format: f, quality: 0.9), r = try XCTUnwrap(CIImage(data: d)); XCTAssertEqual(r.extent.size, i.extent.size, f.rawValue) }
        if let d = try? PhotoExporter.encode(i, format: .heic, quality: 0.9) { XCTAssertEqual(CIImage(data: d)?.extent.size, i.extent.size) }
    }
    func testExportHasNoWatermark() throws {
        // A plain grey picture must come back plain grey, edge to edge.
        let d = try PhotoExporter.encode(PhotoRenderer.render(.solid("808080", CGRect(x: 0, y: 0, width: 400, height: 300)), EditState(), Fixture.inputs()), format: .png, quality: 1), p = Pixels(CIImage(data: d)!); for y in stride(from: 0, to: 300, by: 3) { for x in stride(from: 0, to: 400, by: 3) { XCTAssertEqual(p[x, y], SIMD4(128, 128, 128, 255)) } }
    }
    func testPhotoTargetSize() throws { let i = Fixture.photo, d = try PhotoExporter.encode(i, format: .jpeg, targetBytes: 25_000); XCTAssertLessThanOrEqual(d.count, 25_000); XCTAssertGreaterThan(d.count, 8_000) }
    func testUnreadablePhotoIsRefused() { XCTAssertThrowsError(try Fixture.media().importImage(Data("not a picture".utf8))) }
}

final class VideoTests: XCTestCase {
    private func project(_ d: [Double]) -> VideoProject { var p = VideoProject(); p.clips = d.map { VideoClip(file: "x", length: $0) }; return p }
    func testTimelineMaths() {
        var p = project([4, 6]); p.clips[0].speed = 2; p.clips[0].transition = .init(kind: .crossfade, duration: 0.5); XCTAssertEqual(p.duration, 7.5, accuracy: 1e-9); XCTAssertEqual(p.segments[1].start, 1.5, accuracy: 1e-9)
        p.clips[0].transition.duration = 9; XCTAssertEqual(p.overlap(after: 0), 0.9, accuracy: 1e-9); XCTAssertEqual(p.overlap(after: 1), 0)
    }
    func testSplitRemoveAndReorder() {
        var p = project([10]); XCTAssertTrue(p.split(at: 4)); XCTAssertEqual(p.clips.map(\.duration), [4, 6]); XCTAssertEqual(p.duration, 10, accuracy: 1e-9); XCTAssertFalse(p.split(at: 0.01))
        p.remove(from: 2, to: 5); XCTAssertEqual(p.duration, 7, accuracy: 1e-6); let ids = p.clips.map(\.id); p.move(ids[0], before: nil); XCTAssertEqual(p.clips.last?.id, ids[0]); p.move(ids[0], before: ids[1]); XCTAssertEqual(p.clips.map(\.id), ids)
        var r = project([10]); r.clips[0].isReversed = true; XCTAssertTrue(r.split(at: 3)); XCTAssertEqual(r.clips[0].trimStart, 7, accuracy: 1e-9); XCTAssertEqual(r.clips[1].trimEnd, 7, accuracy: 1e-9)
    }
    func testRenderSizes() { var p = project([1]); p.aspect = 9.0 / 16; XCTAssertEqual(p.renderSize(short: 1080), CGSize(width: 1080, height: 1920)); p.aspect = 16.0 / 9; XCTAssertEqual(p.renderSize(short: 2160), CGSize(width: 3840, height: 2160)); p.aspect = 1; XCTAssertEqual(p.renderSize(short: 480), CGSize(width: 480, height: 480)) }

    func testExportWithEverythingOn() async throws {
        let m = Fixture.media(); var a = try await Fixture.video("ocean", in: m), b = try await Fixture.video("sunset", in: m)
        a.trimEnd = 1.5; a.filterID = "teal_drama"; a.transition = .init(kind: .dissolve, duration: 0.4); b.speed = 2; b.effects = ["vhs": .init()]; b.adjustments = ["contrast": 20]
        var p = VideoProject(); p.clips = [a, b]; p.aspect = 1; p.fadeOut = 0.3; var t = CanvasElement.text("Hello"); t.animation = .pop; t.start = 0.2; t.end = 1; p.overlays = [t, .sticker(StickerLibrary.shared.all[3].id, canvas: CGSize(width: 1, height: 1))]
        var s = VideoExportSettings(); s.short = 480; s.fps = 24; s.bitrate = 1_500_000
        let u = try await VideoExporter().export(p, media: m, settings: s) { _ in }, i = try await VideoTools.info(u)
        XCTAssertEqual(i.duration, p.duration, accuracy: 0.1); XCTAssertEqual(i.size, CGSize(width: 480, height: 480)); XCTAssertEqual(i.fps, 24, accuracy: 1)
        for (n, at) in [("early", 0.6), ("transition", 1.3), ("late", 1.8)] { let g = XCTAttachment(image: UIImage(cgImage: try await VideoTools.frame(u, at: at))); g.name = "video-\(n)"; g.lifetime = .keepAlways; add(g) }
    }
    func testVideoExportHasNoWatermark() async throws {
        let m = Fixture.media(), f = "grey.mp4"; try await VideoTools.still(.solid("808080", CGRect(x: 0, y: 0, width: 480, height: 360)), seconds: 1, to: m.url(f)); var p = VideoProject(); p.clips = [try await VideoTools.clip(f, media: m)]; var s = VideoExportSettings(); s.short = 360; s.bitrate = 3_000_000
        let u = try await VideoExporter().export(p, media: m, settings: s) { _ in }, px = Pixels(CIImage(cgImage: try await VideoTools.frame(u, at: 0.5))), c = px[px.w / 2, px.h / 2]
        for y in stride(from: 4, to: px.h - 4, by: 8) { for x in stride(from: 4, to: px.w - 4, by: 8) { XCTAssertLessThan(abs(px[x, y].x - c.x), 8) } }
    }
    func testReverseReallyReverses() async throws {
        let m = Fixture.media(), f = try await Fixture.ramp(in: m), r = m.url("r.mp4"); try await VideoTools.reverse(m.url(f), to: r) { _ in }
        func luma(_ u: URL, _ t: Double) async throws -> Double { ImageStats(CIImage(cgImage: try await VideoTools.frame(u, at: t))).meanLuma }
        let a = try await luma(r, 0.1), b = try await luma(r, 0.7), c = try await luma(r, 1.3); XCTAssertGreaterThan(a, b + 0.2); XCTAssertGreaterThan(b, c + 0.2)
        let x = try await VideoTools.info(m.url(f)).duration, y = try await VideoTools.info(r).duration; XCTAssertEqual(x, y, accuracy: 0.1)
    }
    func testTrimStartsAtTheRightFrame() async throws {
        let m = Fixture.media(), f = try await Fixture.ramp(in: m); var c = try await VideoTools.clip(f, media: m); c.trimStart = 0.75; var p = VideoProject(); p.clips = [c]; var s = VideoExportSettings(); s.short = 240; s.bitrate = 2_000_000
        let u = try await VideoExporter().export(p, media: m, settings: s) { _ in }; let i = try await VideoTools.info(u); XCTAssertEqual(i.duration, 0.75, accuracy: 0.08); let y = ImageStats(CIImage(cgImage: try await VideoTools.frame(u, at: 0))).meanLuma; XCTAssertEqual(y, 0.5, accuracy: 0.08)
    }
    func testAllTransitionsRender() { let r = CGRect(x: 0, y: 0, width: 160, height: 90), a = CIImage.solid("FF0000", r), b = CIImage.solid("0000FF", r); for k in TransitionKind.allCases { let start = Pixels(Transition.mix(k, from: a, to: b, progress: 0))[80, 45], end = Pixels(Transition.mix(k, from: a, to: b, progress: 1))[80, 45]; XCTAssertGreaterThan(start.x, 180, k.rawValue); XCTAssertGreaterThan(end.z, 180, k.rawValue); XCTAssertEqual(Pixels(Transition.mix(k, from: a, to: b, progress: 0.5)).w, 160) } }
    func testCompressionPlanShrinks() {
        let plan = VideoCompressionPlan(info: (100_000_000, 60, 1080, 30, true)); func size(_ l: CompressionLevel) -> Int64 { let s = plan.settings(level: l, codec: .h264, customShort: 720, customFPS: 30, customMbps: 2, targetMB: 15, aspect: 16.0 / 9); return VideoExportSettings.estimatedBytes(bitrate: s.bitrate, audio: s.audioBitrate, duration: 60) }
        XCTAssertGreaterThan(size(.low), size(.medium)); XCTAssertGreaterThan(size(.medium), size(.high)); XCTAssertLessThanOrEqual(size(.target), 15_000_000); XCTAssertGreaterThan(size(.target), 11_000_000)
    }
    func testCancelledExportStops() async throws {
        let m = Fixture.media(); var p = VideoProject(); p.clips = [try await Fixture.video(seconds: 4, in: m)]; let q = p; let t = Task { try await VideoExporter().export(q, media: m, settings: .init()) { _ in } }; try await Task.sleep(for: .milliseconds(250)); t.cancel(); do { _ = try await t.value; XCTFail("should not finish") } catch { XCTAssertTrue(error is CancellationError || error.asAppError != nil) }
    }
    func testVideoTemplateExport() async throws {
        let m = Fixture.media(), c = try await Fixture.video(seconds: 1, in: m); var d = TemplateLibrary.shared.all.first { $0.id == "travel_5" }!.document; let i = d.elements.firstIndex { $0.kind == .photo }!; d.elements[i].file = c.file; d.elements[i].isVideo = true
        let u = try await CanvasVideoExporter.export(d, media: m, short: 360, fps: 15) { _ in }; let n = try await VideoTools.info(u); XCTAssertEqual(n.duration, 1, accuracy: 0.15)
    }
}

/// Free means free: ads can only ever say "not now", and nothing asks them for permission.
final class FreeAppTests: XCTestCase {
    private func config(_ on: Bool = true) -> AdConfiguration { .init(enabled: on, appID: "a", bannerID: "b", interstitialID: "c") }
    func testInterstitialRules() {
        let t0 = Date(timeIntervalSince1970: 0); var p = AdPolicy(config: config(), launched: t0); let later = t0.addingTimeInterval(600)
        XCTAssertFalse(p.mayShowInterstitial(now: later)); p.recordExport(); p.recordExport(); XCTAssertFalse(p.mayShowInterstitial(now: later)); p.recordExport(); XCTAssertTrue(p.mayShowInterstitial(now: later)); XCTAssertFalse(p.mayShowInterstitial(now: t0.addingTimeInterval(10)))
        p.didShow(now: later); for _ in 0..<3 { p.recordExport() }; XCTAssertFalse(p.mayShowInterstitial(now: later.addingTimeInterval(60))); XCTAssertTrue(p.mayShowInterstitial(now: later.addingTimeInterval(181)))
    }
    func testAdsCanBeSwitchedOff() { var p = AdPolicy(config: config(false), launched: .distantPast); for _ in 0..<10 { p.recordExport() }; XCTAssertFalse(p.mayShowInterstitial()) }
    func testConfigurationIsWiredFromTheBundle() { XCTAssertTrue(AdConfiguration.current.bannerID.hasPrefix("ca-app-pub-")); XCTAssertTrue(AdConfiguration.current.appID.contains("~")) }
    func testMetaStaysOffUntilBothIDsAreReal() {
        XCTAssertFalse(MetaConfiguration(enabled: true, appID: "", clientToken: "").isConfigured); XCTAssertFalse(MetaConfiguration(enabled: true, appID: "1234567890123456", clientToken: "").isConfigured); XCTAssertFalse(MetaConfiguration(enabled: true, appID: "YOUR_APP_ID", clientToken: "0123456789abcdef0123456789abcdef").isConfigured)
        XCTAssertTrue(MetaConfiguration(enabled: true, appID: "1234567890123456", clientToken: "0123456789abcdef0123456789abcdef").isConfigured); XCTAssertFalse(MetaConfiguration(enabled: false, appID: "1234567890123456", clientToken: "0123456789abcdef0123456789abcdef").isConfigured)
    }
    func testMetaAsksFirstWhereConsentIsRequired() {
        for r in ["DE", "FR", "GB", "CH", "NO"] { XCTAssertTrue(MetaPolicy.mustAsk(region: r, timeZone: "Africa/Nairobi"), r) }; for r in ["KE", "US", "IN"] { XCTAssertFalse(MetaPolicy.mustAsk(region: r, timeZone: "Africa/Nairobi"), r) }
        XCTAssertTrue(MetaPolicy.mustAsk(region: "KE", timeZone: "Europe/Berlin")); XCTAssertTrue(MetaPolicy.mustAsk(region: nil, timeZone: "Africa/Nairobi"))
    }
    func testMetaCollectionIsOffByDefaultInTheBundle() { for k in ["FacebookAutoLogAppEventsEnabled", "FacebookAdvertiserIDCollectionEnabled", "FBSDKAutoLogMetaDataEnabled", "FBSDKAutoLogProductImprovementEnabled"] { XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: k) as? Bool, false, k) } }
    func testMetaEventsCarryNoContent() { XCTAssertEqual(MetaEvents.Event.exported(.photo).parameters, ["kind": "photo"]); XCTAssertEqual(MetaEvents.Event.usedTemplate.parameters, [:]); XCTAssertEqual(MetaEvents.Event.finishedIntro.parameters, [:]) }
    @MainActor func testMetaNeverRunsDuringTests() { XCTAssertFalse(MetaEvents.shared.config.isConfigured); MetaEvents.shared.log(.usedTemplate); XCTAssertFalse(MetaEvents.shared.isRunning) }
    func testPermissionTextsArePresent() { for k in ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription", "NSPhotoLibraryAddUsageDescription"] { XCTAssertFalse((Bundle.main.object(forInfoDictionaryKey: k) as? String ?? "").isEmpty, k) }; XCTAssertNotNil(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy")) }
    func testNoPaidWordingAnywhere() { let text = TemplateLibrary.shared.all.map(\.name) + FilterLibrary.shared.all.map(\.name) + StickerLibrary.shared.all.map(\.name); for t in text { for w in ["Premium", "Upgrade", "Unlock", "VIP"] { XCTAssertFalse(t.contains(w), t) } } }
    @MainActor func testSettingsPersist() { let d = UserDefaults(suiteName: "t-\(UUID().uuidString)")!; let s = AppSettings(store: d); s.frameRate = 60; s.appearance = .dark; s.toggleFavourite(filter: "x"); let r = AppSettings(store: d); XCTAssertEqual(r.frameRate, 60); XCTAssertEqual(r.appearance, .dark); XCTAssertTrue(r.favouriteFilters.contains("x")) }
}
