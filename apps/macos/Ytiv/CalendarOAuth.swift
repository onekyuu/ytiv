import Foundation

struct CalendarOAuth {
  struct Client {
    let id: String
    let secret: String
  }

  static var configuredClient: Client? {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if environment["YTIV_UI_TEST_DIRECTORY"] != nil
        && environment["YTIV_UI_TEST_NO_CALENDAR_CLIENTS"] == "1"
      {
        return nil
      }
    #endif
    guard let id = Bundle.main.object(forInfoDictionaryKey: "YtivGoogleClientID") as? String,
      let secret = Bundle.main.object(forInfoDictionaryKey: "YtivGoogleClientSecret") as? String,
      !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return Client(id: id, secret: secret)
  }

  let client: Client
  let http: any CalendarTransport

  private let scope =
    "https://www.googleapis.com/auth/calendar.calendarlist.readonly https://www.googleapis.com/auth/calendar.events.readonly"

  @MainActor
  func authorize(using session: CalendarAuthorization, browser: AuthorizationBrowser) async throws
    -> CalendarToken
  {
    guard !client.id.isEmpty, !client.secret.isEmpty else { throw AuthorizationFailure.unavailable }
    return try await session.connect(
      browser: browser,
      authorizationURL: { redirect, state, challenge in
        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.google.com"
        components.path = "/o/oauth2/v2/auth"
        components.queryItems = [
          .init(name: "client_id", value: client.id), .init(name: "response_type", value: "code"),
          .init(name: "scope", value: scope),
          .init(name: "redirect_uri", value: redirect.absoluteString),
          .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
          .init(name: "code_challenge_method", value: "S256"),
          .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent"),
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        return url
      },
      exchange: { grant in
        let token = try await requestToken([
          "grant_type": "authorization_code", "code": grant.code,
          "code_verifier": grant.verifier, "redirect_uri": grant.redirect.absoluteString,
        ])
        guard token.refreshToken?.isEmpty == false else {
          throw CalendarCredentialError.reconnectRequired
        }
        return token
      })
  }

  func refresh(_ token: String) async throws -> CalendarToken {
    try await requestToken(["grant_type": "refresh_token", "refresh_token": token])
  }

  private struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int
  }

  private func requestToken(_ parameters: [String: String]) async throws -> CalendarToken {
    guard !client.id.isEmpty, !client.secret.isEmpty else { throw AuthorizationFailure.unavailable }
    var request = URLRequest(url: try CalendarAPI.url(.googleToken, path: "/token"))
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var form = parameters
    form["client_id"] = client.id
    form["client_secret"] = client.secret
    request.httpBody = Data(
      form.map { "\($0.key)=\(CalendarAPI.escaped($0.value))" }.joined(separator: "&").utf8)
    let (data, response) = try await http.send(request, to: .googleToken)
    try CalendarAPIError.checkLimit(response, data: data)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    if response.statusCode == 400 || response.statusCode == 401,
      let failure = try? decoder.decode(OAuthError.self, from: data)
    {
      if failure.error == "invalid_client"
        || (failure.error == "invalid_request" && failure.errorDescription?.contains("client_secret") == true)
      {
        throw CalendarAPIError.invalidClient
      }
      if failure.error == "invalid_grant" || failure.error == "interaction_required" {
        throw CalendarCredentialError.reconnectRequired
      }
    }
    guard response.statusCode == 200 else { throw CalendarAPIError.http(response.statusCode) }
    let result = try decoder.decode(TokenResponse.self, from: data)
    guard !result.accessToken.isEmpty, result.expiresIn > 0 else {
      throw CalendarAPIError.invalidResponse
    }
    return CalendarToken(
      accessToken: result.accessToken, refreshToken: result.refreshToken,
      expiresAt: Date().addingTimeInterval(TimeInterval(result.expiresIn)))
  }

  private struct OAuthError: Decodable {
    let error: String
    let errorDescription: String?
  }
}
