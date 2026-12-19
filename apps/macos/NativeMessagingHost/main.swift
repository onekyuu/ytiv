import Foundation

// Chrome sends a single length-prefixed JSON request per sendNativeMessage call.
private func receivedPing() throws -> Bool {
  let input = FileHandle.standardInput
  let prefix = input.readData(ofLength: 4)
  guard prefix.count == 4 else { return false }
  let size = Int(prefix.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
  guard (1...4096).contains(size) else { return false }
  let payload = input.readData(ofLength: size)
  guard payload.count == size else { return false }
  let message = try JSONDecoder().decode([String: String].self, from: payload)
  return message == ["type": "ping"]
}

private func handshake() throws {
  let expectedOrigin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"
  guard CommandLine.arguments.dropFirst().first == expectedOrigin else { exit(1) }
  guard try receivedPing(),
    let port = CFMessagePortCreateRemote(nil, Bridge.name)
  else { exit(1) }
  var reply: Unmanaged<CFData>?
  let result = CFMessagePortSendRequest(
    port, Bridge.ping, nil, 1, 2,
    CFRunLoopMode.defaultMode.rawValue, &reply)
  guard result == kCFMessagePortSuccess, let data = reply?.takeRetainedValue() as Data? else {
    exit(1)
  }
  var size = UInt32(data.count)
  let prefix = withUnsafeBytes(of: &size) { Data($0) }
  try FileHandle.standardOutput.write(contentsOf: prefix + data)
}

do { try handshake() } catch { exit(1) }
