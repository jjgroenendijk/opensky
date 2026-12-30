// A dragon with a running graph takes off and lands by its graph's root travel, and the
// graph's phase events end the take-off and the landing.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct DragonFlightGraphMotionTests {
    private static let settings = DragonFlightSettings.standard
    private static let step: Float = 1.0 / 30

    private static func step(
        _ state: DragonFlightState, toward goal: DragonFlightGoal, travel: GraphRootTravel?
    ) -> DragonFlightStep {
        DragonFlightRules.step(
            (state, goal), settings: settings, deltaTime: step,
            heights: DragonFlightHeights(ground: { _ in 0 }),
            rootTravel: travel
        )
    }

    /// The take-off clip climbs 10 units and turns 0.01 a step; no timer ends it.
    @Test func theTakeOffClipMovesTheDragonUntilTheGraphCruises() {
        var state = DragonFlightState(feet: .zero, yaw: 0, phase: .takingOff)
        let goal = DragonFlightGoal.circle(center: .zero, radius: 4000)
        let travel = GraphRootTravel(displacement: SIMD3(3, 0, 10), yawTurn: 0.01)
        for _ in 0 ..< Int((Self.settings.takeOffSeconds + 1) / Self.step) {
            state = Self.step(state, toward: goal, travel: travel).state
        }
        let steps = Float(Int((Self.settings.takeOffSeconds + 1) / Self.step))
        #expect(state.phase == .takingOff)
        #expect(abs(state.feet.z - 10 * steps) < 0.01)
        #expect(abs(state.feet.x - 3 * steps) < 0.01)
        #expect(abs(state.verticalSpeed - 300) < 0.01)
        let cruising = DragonFlightRules.enterCruiseState(state)
        #expect(cruising.phase == .cruising && cruising.path == nil)
    }

    /// After the fly stop, the clip and the tweener carry the dragon; reaching the
    /// landing point does not end the landing, the graph's perch state does.
    @Test func afterTheFlyStopTheGraphCarriesTheDragonOntoThePerch() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(0, 0, 0), yaw: 1)
        var state = DragonFlightState(feet: SIMD3(0, 0, 300), yaw: 0, phase: .landing)
        state.isApproaching = true
        state.perch = perch
        state.landingPoint = perch.feet
        state.landingYaw = perch.yaw
        let travel = GraphRootTravel(displacement: SIMD3(0, 0, -10), yawTurn: 0)
        for _ in 0 ..< 60 {
            state = Self.step(state, toward: .perch(perch), travel: travel).state
        }
        #expect(state.phase == .landing)
        #expect(state.feet == SIMD3(0, 0, 0), "the ground stops the clip")
        let seated = DragonFlightRules.enterPerchState(state)
        #expect(seated.events == [.perched])
        #expect(seated.state.phase == .perched && seated.state.yaw == 1)
    }

    /// The perch state seats only a dragon that lands on a perch.
    @Test func thePerchStateSeatsNoDragonOutsideAPerchLanding() {
        let cruising = DragonFlightState(feet: SIMD3(0, 0, 900), yaw: 0, phase: .cruising)
        #expect(DragonFlightRules.enterPerchState(cruising).events.isEmpty)
        var ground = DragonFlightState(feet: .zero, yaw: 0, phase: .landing)
        ground.isApproaching = true
        #expect(DragonFlightRules.enterPerchState(ground).events.isEmpty)
    }

    /// A perch landing whose clip is not a perch clip, or with no clip, ends on the
    /// ground state: the dragon is not seated.
    @Test func aLandingWithoutAPerchClipDoesNotSeatTheDragon() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(0, 0, 0), yaw: 1)
        var state = DragonFlightState(feet: SIMD3(0, 0, 100), yaw: 0, phase: .landing)
        state.isApproaching = true
        state.perch = perch
        state.landingPoint = perch.feet
        state.landingYaw = perch.yaw
        for _ in 0 ..< 120 where state.phase == .landing {
            state = Self.step(state, toward: .perch(perch), travel: nil).state
        }
        #expect(state.phase == .grounded)
    }

    /// While the graph syncs its speed, the dragon flies its curve at the graph's `Speed`;
    /// the graph is told the run speed as its target.
    @Test func aCruisingDragonFliesAtTheGraphsSyncedSpeed() {
        var state = DragonFlightState(feet: SIMD3(0, 0, 1500), yaw: 0, phase: .cruising)
        state.speed = 2000
        let goal = DragonFlightGoal.circle(center: SIMD3(0, 0, 1500), radius: 4000)
        var travel = GraphRootTravel.zero
        travel.syncedSpeed = 5000
        for _ in 0 ..< 60 {
            state = Self.step(state, toward: goal, travel: travel).state
        }
        let air = (state.speed * state.speed + state.verticalSpeed * state.verticalSpeed)
            .squareRoot()
        #expect(abs(air - 5000) < 1)
        let inputs = DragonFlightGraphNames.inputs(state, settings: Self.settings)
        let target = inputs.first { $0.name == DragonFlightGraphNames.targetSpeed }?.value
        #expect(target?.realValue == Self.settings.runSpeed)
        var package = Self.settings
        package.isWalkGait = true
        let walked = DragonFlightGraphNames.inputs(state, settings: package)
            .first { $0.name == DragonFlightGraphNames.targetSpeed }?.value
        #expect(walked?.realValue == package.cruiseSpeed)
        var sum = GraphRootTravel.zero + travel
        #expect(sum.syncedSpeed == 5000)
        sum = travel + GraphRootTravel.zero
        #expect(sum.syncedSpeed == 5000)
    }
}
