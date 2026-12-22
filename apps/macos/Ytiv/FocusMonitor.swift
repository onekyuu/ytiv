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

  private(set) var access: CalendarAccess
  var calendarSource: () -> CalendarSource? = { .apple }
  private func usesEventKit() -> Bool { calendarSource() == .apple }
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
  var onFocusEnd: ((String, String?) -> Void)?
  private var notifiedOccurrences = Set<String>()
  private static let reminderGrace: TimeInterval = 5 * 60
  private var schedule = FocusSchedule()
  private var knownEvents: [FocusEvent] = []
  private var nextBoundary = Date.distantFuture
  private var evaluatedAt = Date.distantPast
  private(set) var isRefreshing = false
  private var cloudPolicy = CloudRefreshPolicy()
  var retryAt: Date? { cloudPolicy.retryAt }
  var needsReconnect: Bool { cloudPolicy.needsReconnect }
  private(set) var lastSuccess: Date?
  private(set) var eventCount = 0
  private var nextRefresh = Date.distantPast

  func restrictionEnd(_ event: FocusEvent) -> Date {
    min(event.end, cloudPolicy.validUntil ?? event.end)
  }

  var refreshSummary: String {
    if access == .disabled { return "日历联动已关闭。" }
    if needsReconnect { return "日历授权已失效，请重新连接。" }
    if isRefreshing { return "正在刷新日程…" }
    if readFailed { return "日历刷新失败。" }
    if lastSuccess == nil { return "等待首次读取。" }
    return eventCount == 0 ? "未来七天没有定时日程。" : "已读取 \(eventCount) 条定时日程。"
  }

  var temporaryEnd: Date? {
    guard readFailed, let current else { return nil }
    return restrictionEnd(current.event)
  }

  private func expireCloud(at time: Date) {
    let trustedUntil = cloudPolicy.validUntil
    guard cloudPolicy.expireIfNeeded(at: time, tick: uptime()) else { return }
    knownEvents.removeAll()
    let reachedEnd = current.map { $0.event.end <= (trustedUntil ?? .distantPast) } ?? false
    evaluateKnown(at: time, allowCompletion: reachedEnd)
  }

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

  private func cloudFailure(_ error: Error) {
    readFailed = true
    let time = now()
    expireCloud(at: time)
    cloudPolicy.failed(error, at: time, tick: uptime())
    nextRefresh =
      needsReconnect || retryAt != nil
      ? .distantFuture
      : time.addingTimeInterval(CloudRefreshPolicy.pollInterval(for: calendarSource()))
    // Only the occurrence that was actually active may survive a failed read.
    if retryAt != nil, let current, cloudPolicy.validUntil != nil, current.event.start <= time,
      current.event.end > time
    {
      knownEvents = [current.event]
    } else {
      knownEvents.removeAll()
    }
    evaluateKnown(at: time, allowCompletion: false)
  }

  private func evaluateKnown(at time: Date, allowCompletion: Bool = true) {
    skipped = skipped.filter { $0.value > time }
    let eligible = knownEvents.filter { skipped[$0.id] == nil }
    let decision = schedule.evaluate(events: eligible, profiles: profiles(), at: time)
    let previous = current
    current = decision.current
    if readFailed, !usesEventKit(), current == nil { knownEvents.removeAll() }
    nextBoundary = decision.nextChange ?? .distantFuture
    evaluatedAt = time
    updateCountdown(at: time)

    guard allowCompletion, let previous, previous.event.id != current?.event.id,
      time >= previous.event.end,
      time.timeIntervalSince(previous.event.end) <= Self.reminderGrace,
      authorization() == .granted,
      notifiedOccurrences.insert(previous.event.id).inserted
    else { return }
    onFocusEnd?(previous.profile.name, current?.profile.name)
  }

  func refresh() async {
    guard !Task.isCancelled, checkAccess() else { return }
    let requestedAt = now()
    let cloud = !usesEventKit()
    if cloud {
      expireCloud(at: requestedAt)
      evaluateKnown(at: requestedAt)
      guard !isRefreshing, cloudPolicy.begin(at: uptime()) else { return }
    } else if let current, requestedAt >= current.event.end {
      evaluateKnown(at: requestedAt)
    }
    revision += 1
    let request = revision
    nextRefresh = .distantFuture
    isRefreshing = true
    defer { if request == revision { isRefreshing = false } }
    do {
      let events = try await read(requestedAt)
      let time = now()
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      for event in events where skipped[event.id] != nil {
        skipped[event.id] = event.end
      }
      lastSuccess = time
      eventCount = events.count
      if cloud { cloudPolicy.succeeded(at: time, tick: uptime()) }
      knownEvents = events
      readFailed = false
      evaluateKnown(at: time)
      nextRefresh = time.addingTimeInterval(CloudRefreshPolicy.pollInterval(for: calendarSource()))
      if !cloud { nextRefresh = min(nextBoundary, nextRefresh) }
    } catch {
      guard !Task.isCancelled, request == revision, checkAccess() else { return }
      if cloud {
        cloudFailure(error)
        return
      }
      nextRefresh = now().addingTimeInterval(CloudRefreshPolicy.firstRetry)
      knownEvents = []
      evaluateKnown(at: now(), allowCompletion: false)
      readFailed = true
    }
  }

  private func checkAccess() -> Bool {
    access = authorization()
    guard access != .granted else { return true }
    schedule = FocusSchedule()
    isRefreshing = false
    knownEvents = []
    nextBoundary = .distantFuture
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
    requestRefresh()
    await pending?.value
  }

  func stop() {
    exceptions = FocusExceptions()
    revision += 1
    isRefreshing = false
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
    if !usesEventKit(), authorization() == access, access == .granted { return }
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
    cloudPolicy = CloudRefreshPolicy()
    lastSuccess = nil
    eventCount = 0
    isRefreshing = false
    knownEvents.removeAll()
    nextBoundary = .distantFuture
    current = nil
    remaining = 0
    readFailed = false
    access = .disabled
    synchronizeCalendarAccess()
  }

  func requestRefresh() {
    if !usesEventKit(), isRefreshing {
      expireCloud(at: now())
      evaluateKnown(at: now())
      return
    }
    pending?.cancel()
    pending = Task { [weak self] in await self?.refresh() }
  }

  func tick() {
    let time = now()
    expireCloud(at: time)
    if !usesEventKit(), time >= nextBoundary || time < evaluatedAt { evaluateKnown(at: time) }
    if authorization() != access || time >= nextRefresh || cloudPolicy.retryDue(at: uptime()) {
      nextRefresh = .distantFuture
      requestRefresh()
    }
    updateCountdown(at: time)
  }

  private func updateCountdown(at time: Date) {
    checkChromeConnection()
    if !exceptions.grants.isEmpty { exceptions.expire(at: uptime()) }
    let seconds =
      current.map { max(0, Int(ceil((temporaryEnd ?? $0.event.end).timeIntervalSince(time)))) } ?? 0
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
      return deadlines(at: tick, origin: previous, end: restrictionEnd(session.event))
    }
    wallOrigin = origin
    return deadlines(at: tick, origin: origin, end: restrictionEnd(session.event))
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
    guard let current, current.event.start <= time, time < restrictionEnd(current.event),
      !cloudPolicy.isExpired(at: time, tick: uptime()),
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
    evaluateKnown(at: now())
    await refresh()
  }

}
