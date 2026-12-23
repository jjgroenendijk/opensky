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

    @Test func aLookTurnsTheOpenWorldMap() throws {
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        host.fakeMapMenu.camera = WorldMapCamera(limits: WorldMapLimits(
            minimum: .zero, maximum: SIMD2(1, 1), minHeight: 1, maxHeight: 2, initialPitch: 50
        ), focus: .zero)
        try world.look(yawDegrees: 5, pitchDegrees: 3)
        #expect(host.fakeMapMenu.turnCalls.map(\.yaw) == [5])
        #expect(host.fakeMapMenu.turnCalls.map(\.pitch) == [-3], "the map counts down")
        #expect(host.fakeCameraInput.addLookCalls.isEmpty)
    }
}
