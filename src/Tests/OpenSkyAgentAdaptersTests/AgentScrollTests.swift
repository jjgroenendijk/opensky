// `input scroll` turns the wheel only over the open map.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyMenusInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct AgentScrollTests {
    private let host = AgentHost()

    @Test func theWheelZoomsTheOpenMapAndNothingElse() throws {
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(throws: AgentFailure.self) { try world.scrollMenu(steps: 2) }
        #expect(host.fakeMapMenu.zoomCalls.isEmpty)
        host.fakeMapMenu.mode = .world
        let reply = try world.scrollMenu(steps: 2)
        #expect(reply["steps"] == 2)
        #expect(host.fakeMapMenu.zoomCalls.map(\.steps) == [2])
        #expect(host.fakeMapMenu.zoomCalls.first?.gamepad == false)
    }
}
