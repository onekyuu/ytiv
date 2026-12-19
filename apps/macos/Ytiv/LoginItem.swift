import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItem {
  private let getStatus: () -> SMAppService.Status
  private let update: (Bool) throws -> Void
  private(set) var status: SMAppService.Status
  private(set) var errorMessage: String?

  convenience init() {
    let service = SMAppService.mainApp
    self.init(
      status: { service.status },
      update: { enabled in
        if enabled { try service.register() } else { try service.unregister() }
      })
  }

  init(status: @escaping () -> SMAppService.Status, update: @escaping (Bool) throws -> Void) {
    self.getStatus = status
    self.update = update
    self.status = status()
  }

  func setEnabled(_ enabled: Bool) {
    do {
      try update(enabled)
      errorMessage = nil
    } catch {
      errorMessage = error.localizedDescription
    }
    refresh()
  }

  func refresh() { status = getStatus() }
}
