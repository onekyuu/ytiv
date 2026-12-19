import FocusCore
import XCTest

final class FocusCoreTests: XCTestCase {
  func testPackageBoundary() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let sources = tests.appendingPathComponent("../../Sources/FocusCore")
    let files = try FileManager.default.contentsOfDirectory(
      at: sources, includingPropertiesForKeys: nil)
    let swift = files.filter { $0.pathExtension == "swift" }
    XCTAssertFalse(swift.isEmpty)
    for file in swift {
      let source = try String(contentsOf: file, encoding: .utf8)
      XCTAssertNil(
        source.range(of: #"\bimport\s+(AppKit|EventKit)\b"#, options: .regularExpression),
        file.lastPathComponent)
    }
  }
}
