import ServiceManagement
import XCTest

@testable import Ytiv

@MainActor
final class LoginItemTests: XCTestCase {
  func testChangeSurvivesRelaunchAndApprovalIsNotEnabled() {
    var system = SMAppService.Status.notRegistered
    let login = LoginItem(
      status: { system },
      update: { enabled in
        system = enabled ? .requiresApproval : .notRegistered
      })
    login.setEnabled(true)
    XCTAssertEqual(login.status, .requiresApproval)
    system = .enabled
    login.refresh()
    XCTAssertEqual(login.status, .enabled)
    let relaunched = LoginItem(status: { system }, update: { _ in system = .notRegistered })
    XCTAssertEqual(relaunched.status, .enabled)
    relaunched.setEnabled(false)
    login.refresh()
    XCTAssertEqual(login.status, .notRegistered)
  }

  func testRegistrationFailureIsVisibleAndNeverPretendsSuccess() {
    let login = LoginItem(
      status: { .notRegistered }, update: { _ in throw CocoaError(.fileWriteNoPermission) })
    login.setEnabled(true)
    XCTAssertNotNil(login.errorMessage)
    XCTAssertEqual(login.status, .notRegistered)
  }
}
