import AppKit
import Network

@MainActor
final class LoopbackBrowser: AuthorizationBrowser {
  private var listener: NWListener?
  private var clients: [NWConnection] = []
  private let launch: (URL) -> Bool

  init(launch: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
    self.launch = launch
  }

  func open(_ url: URL) -> Bool { launch(url) }

  func start(
    host: String, ready: @escaping (URL) -> Void, callback: @escaping (Result<URL, Error>) -> Void
  ) throws {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let server = try NWListener(using: parameters)
    listener = server
    server.stateUpdateHandler = { [weak self, weak server] state in
      MainActor.assumeIsolated {
        guard let server, self?.listener === server else { return }
        switch state {
        case .ready:
          guard let port = server.port,
            let redirect = URL(string: "http://\(host):\(port.rawValue)/")
          else {
            callback(.failure(AuthorizationFailure.unavailable))
            return
          }
          ready(redirect)
        case .failed(let error):
          callback(.failure(error))
        default: break
        }
      }
    }
    server.newConnectionHandler = { [weak self, weak server] client in
      MainActor.assumeIsolated {
        guard let self, let server, self.listener === server, let port = server.port,
          self.clients.count < 8
        else {
          client.cancel()
          return
        }
        self.clients.append(client)
        client.start(queue: .main)
        self.receive(
          client, authority: "\(host):\(port.rawValue)", buffer: Data(), callback: callback)
      }
    }
    server.start(queue: .main)
  }

  private func receive(
    _ client: NWConnection, authority: String, buffer: Data,
    callback: @escaping (Result<URL, Error>) -> Void
  ) {
    // Only the local OAuth GET is accepted, never an absolute URL or a request body.
    let limit = 16 * 1024
    client.receive(minimumIncompleteLength: 1, maximumLength: limit - buffer.count) {
      [weak self, weak client] bytes, _, complete, error in
      MainActor.assumeIsolated {
        guard let self, let client, self.clients.contains(where: { $0 === client }) else { return }
        var data = buffer
        if let bytes { data.append(bytes) }
        let header = String(decoding: data, as: UTF8.self)
        guard header.contains("\r\n\r\n") else {
          if complete || error != nil || data.count == limit {
            self.close(client)
          } else {
            self.receive(client, authority: authority, buffer: data, callback: callback)
          }
          return
        }
        let lines = header.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ")
        guard request.count == 3, request[0] == "GET", request[1].hasPrefix("/?"),
          lines.contains(where: { $0.lowercased() == "host: " + authority }),
          let reply = URL(string: "http://" + authority + request[1])
        else {
          self.close(client)
          return
        }
        let response =
          "HTTP/1.1 200 OK\r\nConnection: close\r\nCache-Control: no-store\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n请返回 Ytiv 查看授权结果。"
        client.send(
          content: Data(response.utf8),
          completion: .contentProcessed { _ in
            callback(.success(reply))
          })
      }
    }
  }

  private func close(_ client: NWConnection) {
    clients.removeAll { $0 === client }
    client.cancel()
  }

  func stop() {
    listener?.cancel()
    listener = nil
    for client in clients { client.cancel() }
    clients.removeAll()
  }
}
