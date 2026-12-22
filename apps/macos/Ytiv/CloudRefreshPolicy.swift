import Foundation

/// The wall deadline is sent to Chrome. The continuous clock also bounds it across sleep and clock changes.
struct CloudRefreshPolicy {
  static func pollInterval(for source: CalendarSource?) -> TimeInterval {
    source == .caldav ? 60 : 5 * 60
  }

  private static let maximumRetry: TimeInterval = 5 * 60
  static let firstRetry: TimeInterval = 30
  private static let lifetime: TimeInterval = 10 * 60

  private(set) var validUntil: Date?
  private var expirationTick: TimeInterval?
  private var retryDelay = firstRetry
  private var retryTick: TimeInterval?
  private(set) var retryAt: Date?
  private(set) var needsReconnect = false

  func isExpired(at time: Date, tick: TimeInterval) -> Bool {
    guard let expirationTick, let validUntil else { return false }
    return tick >= expirationTick || time >= validUntil
  }

  mutating func expireIfNeeded(at time: Date, tick: TimeInterval) -> Bool {
    guard let expirationTick, let validUntil else { return false }
    if isExpired(at: time, tick: tick) {
      self.validUntil = nil
      self.expirationTick = nil
      return true
    }
    let remaining = expirationTick - tick
    if validUntil.timeIntervalSince(time) > remaining + 0.1 {
      self.validUntil = time.addingTimeInterval(remaining)
    }
    return false
  }

  mutating func succeeded(at time: Date, tick: TimeInterval) {
    self = Self()
    validUntil = time.addingTimeInterval(Self.lifetime)
    expirationTick = tick + Self.lifetime
  }

  func retryDue(at tick: TimeInterval) -> Bool {
    guard let retryTick else { return false }
    return tick >= retryTick
  }

  mutating func begin(at tick: TimeInterval) -> Bool {
    guard !needsReconnect, retryTick == nil || retryDue(at: tick) else { return false }
    retryTick = nil
    retryAt = nil
    return true
  }

  mutating func failed(_ error: Error, at time: Date, tick: TimeInterval) {
    needsReconnect = error as? CalendarCredentialError == .reconnectRequired
    let requestedDelay: TimeInterval?
    switch error {
    case CalendarAPIError.limited(let seconds): requestedDelay = seconds
    case CalendarAPIError.http(let code) where code == 408 || code == 429 || code >= 500:
      requestedDelay = nil
    case is URLError, CalendarAPIError.invalidResponse, CalendarAPIError.incomplete:
      requestedDelay = nil
    default:
      retryTick = nil
      retryAt = nil
      validUntil = nil
      expirationTick = nil
      return
    }
    let delay = requestedDelay ?? min(Self.maximumRetry, retryDelay * Double.random(in: 1...1.1))
    retryDelay = min(retryDelay * 2, Self.maximumRetry)
    retryTick = tick + delay
    retryAt = time.addingTimeInterval(delay)
  }
}
