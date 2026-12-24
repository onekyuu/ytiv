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
  nonisolated static let edgeID = "com.microsoft.edgemac"

  enum ChromeConnection: Equatable {
    case waiting
    case connected(incognito: Bool)
    case lost
  }

  @Observable final class BrowserLink {
    var enabled: Bool {
      didSet {
        if !enabled {
          lastSync = nil
          date = nil
          probed = false
          state = .waiting
          resetGrace()
        }
      }
    }
    var probed = false
    private(set) var state: ChromeConnection = .waiting
    private(set) var date: Date?
    private(set) var restricted = false
    private var since: TimeInterval?
    private var lastSync: TimeInterval?
    private static let grace: TimeInterval = 10

    init(enabled: Bool) { self.enabled = enabled }

    func resetGrace() {
      since = nil
      restricted = false
    }

    func sync(_ incognito: Bool, at date: Date, tick: TimeInterval) {
      lastSync = tick
      self.date = date
      state = .connected(incognito: incognito)
      restricted = false
    }

    func check(at tick: TimeInterval, required: Bool, atBoundary: Bool) {
      if let lastSync, tick - lastSync > Self.grace { state = .lost }
      // A pending calendar read may cover a continuous boundary.
      if atBoundary { return }
      guard required else {
        resetGrace()
        return
      }
      let start = since ?? tick
      since = start
      restricted = tick - max(lastSync ?? start, start) > Self.grace
    }
  }

  let chrome = BrowserLink(enabled: true)
  let edge = BrowserLink(enabled: false)
  var edgeRunning: () -> Bool = {
    !NSRunningApplication.runningApplications(withBundleIdentifier: FocusMonitor.edgeID).isEmpty
  }
  var chromeDisconnected: Bool { chrome.restricted }
  var chromeConnection: ChromeConnection { chrome.state }
  var lastChromeSyncDate: Date? { chrome.date }
  var chromeIncognitoAllowed: Bool? {
    guard case .connected(let allowed) = chrome.state else { return nil }
    return allowed
  }

  func receivedSync(_ link: BrowserLink, incognito: Bool) {
    link.sync(incognito, at: now(), tick: uptime())
  }

  func browserRestricted(_ id: String) -> Bool {
    (id == Self.chromeID && chrome.restricted) || (id == Self.edgeID && edge.restricted)
  }

  private func checkBrowserConnections() {
    let profile = websiteSession?.profile
    let boundary = current.map { now() >= $0.event.end } ?? false
    let tick = uptime()
    chrome.check(
      at: tick,
      required: chrome.enabled && profile?.permits(appID: Self.chromeID) == true && chromeRunning(),
      atBoundary: boundary)
    edge.check(
      at: tick,
      required: edge.enabled && profile?.permits(appID: Self.edgeID) == true && edgeRunning(),
      atBoundary: boundary)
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
  var onCelebrate: (() -> Void)?
  private var notifiedOccurrences = Set<String>()
  private static let reminderGrace: TimeInterval = 5 * 60
  private static let celebrationGrace: TimeInterval = 5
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
    if event.id == manual?.event.id { return min(event.end, nextBoundary) }
    return min(event.end, cloudPolicy.validUntil ?? event.end)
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
    guard !isManual, readFailed, let current else { return nil }
    return restrictionEnd(current.event)
  }

  private func expireCloud(at time: Date) {
    let trustedUntil = cloudPolicy.validUntil
    guard cloudPolicy.expireIfNeeded(at: time, tick: uptime()) else { return }
    knownEvents.removeAll()
    let reachedEnd =
      isManual || (current.map { $0.event.end <= (trustedUntil ?? .distantPast) } ?? false)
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
          chrome.resetGrace()
          edge.resetGrace()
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

  var manual: FocusSession? { schedule.manual }
  var manualStarted: Bool { schedule.manualStarted }
  var manualNotice: String? { schedule.manualNotice }
  var isManual: Bool { manual != nil && current?.event.id == manual?.event.id }

  func planManual(_ profile: FocusProfile, start: Date?, minutes: Int) -> String? {
    let time = now()
    if checkAccess() { expireCloud(at: time) }
    evaluateKnown(at: time)
    if current != nil && !isManual { return "日历专注进行中，结束后可新建手动专注。" }
    let error = schedule.plan(
      profile: profile, start: start ?? time, minutes: minutes, at: time,
      events: knownEvents.filter { skipped[$0.id] == nil }, profiles: profiles())
    if error == nil { evaluateKnown(at: time) }
    return error
  }

  func cancelManualReservation() {
    let time = now()
    evaluateKnown(at: time)
    schedule.cancelReservation()
    evaluateKnown(at: time)
  }

  func profilesChanged() {
    evaluateKnown(at: now())
    requestRefresh()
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
    // The active occurrence may have ended while the request was in flight.
    let snapshotTrusted = retryAt != nil && cloudPolicy.validUntil != nil
    if !isManual, snapshotTrusted, let current,
      current.event.start <= time, current.event.end > time
    {
      knownEvents = [current.event]
    } else {
      knownEvents.removeAll()
    }
    evaluateKnown(at: time, allowCompletion: snapshotTrusted)
  }

  private func evaluateKnown(at time: Date, allowCompletion: Bool = true) {
    skipped = skipped.filter { $0.value > time }
    let eligible = knownEvents.filter { skipped[$0.id] == nil }
    let wasManual = isManual
    let decision = schedule.evaluate(events: eligible, profiles: profiles(), at: time)
    let previous = current
    current = decision.current
    if readFailed, !usesEventKit(), current == nil || isManual { knownEvents.removeAll() }
    nextBoundary = decision.nextChange ?? .distantFuture
    evaluatedAt = time
    updateCountdown(at: time)

    guard allowCompletion || wasManual, let previous, previous.event.id != current?.event.id,
      time >= previous.event.end,
      time.timeIntervalSince(previous.event.end) <= Self.reminderGrace,
      wasManual || authorization() == .granted,
      notifiedOccurrences.insert(previous.event.id).inserted
    else { return }
    onFocusEnd?(previous.profile.name, current?.profile.name)
    if current == nil, time.timeIntervalSince(previous.event.end) <= Self.celebrationGrace {
      onCelebrate?()
    }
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
    schedule.resetCalendar()
    isRefreshing = false
    knownEvents = []
    evaluateKnown(at: now(), allowCompletion: false)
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
    schedule.resetCalendar()
    skipped.removeAll()
    cloudPolicy = CloudRefreshPolicy()
    lastSuccess = nil
    eventCount = 0
    isRefreshing = false
    knownEvents.removeAll()
    evaluateKnown(at: now(), allowCompletion: false)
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
    let boundary = time >= nextBoundary || time < evaluatedAt
    let manualExpired = manual.map { time >= $0.event.end } ?? false
    if manualExpired || (boundary && (!usesEventKit() || manual != nil)) {
      evaluateKnown(at: time)
    }
    if authorization() != access || time >= nextRefresh || cloudPolicy.retryDue(at: uptime()) {
      nextRefresh = .distantFuture
      requestRefresh()
    }
    updateCountdown(at: time)
  }

  private func updateCountdown(at time: Date) {
    checkBrowserConnections()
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
      isManual || (!cloudPolicy.isExpired(at: time, tick: uptime()) && authorization() == .granted)
    else { return nil }
    return current
  }

  func isAllowed(_ target: AccessTarget) -> Bool {
    guard let active else { return true }
    if exceptions.allows(target, at: uptime()) { return true }
    switch target {
    case .application(let id):
      if browserRestricted(id) { return false }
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
    if isManual {
      schedule.finishManual()
      evaluateKnown(at: now(), allowCompletion: false)
      return
    }
    skipped[active.event.id] = active.event.end
    evaluateKnown(at: now())
    await refresh()
  }

}
