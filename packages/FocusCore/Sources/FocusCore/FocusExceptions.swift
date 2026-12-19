import Foundation

public enum AccessTarget: Hashable, Sendable {
  case application(String)
  case website(String)
}

/// In-memory exceptions for a single event occurrence and profile.
/// All timestamps use the same monotonic clock. Only deadlines and targets are retained.
public struct FocusExceptions: Sendable {
  public static let holdSeconds = 30
  public static let endWaitSeconds = 60
  private enum Request: Sendable {
    case hold(AccessTarget)
    case end
  }
  private var pending: (request: Request, deadline: TimeInterval)?
  public private(set) var grants: [AccessTarget: TimeInterval] = [:]
  public init() {}
  public static func hasReason(_ reason: String) -> Bool {
    !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  public mutating func beginHold(_ target: AccessTarget, reason: String, at time: TimeInterval) {
    guard Self.hasReason(reason) else { return }
    pending = (.hold(target), time + TimeInterval(Self.holdSeconds))
  }
  public func secondsLeft(at time: TimeInterval) -> Int {
    guard let pending else { return 0 }
    return max(0, Int(ceil(pending.deadline - time)))
  }
  public mutating func completeHold(
    at time: TimeInterval, minutes: Int = FocusSettings().temporaryAccessMinutes
  ) -> AccessTarget? {
    guard let pending, case .hold(let target) = pending.request, time >= pending.deadline,
      minutes > 0
    else { return nil }
    self.pending = nil
    grants[target] = time + Double(minutes) * 60
    return target
  }

  public mutating func cancel() { pending = nil }

  public func allows(_ target: AccessTarget, at time: TimeInterval) -> Bool {
    guard let expiry = grants[target] else { return false }
    return time < expiry
  }

  public mutating func expire(at time: TimeInterval) {
    grants = grants.filter { $0.value > time }
  }

  public mutating func requestEnd(reason: String, at time: TimeInterval) {
    guard Self.hasReason(reason) else { return }
    pending = (.end, time + TimeInterval(Self.endWaitSeconds))
  }

  public mutating func confirmEnd(at time: TimeInterval) -> Bool {
    guard let pending, case .end = pending.request, time >= pending.deadline else { return false }
    self.pending = nil
    return true
  }
}
