// A dragon with a behaviour graph changes its flight phase only when the graph says so: a
// refused take-off leaves it on the ground, and a landing waits until it cruises.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct DragonRefusedTakeOffTests {
    private typealias Names = DragonFlightGraphNames
    private static let dragon = ReferenceKey.generated(7)
    private static let tower = DragonPerch(reference: .generated(9), feet: SIMD3(0, 0, 500), yaw: 1)

    private let world = FakeDragonFlightWorld()
    private let flight: DragonFlightCoordinator

    init() {
        var candidate = DragonFlightCandidate(key: Self.dragon, feet: SIMD3(0, 0, 0), yaw: 0)
        candidate.fight = .air
        candidate.target = SIMD3(1000, 0, 0)
        world.candidates = [candidate]
        world.rootTravel = .zero
        flight = DragonFlightCoordinator(world: world)
    }

    private func step(_ count: Int = 1) {
        for _ in 0 ..< count {
            flight.tick(deltaTime: 1.0 / 30)
        }
    }

    @Test func aRefusedTakeOffLeavesTheDragonOnTheGroundAndIsOrderedAgain() {
        step(3)
        #expect(world.raised == ["TakeOff", "TakeOff", "TakeOff"])
        #expect(flight.phase(of: Self.dragon) == .grounded)
        #expect(world.held.isEmpty, "its packages and mover keep it")
        flight.handle(Names.takingOff, from: Self.dragon)
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        #expect(world.held == [Self.dragon])
    }

    /// Another dragon's take-off, such as one the player rides, starts no free flight.
    @Test func aTakeOffNobodyOrderedStartsNoFlight() {
        world.candidates[0].fight = .ground
        step()
        flight.handle(Names.takingOff, from: Self.dragon)
        #expect(flight.flights.isEmpty)
    }

    @Test func aLandingWantedInTheTakeOffWaitsForTheCruise() {
        step()
        flight.handle(Names.takingOff, from: Self.dragon)
        world.raised = []
        world.candidates[0].fight = .ground
        step(10)
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        #expect(world.raised.isEmpty)
        flight.handle(Names.cruising, from: Self.dragon)
        #expect(flight.phase(of: Self.dragon) == .cruising)
    }

    @Test func aHoverEndsWhenTheGraphCruises() {
        var hovering = DragonFlightState(feet: SIMD3(0, 0, 700), yaw: 0, phase: .hovering)
        for _ in 0 ..< 2 {
            let step = DragonFlightRules.step(
                (hovering, .ground(nil)), settings: .standard, deltaTime: 1.0 / 30,
                heights: DragonFlightHeights(ground: { _ in 0 }), rootTravel: .zero
            )
            #expect(step.events == [.stopHover])
            hovering = step.state
        }
        #expect(hovering.phase == .hovering)
        #expect(DragonFlightRules.enterCruiseState(hovering).phase == .cruising)
    }

    @Test func aPerchedDragonSitsUntilItsTakeOffClipStarts() {
        world.perches = [Self.tower]
        var seated = DragonFlightState(feet: Self.tower.feet, yaw: 1, phase: .perched)
        seated.perch = Self.tower
        let step = DragonFlightRules.step(
            (seated, .circle(center: .zero, radius: 4000)), settings: .standard,
            deltaTime: 1.0 / 30, heights: DragonFlightHeights(ground: { _ in 0 }),
            rootTravel: .zero
        )
        #expect(step.events == [.takeOff])
        #expect(step.state.phase == .perched)
        flight.flights[Self.dragon] = step.state
        flight.handle(Names.takingOff, from: Self.dragon)
        #expect(flight.phase(of: Self.dragon) == .takingOff)
        #expect(flight.flights[Self.dragon]?.perch == nil)
    }
}
