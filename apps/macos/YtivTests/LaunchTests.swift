import XCTest

@testable import Ytiv

final class LaunchTests: XCTestCase {
  func testApplicationBundle() {
    XCTAssertEqual(Bundle.main.bundleIdentifier, "local.ytiv.mac")
  }
}
