import Combine
import Foundation

final class HandshakeServer {
  private static let replies = CurrentValueSubject<Date?, Never>(nil)
  static var lastHandshake: Date? { replies.value }
  static var handshakeUpdates: AnyPublisher<Date?, Never> { replies.eraseToAnyPublisher() }
  private let port: CFMessagePort

  init?() {
    guard
      let port = CFMessagePortCreateLocal(
        nil, Bridge.name,
        { _, message, _, _ in
          guard message == Bridge.ping else { return nil }
          HandshakeServer.replies.send(Date())
          let reply = Data(#"{"type":"pong","client":"Ytiv"}"#.utf8)
          return Unmanaged.passRetained(reply as CFData)
        }, nil, nil)
    else { return nil }
    self.port = port
    CFMessagePortSetDispatchQueue(port, DispatchQueue(label: "local.ytiv.handshake"))
  }

  deinit { CFMessagePortInvalidate(port) }
}
