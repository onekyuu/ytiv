import Combine
import Foundation

@MainActor
final class HandshakeServer {
  private static let replies = CurrentValueSubject<Date?, Never>(nil)
  static var lastHandshake: Date? { replies.value }
  static var handshakeUpdates: AnyPublisher<Date?, Never> { replies.eraseToAnyPublisher() }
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
            HandshakeServer.replies.send(Date())
            return Unmanaged.passRetained(response as CFData)
          }
        }, &context, nil)
    else { return nil }
    self.port = port
    CFMessagePortSetDispatchQueue(port, .main)
  }

  deinit { CFMessagePortInvalidate(port) }
}
