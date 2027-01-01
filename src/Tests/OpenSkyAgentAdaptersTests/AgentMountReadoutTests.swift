// The mount readout shows the orders and markers of a ridden dragon.

import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

extension AgentReadoutTests {
    @Test func theMountStateShowsTheOrderAndTheMarkersOfARiddenDragon() throws {
        let drive = FakePlayerMountDrivePort()
        drive.mount = .generated(7)
        drive.kind = .dragon
        drive.motion = .still
        drive.turn = AngleController()
        host.fakeMounts.drive = drive
        host.fakeMounts.phase = .riding
        host.fakeMounts.dragonOrders.breath = .ready
        host.fakeMounts.dragonOrders.waitingOrder = .land
        host.fakeMounts.dragonOrders.isFlightMarked = true
        host.fakeMounts.dragonOrders.travelPoint = SIMD3(1, 2, 3)

        let orders = try object(object(world.query(.mount(reference: nil)))["orders"] ?? .null)
        #expect(orders["waitingOrder"] == .string("land"))
        #expect(orders["flightMark"] == .bool(true))
        #expect(orders["travelPoint"] == AgentJSON(SIMD3<Float>(1, 2, 3)))
        #expect(orders["orbitMarker"] == .null)

        host.fakeMounts.dragonOrders.orbitMarker = SIMD3(4, 5, 6)
        let marked = try object(object(world.query(.mount(reference: nil)))["orders"] ?? .null)
        #expect(marked["orbitMarker"] == AgentJSON(SIMD3<Float>(4, 5, 6)))
    }
}
