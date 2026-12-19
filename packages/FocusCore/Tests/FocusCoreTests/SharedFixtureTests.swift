import Foundation
import XCTest

final class SharedFixtureTests: XCTestCase {
  func testSharedCasesHaveInputsAndExplicitExpectations() throws {
    let timelines = try read("focus-timelines", as: [Timeline].self)
    let domains = try read("domain-rules", as: [Domain].self)
    let protocolData = try read("chrome-protocol", as: ProtocolCases.self)
    let valid = [protocolData.sync, protocolData.state, protocolData.clear, protocolData.unlock]
    XCTAssertEqual(valid.map(\.type), ["sync", "state", "clear", "unlock"])
    let messages = valid.count + protocolData.invalidRequests.count + protocolData.invalidReplies.count
    let steps = timelines.reduce(0) { $0 + $1.steps.count }
    print("timelines, steps, domains, protocol = \(timelines.count), \(steps), \(domains.count), \(messages)")
    XCTAssertEqual([timelines.count, steps, domains.count, messages], [5, 20, 9, 11])
    XCTAssertEqual(Set(timelines.map(\.id)).count, timelines.count)
    for timeline in timelines {
      XCTAssertFalse(timeline.steps.isEmpty)
      var previous = -1
      for step in timeline.steps {
        XCTAssertGreaterThanOrEqual(step.at, previous)
        previous = step.at
        let expected = step.expected
        XCTAssertEqual(expected.event == nil, expected.profile == nil)
        if let event = expected.event, let profile = expected.profile {
          XCTAssertTrue(timeline.events.contains { $0.id == event })
          XCTAssertTrue(timeline.profiles.contains { $0.id == profile })
        }
        if let next = expected.next { XCTAssertGreaterThan(next, step.at) }
      }
    }
  }

  private func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../fixtures/\(name).json")
    return try JSONDecoder().decode(type, from: Data(contentsOf: url))
  }

  private struct Domain: Decodable {
    let mode, host: String
    let domains: [String]
    let allowed: Bool
  }

  private struct ProtocolCases: Decodable {
    struct Message: Decodable { let type: String }
    let sync, state, clear, unlock: Message
    let invalidRequests, invalidReplies: [Message?]
  }

  private struct Timeline: Decodable {
    struct Input: Decodable { let id: String }
    struct Step: Decodable {
      struct Expected: Decodable {
        let event, profile: String?
        let next: Int?
        let grants: [String]
      }
      let at: Int
      let expected: Expected
    }
    let id: String
    let profiles, events: [Input]
    let steps: [Step]
  }
}
