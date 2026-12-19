import Foundation

struct CalendarOAuth {
  let client: DesktopCalendarClient
  let clientID: String
  let http: any CalendarTransport

  private var scope: String {
    if client == .microsoft { return "Calendars.Read offline_access" }
    return
      "https://www.googleapis.com/auth/calendar.calendarlist.readonly https://www.googleapis.com/auth/calendar.events.readonly"
  }

  @MainActor
  func authorize(using session: CalendarAuthorization, browser: AuthorizationBrowser) async throws
    -> CalendarToken
  {
    guard !clientID.isEmpty else { throw AuthorizationFailure.unavailable }
    return try await session.connect(
      client: client, browser: browser,
      authorizationURL: { redirect, state, challenge in
        var components = URLComponents()
        components.scheme = "https"
        components.host = client == .google ? "accounts.google.com" : "login.microsoftonline.com"
        components.path = client == .google ? "/o/oauth2/v2/auth" : "/common/oauth2/v2.0/authorize"
        components.queryItems = [
          .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
          .init(name: "scope", value: scope),
          .init(name: "redirect_uri", value: redirect.absoluteString),
          .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
          .init(name: "code_challenge_method", value: "S256"),
        ]
        if client == .google {
          components.queryItems?.append(contentsOf: [
            .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent"),
          ])
        }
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
    guard !clientID.isEmpty else { throw AuthorizationFailure.unavailable }
    let endpoint: CalendarHTTP.Endpoint = client == .google ? .googleToken : .microsoftToken
    var request = URLRequest(
      url: try CalendarAPI.url(
        endpoint, path: client == .google ? "/token" : "/common/oauth2/v2.0/token"))
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var form = parameters
    form["client_id"] = clientID
    request.httpBody = Data(
      form.map { "\($0.key)=\(CalendarAPI.escaped($0.value))" }.joined(separator: "&").utf8)
    let (data, response) = try await http.send(request, to: endpoint)
    try CalendarAPIError.checkLimit(response, data: data, google: client == .google)
    if response.statusCode == 400,
      let failure = try? JSONDecoder().decode(OAuthError.self, from: data),
      failure.error == "invalid_grant" || failure.error == "interaction_required"
    {
      throw CalendarCredentialError.reconnectRequired
    }
    guard response.statusCode == 200 else { throw CalendarAPIError.http(response.statusCode) }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let result = try decoder.decode(TokenResponse.self, from: data)
    guard !result.accessToken.isEmpty, result.expiresIn > 0 else {
      throw CalendarAPIError.invalidResponse
    }
    return CalendarToken(
      accessToken: result.accessToken, refreshToken: result.refreshToken,
      expiresAt: Date().addingTimeInterval(TimeInterval(result.expiresIn)))
  }

  private struct OAuthError: Decodable { let error: String }
}
