import FocusCore
import XCTest

final class FocusExceptionTests: XCTestCase {
  private let app = AccessTarget.application("com.example.player")
  private var exceptions = FocusExceptions()

  func testContinuousPressCompletesExactlyOnceAtThirtySeconds() {
    exceptions.beginHold(app, reason: "听力练习", at: 100)
    XCTAssertEqual(exceptions.secondsLeft(at: 109.5), 21)
    XCTAssertNil(exceptions.completeHold(at: 129.999))
    XCTAssertEqual(exceptions.completeHold(at: 130), app)
    XCTAssertNil(exceptions.completeHold(at: 131))
  }

  func testBlankReasonCannotStartHold() {
    exceptions.beginHold(app, reason: " \t\n", at: 0)
    XCTAssertNil(exceptions.completeHold(at: 30))
  }

  func testClickOrInterruptedPressNeverAccumulates() {
    exceptions.beginHold(app, reason: "查询", at: 0)
    exceptions.cancel()
    XCTAssertNil(exceptions.completeHold(at: 35))
    exceptions.beginHold(app, reason: "查询", at: 40)
    XCTAssertNil(exceptions.completeHold(at: 69))
    exceptions.cancel()
    XCTAssertEqual(exceptions.secondsLeft(at: 69), 0)
    exceptions.beginHold(app, reason: "查询", at: 69)
    XCTAssertNil(exceptions.completeHold(at: 70))
    exceptions.cancel()
    XCTAssertNil(exceptions.completeHold(at: 200))
  }

  func testOnlyExactTargetIsAllowedForThreeMinutesAfterGrant() {
    exceptions.beginHold(.website("youtube.com"), reason: "查看示例", at: 0)
    _ = exceptions.completeHold(at: 30)
    XCTAssertTrue(exceptions.allows(.website("youtube.com"), at: 209))
    XCTAssertFalse(exceptions.allows(.website("music.youtube.com"), at: 209))
    XCTAssertFalse(exceptions.allows(.application("youtube.com"), at: 209))
    XCTAssertFalse(exceptions.allows(.website("youtube.com"), at: 210))
  }

  func testCustomDurationIsFixedAtGrantAndExpiryIsProactive() {
    exceptions.beginHold(app, reason: "练习", at: 20)
    _ = exceptions.completeHold(at: 50, minutes: 5)
    exceptions.beginHold(.website("example.org"), reason: "资料", at: 60)
    _ = exceptions.completeHold(at: 90, minutes: 1)
    exceptions.expire(at: 150)
    XCTAssertTrue(exceptions.allows(app, at: 349))
    XCTAssertEqual(exceptions.grants, [app: 350])
    exceptions.expire(at: 350)
    XCTAssertTrue(exceptions.grants.isEmpty)
  }

  func testEarlyEndWaitsForExplicitConfirmationAndCanBeCancelled() {
    exceptions.requestEnd(reason: " \n", at: 0)
    XCTAssertFalse(exceptions.confirmEnd(at: 60))
    exceptions.requestEnd(reason: "准备完毕", at: 100)
    XCTAssertEqual(exceptions.secondsLeft(at: 100), 60)
    XCTAssertFalse(exceptions.confirmEnd(at: 159))
    XCTAssertEqual(exceptions.secondsLeft(at: 160), 0)
    exceptions.cancel()
    XCTAssertFalse(exceptions.confirmEnd(at: 161))
    exceptions.requestEnd(reason: "准备完毕", at: 200)
    XCTAssertTrue(exceptions.confirmEnd(at: 260))
    XCTAssertFalse(exceptions.confirmEnd(at: 261))
  }
}
