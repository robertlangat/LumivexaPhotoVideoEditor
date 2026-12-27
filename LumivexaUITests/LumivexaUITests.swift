import XCTest

final class LumivexaUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }
    private func launch(onboarded: Bool = true) { app.launchArguments = ["-uitest", "-fresh"] + (onboarded ? ["-skipOnboarding"] : []); app.launch(); if onboarded { find("home-camera"); pause(3) } }
    private func shot(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    /// Searching only buttons keeps queries quick on screens with hundreds of elements.
    private static let notButtons: Set<String> = ["editor-image", "camera-preview", "video-preview", "appearance"]
    @discardableResult private func find(_ id: String, _ t: TimeInterval = 75) -> XCUIElement { let e = Self.notButtons.contains(id) ? app.descendants(matching: .any)[id].firstMatch : app.buttons[id].firstMatch; if !e.waitForExistence(timeout: t) { shot("failure-\(id)"); XCTFail("\(id) not found") }; return e }
    private func tap(_ id: String) { find(id).tap() }
    /// Rails scroll sideways, so bring a button on screen first.
    private func tapInRail(_ id: String) { let e = find(id); var n = 0; while e.frame.maxX > app.frame.width - 4 && n < 10 { app.swipeLeft(atHeight: e.frame.midY); pause(0.6); n += 1 }; e.tap() }
    private func pause(_ s: Double = 1.5) { Thread.sleep(forTimeInterval: s) }

    func test01Onboarding() { launch(onboarded: false); find("onboarding-next"); pause(); shot("01-onboarding-1"); tap("onboarding-next"); pause(); shot("02-onboarding-2"); tap("onboarding-next"); pause(); shot("03-onboarding-3"); tap("onboarding-next"); find("home-camera"); app.terminate(); app.launchArguments = ["-uitest"]; app.launch(); find("home-camera") }
    func test02HomeAndTabs() { launch(); find("home-camera"); pause(4); shot("04-home"); app.swipeUp(); pause(2); shot("05-home-2"); app.swipeUp(); pause(2); shot("06-home-3"); tap("tab-templates"); pause(12); shot("07-templates"); app.swipeUp(); pause(5); shot("08-templates-2"); tap("tab-projects"); pause(1); shot("09-projects-empty"); tap("tab-settings"); find("appearance"); shot("10-settings"); XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'premium' OR label CONTAINS[c] 'upgrade' OR label CONTAINS[c] 'subscribe' OR label CONTAINS[c] 'restore purchases'")).count, 0) }
    func test03PhotoEditorFilterUndoExport() {
        launch(); tap("home-filters"); find("editor-image"); pause(5); shot("11-filters"); tap("filter-Crystal Clear"); pause(3); shot("12-filter-applied"); XCTAssertTrue(find("editor-undo").isEnabled); tap("editor-undo"); XCTAssertTrue(find("editor-redo").isEnabled); tap("editor-redo"); tap("tool-done")
        tap("tool-Adjust"); pause(1); shot("13-adjust"); tap("tool-done"); tap("editor-export"); find("export-photo"); pause(3); shot("14-export"); app.swipeUp(); tap("export-photo"); find("save-photos", 40); pause(1); shot("15-export-done"); app.swipeUp(); tap("export-done"); tap("editor-close"); tap("tab-projects"); find("project-card"); pause(1); shot("16-projects")
        app.terminate(); app.launchArguments = ["-uitest"]; app.launch(); tap("tab-projects"); tap("project-card"); find("editor-image"); pause(2); shot("17-project-restored")
    }
    func test04EditorTools() {
        launch(); tap("home-photo"); find("editor-image"); pause(2)
        for t in ["Enhance", "Effects", "Beauty", "Makeup"] { tapInRail("tool-\(t)"); pause(3); shot("18-tool-\(t)"); tap("tool-done") }
        for t in ["Crop", "Retouch", "Brush"] { tapInRail("tool-\(t)"); pause(2); shot("19-tool-\(t)"); tap("tool-done") }
    }
    func test05Stickers() { launch(); tap("home-stickers"); find("editor-image"); pause(2); find("sticker-stk_love_letter").tap(); pause(3); shot("20-sticker") }
    func test06Collage() { launch(); tap("home-collage"); pause(3); if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }; find("tool-Layout"); pause(1); shot("21-collage"); tap("tool-Layout"); pause(1); shot("22-collage-layouts") }
    func test07Template() { launch(); tap("tab-templates"); pause(4); let t = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'template-'")).firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 20)); t.tap(); find("editor-export"); pause(4); shot("23-template-editor") }
    func test08VideoEditor() { app.launchArguments = ["-uitest", "-fresh", "-skipOnboarding", "-videoResolution", "480"]; app.launch(); find("home-camera"); pause(3); tap("home-video"); find("video-preview", 60); pause(3); shot("24-video"); tap("clip-0"); pause(1); shot("25-video-clip"); tap("tool-Filters"); pause(3); tap("filter-Lumivexa Glow"); pause(2); shot("26-video-filter"); tap("tool-done"); tap("play"); pause(2); shot("27-video-playing"); tap("editor-export"); find("export-video"); pause(1); shot("28-video-export"); app.swipeUp(); tap("export-video"); find("save-photos", 300); pause(1); shot("29-video-done") }
    func test09Camera() { launch(); tap("home-beauty"); find("camera-preview"); pause(5); shot("30-camera"); tap("chip-Filters"); pause(3); shot("31-camera-filters"); tap("shutter"); find("review-edit", 120); pause(1); shot("32-camera-review"); tap("review-close"); pause(1); tap("mode-Video"); pause(2); tap("shutter"); pause(3); tap("shutter"); find("review-edit", 120); shot("33-camera-video") }
    func test10Compressors() { launch(); app.swipeUp(velocity: .slow); tap("home-compressvideo"); find("pick-video"); shot("34-compress-video") }
    func test11DarkMode() { app.launchArguments = ["-uitest", "-fresh", "-skipOnboarding", "-appearance", "dark"]; app.launch(); find("home-camera"); pause(4); shot("35-home-dark"); tap("home-filters"); find("editor-image"); pause(4); shot("36-editor-dark") }
    func test12Pad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad); launch(); pause(4); shot("ipad-home"); tap("tab-templates"); pause(8); shot("ipad-templates"); tap("tab-home"); tap("home-filters"); find("editor-image"); pause(5); shot("ipad-editor")
        XCUIDevice.shared.orientation = .landscapeLeft; pause(3); shot("ipad-editor-landscape"); XCUIDevice.shared.orientation = .portrait
    }
}
private extension XCUIApplication { func swipeLeft(atHeight y: CGFloat) { let a = coordinate(withNormalizedOffset: .zero); a.withOffset(CGVector(dx: frame.width * 0.8, dy: y)).press(forDuration: 0.05, thenDragTo: a.withOffset(CGVector(dx: frame.width * 0.3, dy: y))) } }
