import AppKit
import Combine
import EventKit
import FocusCore
import Foundation

enum CalendarAccess {
  case disabled, needsAuthorization, granted, denied

  static let preferenceKey = "calendarScheduling"

  static var system: Self {
    switch EKEventStore.authorizationStatus(for: .event) {
    case .fullAccess: return .granted
    case .notDetermined, .writeOnly: return .needsAuthorization
    default: return .denied
    }
  }
}

@MainActor
@Observable
final class FocusMonitor {
  private static let rescanInterval: TimeInterval = 5 * 60
  private static let retryInterval: TimeInterval = 30
  private(set) var access: CalendarAccess
  private let authorization: () -> CalendarAccess
  private let profiles: () -> [FocusProfile]
  private let now: () -> Date
  private let read: (Date) async throws -> [FocusEvent]
  private var schedule = FocusSchedule()
  private var nextRefresh = Date.distantPast
  private var subscriptions = Set<AnyCancellable>()
  private var pending: Task<Void, Never>?
  private var revision = 0
  private(set) var current: FocusSession?
  private(set) var remaining = 0
  private(set) var readFailed = false

  init(
    profiles: @escaping () -> [FocusProfile], now: @escaping () -> Date,
    access: @escaping () -> CalendarAccess = { .granted },
    read: @escaping (Date) async throws -> [FocusEvent]
  ) {
    self.profiles = profiles
    self.authorization = access
    self.access = access()
    self.now = now
    self.read = read
  }

  func refresh() async {
    guard !Task.isCancelled else { return }
    revision += 1
    let request = revision
    nextRefresh = .distantFuture
    guard checkAccess() else { return }
    do {
      let events = try await read(now())
      let time = now()
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      let decision = schedule.evaluate(events: events, profiles: profiles(), at: time)
      current = decision.current
      nextRefresh = min(
        decision.nextChange ?? .distantFuture, time.addingTimeInterval(Self.rescanInterval))
      updateCountdown(at: time)
      readFailed = false
    } catch {
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      nextRefresh = now().addingTimeInterval(Self.retryInterval)
      current = nil
      remaining = 0
      readFailed = true
    }
  }

  private func checkAccess() -> Bool {
    access = authorization()
    guard access != .granted else { return true }
    schedule = FocusSchedule()
    current = nil
    remaining = 0
    readFailed = false
    nextRefresh = .distantFuture
    return false
  }

  func start() async {
    stop()
    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
      .merge(
        with: NotificationCenter.default.publisher(for: .EKEventStoreChanged),
        NotificationCenter.default.publisher(for: .NSSystemClockDidChange),
        NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
      )
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in self?.requestRefresh() }.store(in: &subscriptions)
    Timer.publish(every: 1, on: .main, in: .common).autoconnect()
      .sink { [weak self] _ in self?.tick() }.store(in: &subscriptions)
    await refresh()
  }

  func stop() {
    revision += 1
    subscriptions.removeAll()
    pending?.cancel()
    pending = nil
  }

  func requestRefresh() {
    pending?.cancel()
    pending = Task { [weak self] in await self?.refresh() }
  }

  private func tick() {
    let time = now()
    if authorization() != access || time >= nextRefresh {
      nextRefresh = .distantFuture
      requestRefresh()
    }
    updateCountdown(at: time)
  }

  private func updateCountdown(at time: Date) {
    let seconds = current.map { max(0, Int(ceil($0.event.end.timeIntervalSince(time)))) } ?? 0
    if remaining != seconds { remaining = seconds }
  }

  var countdown: String {
    let minutes = remaining / 60
    return String(format: "%02d:%02d", minutes, remaining % 60)
  }
}
