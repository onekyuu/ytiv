import Foundation

@MainActor
final class HandshakeServer {
  private(set) static var lastHandshake: Date?
  private let port: CFMessagePort
  let session: ChromeSession

  init?(monitor: FocusMonitor) {
    let session = ChromeSession(monitor: monitor)
    self.session = session
    var context = CFMessagePortContext(
      version: 0, info: Unmanaged.passUnretained(session).toOpaque(),
      retain: nil, release: nil, copyDescription: nil)
    guard
      let port = CFMessagePortCreateLocal(
        nil, Bridge.name,
        { _, message, data, info in
          guard message == Bridge.request, let info, let data else { return nil }
          return MainActor.assumeIsolated {
            let session = Unmanaged<ChromeSession>.fromOpaque(info).takeUnretainedValue()
            guard let response = session.reply(to: data as Data) else { return nil }
            HandshakeServer.lastHandshake = Date()
            return Unmanaged.passRetained(response as CFData)
          }
        }, &context, nil)
    else { return nil }
    self.port = port
    CFMessagePortSetDispatchQueue(port, .main)
  }

  deinit { CFMessagePortInvalidate(port) }
}
