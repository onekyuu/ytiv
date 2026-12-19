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
  nonisolated static let chromeID = "com.google.Chrome"
  private static let connectionGrace: TimeInterval = 10
  private var connectionRequiredSince: TimeInterval?
  private var lastChromeSync: TimeInterval?
  // Browser restriction is conditional on focus. Connection feedback is always live.
  private(set) var chromeDisconnected = false
  enum ChromeConnection: Equatable {
    case waiting
    case connected(incognito: Bool)
    case lost
  }
  private(set) var chromeConnection: ChromeConnection = .waiting
  private(set) var lastChromeSyncDate: Date?

  var chromeIncognitoAllowed: Bool? {
    guard case .connected(let allowed) = chromeConnection else { return nil }
    return allowed
  }

  func receivedChromeSync(incognito: Bool) {
    lastChromeSync = uptime()
    lastChromeSyncDate = now()
    chromeConnection = .connected(incognito: incognito)
    chromeDisconnected = false
  }

  private func checkChromeConnection() {
    if let lastChromeSync, uptime() - lastChromeSync > Self.connectionGrace {
      chromeConnection = .lost
    }
    // The boundary tick precedes the async calendar result. Let that result decide
    // whether there was a real gap before resetting the connection timeout.
    if let current, now() >= current.event.end { return }
    guard let session = websiteSession, session.profile.permits(appID: Self.chromeID),
      chromeRunning()
    else {
      connectionRequiredSince = nil
      chromeDisconnected = false
      return
    }
    let time = uptime()
    let start = connectionRequiredSince ?? time
    connectionRequiredSince = start
    chromeDisconnected = time - max(lastChromeSync ?? start, start) > Self.connectionGrace
  }

  private static let rescanInterval: TimeInterval = 5 * 60
  private static let retryInterval: TimeInterval = 30
  private(set) var access: CalendarAccess
  var usesEventKit: () -> Bool = { true }
  private let authorization: () -> CalendarAccess
  private let requestAccess: () async throws -> Bool
  private let profiles: () -> [FocusProfile]
  private let now: () -> Date
  private let uptime: () -> TimeInterval
  private let chromeRunning: () -> Bool
  private let accessMinutes: () -> Int
  private var exceptions = FocusExceptions()
  // Use occurrence IDs so the next repeat of an event remains eligible.
  private var skipped: [String: Date] = [:]
  private let read: (Date) async throws -> [FocusEvent]
  private var schedule = FocusSchedule()
  private var overlappingEvents: [FocusEvent] = []
  private var nextRefresh = Date.distantPast
  private var subscriptions = Set<AnyCancellable>()
  private var pending: Task<Void, Never>?
  private var revision = 0
  // A covered occurrence can resume between two Chrome polls.
  private(set) var sessionGeneration = 0
  var requestedWebsite: String?
  private(set) var current: FocusSession? {
    didSet {
      if oldValue?.event.id != current?.event.id || oldValue?.profile.id != current?.profile.id {
        sessionGeneration += 1
        let previousEnd = oldValue?.event.end ?? .distantPast
        if (current?.event.start ?? .distantFuture) > previousEnd {
          connectionRequiredSince = nil
          chromeDisconnected = false
        }
        requestedWebsite = nil
        exceptions = FocusExceptions()
      }
    }
  }
  private(set) var remaining = 0
  private(set) var readFailed = false

  init(
    profiles: @escaping () -> [FocusProfile], now: @escaping () -> Date,
    uptime: @escaping () -> TimeInterval = {
      let elapsed = ContinuousClock.Instant.now - FocusMonitor.origin
      let parts = elapsed.components
      return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    },
    chromeRunning: @escaping () -> Bool = {
      !NSRunningApplication.runningApplications(withBundleIdentifier: FocusMonitor.chromeID).isEmpty
    },
    access: @escaping () -> CalendarAccess = { .granted },
    requestAccess: @escaping () async throws -> Bool = { false },
    accessMinutes: @escaping () -> Int = { FocusSettings().temporaryAccessMinutes },
    read: @escaping (Date) async throws -> [FocusEvent]
  ) {
    self.profiles = profiles
    self.authorization = access
    self.requestAccess = requestAccess
    self.access = access()
    self.now = now
    self.uptime = uptime
    self.chromeRunning = chromeRunning
    self.accessMinutes = accessMinutes
    self.read = read
  }

  func refresh() async {
    guard !Task.isCancelled else { return }
    revision += 1
    let request = revision
    nextRefresh = .distantFuture
    guard checkAccess() else { return }
    let requestedAt = now()
    if let current, requestedAt >= current.event.end {
      selectKnownSuccessor(at: requestedAt)
    }
    do {
      let events = try await read(requestedAt)
      let time = now()
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      for event in events where skipped[event.id] != nil {
        skipped[event.id] = event.end
      }
      skipped = skipped.filter { $0.value > time }
      let eligible = events.filter { skipped[$0.id] == nil }
      let decision = schedule.evaluate(events: eligible, profiles: profiles(), at: time)
      current = decision.current
      // A lower-priority event can start without scheduling a calendar refresh.
      if let winner = decision.current?.event {
        overlappingEvents = eligible.filter {
          $0.id != winner.id && !$0.isAllDay && !$0.isCancelled
            && $0.start <= winner.end && time < $0.end
        }
      } else {
        overlappingEvents = []
      }
      nextRefresh = min(
        decision.nextChange ?? .distantFuture, time.addingTimeInterval(Self.rescanInterval))
      updateCountdown(at: time)
      readFailed = false
    } catch {
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      nextRefresh = now().addingTimeInterval(Self.retryInterval)
      overlappingEvents = []
      current = nil
      remaining = 0
      readFailed = true
    }
  }

  private func checkAccess() -> Bool {
    access = authorization()
    guard access != .granted else { return true }
    schedule = FocusSchedule()
    overlappingEvents = []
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
      .sink { [weak self] notification in
        guard let self else { return }
        if notification.name == .EKEventStoreChanged && !self.usesEventKit() { return }
        self.requestRefresh()
      }.store(in: &subscriptions)
    Timer.publish(every: 1, on: .main, in: .common).autoconnect()
      .sink { [weak self] _ in self?.tick() }.store(in: &subscriptions)
    await refresh()
  }

  func stop() {
    exceptions = FocusExceptions()
    revision += 1
    subscriptions.removeAll()
    pending?.cancel()
    pending = nil
  }

  func requestCalendarAccess() async throws -> Bool {
    defer { synchronizeCalendarAccess() }
    switch authorization() {
    case .granted: return true
    case .needsAuthorization: return try await requestAccess()
    case .disabled, .denied: return false
    }
  }

  // Publish permission changes before dismissing settings, without waiting for calendar I/O.
  func synchronizeCalendarAccess() {
    revision += 1
    if checkAccess() {
      requestRefresh()
    } else {
      pending?.cancel()
    }
  }

  func sourceChanged() {
    pending?.cancel()
    schedule = FocusSchedule()
    skipped.removeAll()
    overlappingEvents.removeAll()
    current = nil
    remaining = 0
    readFailed = false
    synchronizeCalendarAccess()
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
    checkChromeConnection()
    if !exceptions.grants.isEmpty { exceptions.expire(at: uptime()) }
    let seconds = current.map { max(0, Int(ceil($0.event.end.timeIntervalSince(time)))) } ?? 0
    if remaining != seconds { remaining = seconds }
  }

  var countdown: String {
    let minutes = remaining / 60
    return String(format: "%02d:%02d", minutes, remaining % 60)
  }

  private nonisolated static let origin = ContinuousClock.Instant.now

  var grants: [AccessTarget: TimeInterval] { exceptions.grants }
  func grantSeconds(_ target: AccessTarget) -> Int {
    guard let expiry = grants[target] else { return 0 }
    return Int(min(Double(remaining), max(0, ceil(expiry - uptime()))))
  }
  var secondsLeft: Int { exceptions.secondsLeft(at: uptime()) }

  // Keep a stable wall-clock reference for Chrome, including across system clock corrections.
  private var wallOrigin: Date?
  var websiteGrants: [String: Int64] {
    guard let session = websiteSession else { return [:] }
    let tick = uptime()
    let origin = now().addingTimeInterval(-tick)
    if let previous = wallOrigin, abs(origin.timeIntervalSince(previous)) < 0.1 {
      return deadlines(at: tick, origin: previous, end: session.event.end)
    }
    wallOrigin = origin
    return deadlines(at: tick, origin: origin, end: session.event.end)
  }

  private func deadlines(at tick: TimeInterval, origin: Date, end: Date) -> [String: Int64] {
    var result: [String: Int64] = [:]
    for (target, expiry) in grants where expiry > tick {
      guard case .website(let host) = target else { continue }
      let deadline = min(end, origin.addingTimeInterval(expiry))
      result[host] = Int64(deadline.timeIntervalSince1970 * 1000)
    }
    return result
  }

  var websiteSession: FocusSession? {
    guard let active else { return nil }
    let profile = active.profile
    if profile.websiteMode == .unrestricted
      || (profile.websiteMode == .block && profile.domains.isEmpty)
    {
      return nil
    }
    return active
  }

  private var active: FocusSession? {
    let time = now()
    guard let current, current.event.start <= time, time < current.event.end,
      authorization() == .granted
    else { return nil }
    return current
  }

  func isAllowed(_ target: AccessTarget) -> Bool {
    guard let active else { return true }
    if exceptions.allows(target, at: uptime()) { return true }
    switch target {
    case .application(let id):
      if id == Self.chromeID && chromeDisconnected { return false }
      return active.profile.permits(appID: id)
    case .website(let host): return active.profile.permitsWebsite(host)
    }
  }

  func beginHold(_ target: AccessTarget, reason: String) {
    guard !isAllowed(target) else { return }
    exceptions.beginHold(target, reason: reason, at: uptime())
  }

  func completeHold() -> Bool {
    guard active != nil else { return false }
    return exceptions.completeHold(at: uptime(), minutes: accessMinutes()) != nil
  }

  func cancelRequest() { exceptions.cancel() }

  func requestEnd(reason: String) {
    guard active != nil else { return }
    exceptions.requestEnd(reason: reason, at: uptime())
  }

  func confirmEnd() async {
    guard let active, exceptions.confirmEnd(at: uptime()) else { return }
    skipped[active.event.id] = active.event.end
    selectKnownSuccessor(at: now())
    await refresh()
  }

  // Keep the menu, app guard and Chrome on the same rules during EventKit I/O.
  // The fresh read still reconciles edits, cancellations and new arrivals.
  private func selectKnownSuccessor(at time: Date) {
    current = schedule.evaluate(events: overlappingEvents, profiles: profiles(), at: time).current
    overlappingEvents.removeAll { $0.id == current?.event.id }
    updateCountdown(at: time)
  }
}
