import XCTest

@testable import Ytiv

final class HostTests: XCTestCase {
  private let origin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"

  func testChromeReceivesAppReply() throws {
    let start = Date()
    let data = try exchange(from: origin, message: #"{"type":"ping"}"#)
    let size = try XCTUnwrap(
      data.prefix(4).withUnsafeBytes {
        $0.count == 4 ? $0.loadUnaligned(as: UInt32.self) : nil
      }, "Missing native reply header")
    XCTAssertEqual(Int(size), data.count - 4)
    let reply = try JSONDecoder().decode([String: String].self, from: data.dropFirst(4))
    XCTAssertEqual(reply, ["type": "pong", "client": "Ytiv"])
    let last = try XCTUnwrap(HandshakeServer.lastHandshake)
    XCTAssertGreaterThanOrEqual(last, start)
  }

  private func exchange(from sender: String, message: String) throws -> Data {
    let host = Process()
    host.executableURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "YtivHost")
    host.arguments = [sender]
    let input = Pipe()
    let output = Pipe()
    host.standardInput = input
    host.standardOutput = output
    var length = UInt32(message.utf8.count)
    let frame = withUnsafeBytes(of: &length) { Data($0) } + Data(message.utf8)
    try input.fileHandleForWriting.write(contentsOf: frame)
    try input.fileHandleForWriting.close()
    try host.run()
    host.waitUntilExit()
    return output.fileHandleForReading.readDataToEndOfFile()
  }

  func testRejectsDifferentOrigin() throws {
    let data = try exchange(from: origin + "other", message: #"{"type":"ping"}"#)
    XCTAssertTrue(data.isEmpty)
  }

  func testRejectsUnknownMessage() throws {
    XCTAssertTrue(try exchange(from: origin, message: #"{"type":"unknown"}"#).isEmpty)
  }
}
