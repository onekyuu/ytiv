import CryptoKit
import Foundation

enum DesktopCalendarClient: String, CaseIterable {
  case google = "YtivGoogleClientID"
  case microsoft = "YtivMicrosoftClientID"

  var clientID: String? {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if environment["YTIV_UI_TEST_DIRECTORY"] != nil
        && environment["YTIV_UI_TEST_NO_CALENDAR_CLIENTS"] == "1"
      {
        return nil
      }
    #endif
    guard let value = Bundle.main.object(forInfoDictionaryKey: rawValue) as? String,
      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return value
  }

  var callbackHost: String { self == .google ? "127.0.0.1" : "localhost" }
}

@MainActor
protocol AuthorizationBrowser: AnyObject {
  func start(
    host: String, ready: @escaping (URL) -> Void, callback: @escaping (Result<URL, Error>) -> Void)
    throws
  func open(_ url: URL) -> Bool
  func stop()
}

enum AuthorizationFailure: Error, Equatable {
  case invalidCallback, timedOut, unavailable, busy
}

@MainActor
final class CalendarAuthorization {
  struct Grant {
    let code: String
    let redirect: URL
    let verifier: String
  }

  private var connecting = false

  func connect<T>(
    client: DesktopCalendarClient, browser: AuthorizationBrowser, timeout: Duration = .seconds(120),
    authorizationURL: (URL, String, String) throws -> URL,
    exchange: (Grant) async throws -> T
  ) async throws -> T {
    guard !connecting else { throw AuthorizationFailure.busy }
    connecting = true
    defer { connecting = false }
    let grant = try await requestCode(
      host: client.callbackHost, browser: browser, timeout: timeout,
      authorizationURL: authorizationURL)
    try Task.checkCancellation()
    return try await exchange(grant)
  }

  private enum Event {
    case listening(URL)
    case callback(URL)
  }

  private func requestCode(
    host: String, browser: AuthorizationBrowser, timeout: Duration,
    authorizationURL: (URL, String, String) throws -> URL
  ) async throws -> Grant {
    try Task.checkCancellation()
    let (events, sink) = AsyncThrowingStream<Event, Error>.makeStream()
    let timer = Task {
      try await Task.sleep(for: timeout)
      sink.finish(throwing: AuthorizationFailure.timedOut)
    }
    defer {
      timer.cancel()
      sink.finish()
      browser.stop()
    }
    let state = UUID().uuidString
    let verifier = Self.base64URL((0..<32).map { _ in UInt8.random(in: .min ... .max) })
    let challenge = Self.base64URL(SHA256.hash(data: Data(verifier.utf8)))
    try browser.start(
      host: host, ready: { sink.yield(.listening($0)) },
      callback: { result in
        switch result {
        case .success(let url): sink.yield(.callback(url))
        case .failure(let error): sink.finish(throwing: error)
        }
      })
    var redirect: URL?
    for try await event in events {
      try Task.checkCancellation()
      switch event {
      case .listening(let url):
        guard redirect == nil, url.scheme == "http", url.host == host, url.port != nil else {
          throw AuthorizationFailure.invalidCallback
        }
        redirect = url
        let request = try authorizationURL(url, state, challenge)
        guard request.scheme == "https", browser.open(request) else {
          throw AuthorizationFailure.unavailable
        }
      case .callback(let url):
        guard let redirect, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let items = parts.queryItems
        else { throw AuthorizationFailure.invalidCallback }
        parts.query = nil
        guard parts.url == redirect, items.filter({ $0.name == "state" }).map(\.value) == [state]
        else { throw AuthorizationFailure.invalidCallback }
        if items.contains(where: { $0.name == "error" }) { throw CancellationError() }
        let codes = items.filter { $0.name == "code" }
        guard codes.count == 1, let code = codes.first?.value, !code.isEmpty else {
          throw AuthorizationFailure.invalidCallback
        }
        return Grant(code: code, redirect: redirect, verifier: verifier)
      }
    }
    throw CancellationError()
  }

  private static func base64URL(_ bytes: some Sequence<UInt8>) -> String {
    Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
}
