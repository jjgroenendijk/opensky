// `input scroll` turns the wheel over the open map, or else for the camera zoom.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyMenusInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct AgentScrollTests {
    private let host = AgentHost()

    @Test func theWheelZoomsTheOpenMapElseTheCamera() throws {
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(try world.scrollMenu(steps: -1)["camera"] == true)
        #expect(host.fakeCameraInput.addZoomCalls == [-1])
        #expect(host.fakeMapMenu.zoomCalls.isEmpty)
        host.fakeMapMenu.mode = .world
        let reply = try world.scrollMenu(steps: 2)
        #expect(reply["steps"] == 2)
        #expect(host.fakeMapMenu.zoomCalls.map(\.steps) == [2])
        #expect(host.fakeMapMenu.zoomCalls.first?.gamepad == false)
        #expect(host.fakeCameraInput.addZoomCalls == [-1])
    }
}
