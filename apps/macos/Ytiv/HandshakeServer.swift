import Foundation

final class HandshakeServer {
  private let port: CFMessagePort

  init?() {
    guard
      let port = CFMessagePortCreateLocal(
        nil, Bridge.name,
        { _, message, _, _ in
          guard message == Bridge.ping else { return nil }
          let reply = Data(#"{"type":"pong","client":"Ytiv"}"#.utf8)
          return Unmanaged.passRetained(reply as CFData)
        }, nil, nil)
    else { return nil }
    self.port = port
    CFMessagePortSetDispatchQueue(port, DispatchQueue(label: "local.ytiv.handshake"))
  }

  deinit { CFMessagePortInvalidate(port) }
}
