import XCTest
@testable import Lumivexa
final class SmokeTests: XCTestCase { func testBundle() { XCTAssertNotNil(Bundle.main.bundleIdentifier) } }
