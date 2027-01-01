// The mount readout shows the orders and markers of a ridden dragon.

import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkyMenusInterface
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

// MARK: - Flight orders

extension AgentReadoutTests {
    @Test func aFlightOrderReachesTheDragon() throws {
        #expect(throws: AgentFailure.self, "it does not fly") {
            try world.perform(.flight(reference: "player", order: .land))
        }
        host.fakeCombatWorld.actorFliesResult = true
        let orders: [(AgentFlightOrder, DragonFlightOrder)] = [
            (.takeOff, .takeOff), (.land, .land), (.perch, .perch), (.hasty, .hastyLand),
            (.crash, .crashLand)
        ]
        for (order, _) in orders {
            _ = try world.perform(.flight(reference: "player", order: order))
        }
        #expect(host.fakeDragonFlight.orderCalls.map(\.order) == orders.map(\.1))
    }

    @Test func aGrabOrderNamesItsTarget() throws {
        host.fakeCombatWorld.actorFliesResult = true
        #expect(throws: AgentFailure.self, "it names no target") {
            try world.perform(.flight(reference: "player", order: .grab))
        }
        _ = try world.perform(.flight(reference: "player", order: .grab, target: "player"))
        #expect(host.fakeDragonFlight.orderGrabCalls.map(\.target) == [.player])
        let drive = FakePlayerMountDrivePort()
        drive.mount = .player
        host.fakeMounts.drive = drive
        #expect(throws: AgentFailure.self, "the player rides it") {
            try world.perform(
                .flight(reference: "player", order: .grab, target: "player")
            )
        }
    }

    @Test func theHUDStateNamesEachCompassMarker() throws {
        let kinds: [HUDCompassMarkerKind] = [
            .location(icon: 3), .undiscovered(icon: 4), .quest, .questDoor, .enemy, .playerSet
        ]
        host.fakeHud.shownCompassMarkers = kinds.map {
            HUDCompassMarker(headingDegrees: 90, kind: $0)
        }
        let hud = try object(#require(object(world.query(.menu))["hud"]))
        guard case let .array(markers)? = hud["compassMarkers"] else {
            Issue.record("no compass markers")
            return
        }
        #expect(markers.map { object($0)["kind"] } == [
            "location", "undiscovered", "quest", "questDoor", "enemy", "playerSet"
        ].map { AgentJSON.string($0) })
        #expect(markers.map { object($0)["icon"] }.prefix(3) == [AgentJSON(3), AgentJSON(4), .null])
    }
}
