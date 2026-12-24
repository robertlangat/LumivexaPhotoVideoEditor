import XCTest
import CoreImage
import simd
@testable import Lumivexa

/// The libraries the app promises: enough of everything, all of it real, none of it locked.
final class ContentTests: XCTestCase {
    func testAtLeast100FiltersInAllCategories() {
        let l = FilterLibrary.shared; XCTAssertGreaterThanOrEqual(l.all.count, 100); XCTAssertEqual(l.categories.count, 20); XCTAssertEqual(Set(l.all.map(\.id)).count, l.all.count)
        for c in l.categories { XCTAssertGreaterThanOrEqual(l.filters(in: c).count, 5, c) }
    }
    func testEveryFilterLooksDifferentFromEveryOther() {
        // Compare what each look does to a spread of colours, plus its texture settings.
        var probes: [SIMD3<Double>] = []
        for v in [0.05, 0.25, 0.5, 0.75, 0.95] { probes.append(SIMD3(v, v, v)); probes.append(SIMD3(v, v * 0.7, v * 0.5)); probes.append(SIMD3(v * 0.4, v * 0.6, v)); probes.append(SIMD3(v * 0.5, v, v * 0.4)) }
        let all = FilterLibrary.shared.all, results: [[SIMD3<Double>]] = all.map { f in probes.map { ColourMath.apply(f, to: $0) } }
        for i in all.indices { for j in (i + 1)..<all.count {
            var d = 0.0
            for k in probes.indices { d += simd_length(results[i][k] - results[j][k]) }
            d /= Double(probes.count)
            let texture: Double = abs(all[i].grain - all[j].grain) + abs(all[i].vignette - all[j].vignette) + abs(all[i].glow - all[j].glow)
            XCTAssertGreaterThan(d + texture * 0.1, 0.012, "\(all[i].name) and \(all[j].name) are nearly the same")
        } }
    }
    func testFilterIntensity() {
        let img = Fixture.photo.fitted(longSide: 200), base = Pixels(img)
        let half = Pixels(FilterLibrary.shared.apply("teal_drama", intensity: 0.5, to: img)), full = Pixels(FilterLibrary.shared.apply("teal_drama", intensity: 1, to: img)), none = Pixels(FilterLibrary.shared.apply("teal_drama", intensity: 0, to: img))
        XCTAssertEqual(none.meanDifference(base), 0, accuracy: 0.01); XCTAssertGreaterThan(half.meanDifference(base), 2); XCTAssertGreaterThan(full.meanDifference(base), half.meanDifference(base) * 1.4)
    }
    func testAtLeast200StickersWithArtwork() {
        let l = StickerLibrary.shared; XCTAssertGreaterThanOrEqual(l.all.count, 200); XCTAssertEqual(l.categories.count, 20); XCTAssertEqual(Set(l.all.map(\.id)).count, l.all.count)
        for s in l.all { XCTAssertNotNil(StickerLibrary.url(s.id), s.id) }
    }
    func testAtLeast100TemplatesThatAllRender() {
        let l = TemplateLibrary.shared; XCTAssertGreaterThanOrEqual(l.all.count, 100); XCTAssertEqual(l.categories.count, 22)
        let stickers = Set(StickerLibrary.shared.all.map(\.id))
        for t in l.all {
            for e in t.document.elements { if let s = e.sticker { XCTAssertTrue(stickers.contains(s), "\(t.id): \(s)") }; if let f = e.filterID { XCTAssertNotNil(FilterLibrary.shared[f], "\(t.id): \(f)") }; if let s = e.sample { XCTAssertNotNil(Samples.image(s), s) } }
            let img = autoreleasepool { TemplateLibrary.render(t, longSide: 160) }; XCTAssertNotNil(img, t.id)
        }
    }
    func testAtLeast100CollageLayoutsThatTilePerfectly() {
        XCTAssertGreaterThanOrEqual(CollageLibrary.all.count, 100); XCTAssertEqual(Set(CollageLibrary.all.map(\.id)).count, CollageLibrary.all.count)
        for n in 2...20 { XCTAssertGreaterThanOrEqual(CollageLibrary.layouts(for: n).count, 2, "\(n) photos") }
        for l in CollageLibrary.all {
            XCTAssertEqual(l.rects.reduce(0) { $0 + $1.w * $1.h }, 1, accuracy: 0.0001, l.id)
            for i in l.rects.indices { for j in (i + 1)..<l.rects.count { let o = l.rects[i].cg.intersection(l.rects[j].cg); XCTAssertTrue(o.isNull || o.width * o.height < 1e-9, l.id) } }
        }
    }
    func testAllBeautyAndMakeupPresets() { XCTAssertEqual(BeautyPreset.all.count, 12); XCTAssertEqual(MakeupPreset.all.count, 10); XCTAssertEqual(MakeupTool.allCases.count, 12); XCTAssertEqual(CreativeEffect.allCases.count, 20); XCTAssertEqual(TransitionKind.allCases.count, 16) }
    func testAtLeast30FontsResolve() {
        XCTAssertGreaterThanOrEqual(FontLibrary.names.count, 30); let system = UIFont.systemFont(ofSize: 20).familyName
        let missing = FontLibrary.names.filter { !$0.hasPrefix("SF") && FontLibrary.font($0, size: 20).familyName == system }; XCTAssertEqual(missing, [])
    }
}
