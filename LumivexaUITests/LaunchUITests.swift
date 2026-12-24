import XCTest
final class LaunchUITests: XCTestCase { func testLaunch() { let a = XCUIApplication(); a.launch(); XCTAssertEqual(a.state, .runningForeground) } }
