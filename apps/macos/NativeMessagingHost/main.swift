import Foundation

private func relay() throws {
  let expectedOrigin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"
  guard CommandLine.arguments.dropFirst().first == expectedOrigin,
    let port = CFMessagePortCreateRemote(nil, Bridge.name)
  else { exit(1) }
  // A native connection belongs to one Mac process. Reconnect on port invalidation.
  let input = FileHandle.standardInput
  while true {
    let prefix = input.readData(ofLength: 4)
    if prefix.isEmpty { return }
    guard prefix.count == 4 else { exit(1) }
    let size = Int(prefix.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    guard (1...4096).contains(size) else { exit(1) }
    let payload = input.readData(ofLength: size)
    guard payload.count == size else { exit(1) }
    var reply: Unmanaged<CFData>?
    let result = CFMessagePortSendRequest(
      port, Bridge.request, payload as CFData, 1, 2, CFRunLoopMode.defaultMode.rawValue, &reply)
    guard result == kCFMessagePortSuccess, let data = reply?.takeRetainedValue() as Data?,
      (1...1_048_576).contains(data.count)
    else { exit(1) }
    var length = UInt32(data.count)
    let header = withUnsafeBytes(of: &length) { Data($0) }
    try FileHandle.standardOutput.write(contentsOf: header + data)
  }
}

do { try relay() } catch { exit(1) }
