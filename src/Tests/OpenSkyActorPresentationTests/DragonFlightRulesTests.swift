// The flight rules: take-off, the circle, the hover, the landing with its approach, the
// forced landings, and the perch.

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct DragonFlightRulesTests {
    /// `DragonRace` has a flight radius of 400.
    private static let settings: DragonFlightSettings = {
        var settings = DragonFlightSettings.standard
        settings.flightRadius = 400
        return settings
    }()

    private static let step: Float = 1.0 / 30

    /// Steps `seconds` toward `goal`, gathering every event.
    private static func fly(
        _ state: DragonFlightState, toward goal: DragonFlightGoal, seconds: Float,
        ground: @escaping DragonGroundHeight = { _ in 0 }
    ) -> (state: DragonFlightState, events: [DragonFlightEvent]) {
        var state = state
        var events: [DragonFlightEvent] = []
        for _ in 0 ..< Int(seconds / step) {
            let result = DragonFlightRules.step(
                (state, goal), settings: settings, deltaTime: step, ground: ground
            )
            state = result.state
            events += result.events
            // The graph's perch state answers a perch landing with `FlightPerching`.
            if state.awaitsPerchState {
                let seated = DragonFlightRules.enterPerchState(state)
                state = seated.state
                events += seated.events
            }
        }
        return (state, events)
    }

    private static func cruising(at feet: SIMD3<Float>, yaw: Float = 0) -> DragonFlightState {
        var state = DragonFlightState(feet: feet, yaw: yaw, phase: .cruising)
        state.speed = settings.cruiseSpeed
        return state
    }

    @Test func takeOffClimbsAndEndsInCruising() {
        let ground = DragonFlightState(feet: SIMD3(0, 0, 0), yaw: 0)
        let goal = DragonFlightGoal.circle(center: SIMD3(0, 0, 0), radius: 4000)
        let first = Self.fly(ground, toward: goal, seconds: Self.step)
        #expect(first.events == [.takeOff])
        #expect(first.state.phase == .takingOff)
        let flown = Self.fly(
            first.state, toward: goal, seconds: Self.settings.takeOffSeconds + 0.5
        )
        #expect(flown.state.phase == .cruising)
        #expect(flown.state.feet.z > 1000)
        #expect(!flown.events.contains(.landed))
    }

    @Test func cruisingCirclesTheCentre() {
        let start = Self.cruising(at: SIMD3(4000, 0, 1500), yaw: .pi / 2)
        let goal = DragonFlightGoal.circle(center: SIMD3(0, 0, 0), radius: 4000)
        var state = start
        for _ in 0 ..< 20 {
            state = Self.fly(state, toward: goal, seconds: 1).state
            let distance = simd_length(SIMD2(state.feet.x, state.feet.y))
            #expect(distance > 2500 && distance < 5500)
        }
        #expect(state.phase == .cruising)
    }

    @Test func aHoverTurnsTowardThePointItFaces() {
        let start = Self.cruising(at: SIMD3(0, 0, 1500))
        let goal = DragonFlightGoal.hover(facing: SIMD3(0, 1_000_000, 0))
        let flown = Self.fly(start, toward: goal, seconds: 6)
        #expect(flown.events.first == .startHover)
        #expect(flown.state.phase == .hovering)
        #expect(abs(flown.state.yaw - .pi / 2) < 0.05)
        #expect(flown.state.speed < 1)
    }

    @Test func aLandingApproachesThenTouchesDownOnItsPoint() {
        let point = SIMD3<Float>(6000, 0, 0)
        let flown = Self.fly(
            Self.cruising(at: SIMD3(0, 0, 1500)),
            toward: .ground(point),
            seconds: 30
        )
        #expect(flown.events.first == .beginLanding)
        guard
            let approach = flown.events.firstIndex(of: .beginApproach),
            let landed = flown.events.firstIndex(of: .landed)
        else {
            Issue.record("no approach or touchdown: \(flown.events)")
            return
        }
        #expect(approach < landed)
        #expect(flown.state.phase == .grounded)
        #expect(simd_distance(flown.state.feet, point) <= DragonFlightRules.arrivalDistance * 2)
    }

    @Test func aHoverStopsBeforeItsLanding() {
        let hovering = DragonFlightState(feet: SIMD3(0, 0, 700), yaw: 0, phase: .hovering)
        let step = DragonFlightRules.step(
            (hovering, .ground(nil)), settings: Self.settings, deltaTime: Self.step,
            ground: { _ in 0 }
        )
        #expect(step.events == [.stopHover])
        #expect(step.state.phase == .cruising)
        let next = Self.fly(step.state, toward: .ground(nil), seconds: Self.step)
        #expect(next.events.first == .beginLanding)
    }

    @Test func onlyALandingBeforeItsFlyStopCanBeCalledOff() {
        let far = SIMD3<Float>(50000, 0, 0)
        let landing = Self.fly(
            Self.cruising(at: SIMD3(0, 0, 1500)),
            toward: .ground(far),
            seconds: 1
        )
        #expect(landing.state.phase == .cruising && !landing.state.isApproaching)
        #expect(landing.state.landingPoint == far)
        let circle = DragonFlightGoal.circle(center: SIMD3(0, 0, 0), radius: 4000)
        let called = Self.fly(landing.state, toward: circle, seconds: Self.step)
        #expect(called.events == [.cancelLanding])
        #expect(called.state.phase == .cruising && called.state.landingPoint == nil)

        var stopped = landing.state
        stopped.phase = .landing
        stopped.isApproaching = true
        let kept = Self.fly(stopped, toward: circle, seconds: Self.step)
        #expect(kept.state.phase == .landing)
    }

    /// The tower touchdown has no travel and no approach clip, so the approach is vertical:
    /// the path ends 2,048 units straight above the perch, as at Helgen.
    @Test func aTouchdownWithNoTravelApproachesFromStraightAbove() {
        let tower = DragonLandingClip(event: "FlyStopPerchTower", seconds: 1.333)
        #expect(tower.approachPoint(to: SIMD3(16643, -81299, 9143), yaw: 1)
            == SIMD3(16643, -81299, 11191))
        #expect(tower.flatSpeed == 0)
    }

    /// The path ends where the landing clip starts: the perch minus the clip's travel,
    /// turned to the perch heading. The fly stop runs there, not at the perch.
    @Test func theLandingPathEndsWhereTheLandingClipStarts() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(8000, 0, 800), yaw: .pi / 2)
        let clip = DragonLandingClip(
            event: "FlyStopPerch",
            travel: SIMD3(0, 100, -2000),
            seconds: 4
        )
        #expect(clip.approachPoint(to: perch.feet, yaw: perch.yaw) == SIMD3(8000, -100, 2800))
        #expect(clip.flatSpeed == 25)
        var state = Self.cruising(at: SIMD3(0, 0, 2800))
        state.landingClip = clip
        var stop: DragonFlightState?
        for _ in 0 ..< 600 where stop == nil {
            let result = DragonFlightRules.step(
                (state, .perch(perch)), settings: Self.settings, deltaTime: Self.step,
                ground: { _ in 0 }
            )
            state = result.state
            if result.events.contains(.beginApproach) {
                stop = state
            }
        }
        guard let stop else {
            Issue.record("no fly stop")
            return
        }
        #expect(stop.phase == .landing && stop.isApproaching)
        // The steering is open loop: the curve's end hands over, near the approach point.
        #expect(simd_distance(stop.feet, SIMD3(8000, -100, 2800)) <= Self.settings
            .flightRadius)
        // The yaw 0 dragon still has a quarter turn left, clockwise in game headings.
        #expect(abs(stop.tweenEntryDirection - 0.75) < 0.1)
    }

    /// After the fly stop the dragon moves straight to the perch at the speed it has,
    /// and turns evenly to the perch heading, with no jump at the end.
    @Test func afterTheFlyStopTheDragonMovesEvenlyOntoThePerch() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(0, 0, 0), yaw: 1)
        var state = Self.cruising(at: SIMD3(0, 0, 2000))
        state.landingClip = DragonLandingClip(
            event: "FlyStopPerchTower", travel: SIMD3(0, 0, -2000), seconds: 4
        )
        var yaws: [Float] = []
        var heights: [Float] = []
        for _ in 0 ..< 300 where state.phase != .perched {
            state = DragonFlightRules.step(
                (state, .perch(perch)), settings: Self.settings, deltaTime: Self.step,
                ground: { _ in -5000 }
            ).state
            if state.awaitsPerchState {
                state = DragonFlightRules.enterPerchState(state).state
            }
            if state.phase == .landing {
                yaws.append(state.yaw)
                heights.append(state.feet.z)
            }
        }
        #expect(state.phase == .perched && state.feet == perch.feet && state.yaw == 1)
        #expect(yaws.count > 20)
        let turns = zip(yaws, yaws.dropFirst()).map { $1 - $0 }
        // One way round, in even small steps: the shortest arc to the perch's heading.
        let way = turns.first.map { $0 < 0 ? Float(-1) : 1 } ?? 1
        #expect(turns.allSatisfy { $0 * way >= 0 && abs($0) < 0.06 })
        let drops = zip(heights, heights.dropFirst()).map { $0 - $1 }
        let fastest = Self.settings.cruiseSpeed * Self.step * 1.01
        #expect(drops.allSatisfy { $0 > 0 && $0 <= fastest })
        #expect(1 - (yaws.last ?? 0) < 0.06)
    }

    @Test func aFlightNeverSinksBelowTheGround() {
        let hill: DragonGroundHeight = { _ in 900 }
        let low = Self.cruising(at: SIMD3(0, 0, 0))
        let goal = DragonFlightGoal.circle(center: SIMD3(0, 0, 0), radius: 4000)
        let flown = Self.fly(low, toward: goal, seconds: 1, ground: hill)
        #expect(flown.state.feet.z >= 900)
    }

    @Test func aFlightWritesItsGraphInputs() {
        var state = Self.cruising(at: SIMD3(0, 0, 1500))
        state.verticalSpeed = 200
        let inputs = Dictionary(
            uniqueKeysWithValues: DragonFlightGraphNames.inputs(state, settings: Self.settings)
                .map { ($0.name, $0.value) }
        )
        #expect(inputs[DragonFlightGraphNames.targetSpeed] == .real(Self.settings.runSpeed))
        #expect(inputs[DragonFlightGraphNames.isOnGround] == .bool(false))
        #expect(inputs[DragonFlightGraphNames.tweenPosition] == .quad(SIMD4(state.feet, 0)))
        #expect(inputs[DragonFlightGraphNames.tweenSpeed] == nil)
        #expect(inputs[DragonFlightGraphNames.hasTweenSpeed] == .bool(false))
        // The unit vector of the velocity: speed along the yaw, 200 up.
        let direction = SIMD3(cos(state.yaw) * state.speed, sin(state.yaw) * state.speed, 200)
        let unit = direction / simd_length(direction)
        #expect(inputs[DragonFlightGraphNames.movementDirection] == .quad(SIMD4(unit, 0)))
        #expect(inputs["MoveDirZ"] == nil)
        var stopped = state
        stopped.isApproaching = true
        stopped.landingPoint = SIMD3(100, 0, 0)
        stopped.landingClip = DragonLandingClip(event: "x", travel: SIMD3(0, 80, 0), seconds: 2)
        stopped.tweenEntryDirection = 0.25
        let landing = Dictionary(
            uniqueKeysWithValues: DragonFlightGraphNames.inputs(stopped, settings: Self.settings)
                .map { ($0.name, $0.value) }
        )
        #expect(landing[DragonFlightGraphNames.tweenPosition] == .quad(SIMD4(100, 0, 0, 0)))
        #expect(landing[DragonFlightGraphNames.tweenSpeed] == .real(40))
        #expect(landing[DragonFlightGraphNames.hasTweenSpeed] == .bool(true))
        #expect(landing[DragonFlightGraphNames.tweenEntryDirection] == .real(0.25))
        #expect(inputs[DragonFlightGraphNames.distanceToGoal]
            == .real(DragonFlightGraphNames.noGoalDistance))
        #expect(DragonFlightGraphNames.event(for: .beginApproach) == "FlyStopDefault")
        #expect(DragonFlightGraphNames.event(for: .takeOff) == "TakeOff")
        #expect(DragonFlightGraphNames.event(for: .beginLanding) == nil)
    }
}

extension DragonFlightRulesTests {
    @Test func aLandingRequestStartsTheApproachAtOnce() {
        let start = Self.cruising(at: SIMD3(0, 0, 1500))
        let step = Self.fly(start, toward: .ground(nil, .crash), seconds: Self.step)
        #expect(step.events == [.beginLanding, .beginApproach])
        #expect(step.state.landingRequest == .crash && step.state.isApproaching)
        #expect(step.state.phase == .landing)
        let down = Self.fly(step.state, toward: .ground(nil, .crash), seconds: 30)
        #expect(down.state.phase == .grounded)
        #expect(down.state.landingRequest == .none)
    }

    @Test func aDragonLandsOnItsPerchAndTakesOffWhenTheGoalChanges() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(3000, 0, 800), yaw: 1)
        var start = Self.cruising(at: SIMD3(0, 0, 1500))
        // Only a perch's own landing clip ends in the graph's perch state.
        start.landingClip = DragonLandingClip(
            event: "FlyStopPerchTower", travel: SIMD3(0, 0, -700), seconds: 2
        )
        let sat = Self.fly(start, toward: .perch(perch), seconds: 60)
        #expect(sat.state.phase == .perched)
        #expect(sat.events.contains(.beginApproach) && sat.events.last == .perched)
        #expect(sat.state.feet == perch.feet && sat.state.yaw == perch.yaw)
        #expect(sat.state.phase.isFlying, "a perch has no navmesh")
        let held = Self.fly(sat.state, toward: .perch(perch), seconds: 2)
        #expect(held.state.phase == .perched && held.events.isEmpty)
        let away = Self.fly(sat.state, toward: .circle(center: .zero, radius: 4000), seconds: 1)
        #expect(away.events.first == .takeOff)
        #expect(away.state.phase == .takingOff && away.state.perch == nil)
    }

    @Test func aPerchFacingTheTargetWithinReachIsChosen() {
        let target = SIMD3<Float>(0, 0, 0)
        let facing = DragonPerch(reference: .generated(1), feet: SIMD3(3000, 0, 0), yaw: .pi)
        let away = DragonPerch(reference: .generated(2), feet: SIMD3(1000, 0, 0), yaw: 0)
        let far = DragonPerch(reference: .generated(3), feet: SIMD3(9000, 0, 0), yaw: .pi)
        let chosen = DragonPerchRules.choose(
            [facing, away, far], target: target, settings: Self.settings
        )
        #expect(chosen == facing)
        #expect(DragonPerchRules.choose([away, far], target: target, settings: Self.settings)
            == nil)
        #expect(DragonPerchRules.nearest([facing, away], to: target, settings: Self.settings)
            == away)
    }
}

/// A landing path keeps one radius above the stored maximum heights around it.
extension DragonFlightRulesTests {
    private static func highestFeet(maxHeight: DragonGroundHeight?) -> Float {
        var state = Self.cruising(at: SIMD3(0, 0, 1500))
        var highest = state.feet.z
        let heights = DragonFlightHeights(ground: { _ in 0 }, maxHeight: maxHeight)
        for _ in 0 ..< Int(12 / Self.step) {
            state = DragonFlightRules.step(
                (state, .ground(SIMD3(6000, 0, 0))), settings: Self.settings,
                deltaTime: Self.step, heights: heights
            ).state
            highest = max(highest, state.feet.z)
        }
        return highest
    }

    @Test func aLandingPathClimbsOverAStoredRoof() {
        let roof: DragonGroundHeight = { point in (1500 ... 4500).contains(point.x) ? 4000 : nil }
        #expect(Self.highestFeet(maxHeight: roof) > Self.highestFeet(maxHeight: nil) + 500)
    }
}

extension DragonFlightRulesTests {
    /// The perch lies inside the dragon's turning circle. The landing curve flies away from
    /// it first, so the dragon lands instead of circling it.
    @Test func aDragonCloseToItsPerchStillLandsOnIt() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(2000, 0, 900), yaw: .pi)
        var start = Self.cruising(at: SIMD3(1160, -560, 1000), yaw: .pi / 2)
        start.landingClip = DragonLandingClip(
            event: "FlyStopPerchTower", travel: SIMD3(0, 0, -700), seconds: 2
        )
        let flown = Self.fly(start, toward: .perch(perch), seconds: 30)
        #expect(flown.events.contains(.beginApproach))
        #expect(flown.state.phase == .perched)
    }

    /// Without the graph's perch state the dragon waits on the perch, and takes off when
    /// its goal leaves the perch.
    @Test func aDragonWaitsOnItsPerchForTheGraphAndLeavesWhenTheGoalChanges() {
        let perch = DragonPerch(reference: .generated(9), feet: SIMD3(3000, 0, 800), yaw: 1)
        var state = Self.cruising(at: SIMD3(0, 0, 1500))
        state.landingClip = DragonLandingClip(
            event: "FlyStopPerchTower", travel: SIMD3(0, 0, -700), seconds: 2
        )
        for _ in 0 ..< 1800 where !state.awaitsPerchState {
            state = DragonFlightRules.step(
                (state, .perch(perch)), settings: Self.settings, deltaTime: Self.step,
                ground: { _ in 0 }
            ).state
        }
        #expect(state.awaitsPerchState)
        let held = DragonFlightRules.step(
            (state, .perch(perch)), settings: Self.settings, deltaTime: Self.step,
            ground: { _ in 0 }
        )
        #expect(held.state.feet == perch.feet && held.state.yaw == perch.yaw)
        let left = DragonFlightRules.step(
            (held.state, .circle(center: .zero, radius: 3000)), settings: Self.settings,
            deltaTime: Self.step, ground: { _ in 0 }
        )
        #expect(left.events.contains(.takeOff))
        #expect(!left.state.awaitsPerchState && left.state.perch == nil)
    }
}
