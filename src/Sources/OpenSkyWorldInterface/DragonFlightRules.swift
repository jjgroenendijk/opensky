// The rules of a dragon's flight: the take-off, the circle around a centre, the hover,
// and the landing. Pure; `DragonFlightCoordinator` and the player's mount drive are the
// shells. See docs/skyrim/world/dragon-flight.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import simd

nonisolated public enum DragonFlightRules {
    /// A dragon this close to its landing point, in units, has arrived.
    public static let arrivalDistance: Float = 8
    /// How far above or below a Sky Marker a dragon reaches it
    /// (docs/skyrim/world/dragon-package-flight.md#patrol).
    static let markerHeightTolerance: Float = 180

    public static func step(
        _ now: (state: DragonFlightState, goal: DragonFlightGoal),
        settings: DragonFlightSettings,
        deltaTime: Float, ground: @escaping DragonGroundHeight
    ) -> DragonFlightStep {
        step(
            now,
            settings: settings,
            deltaTime: deltaTime,
            heights: DragonFlightHeights(ground: ground)
        )
    }

    public static func step(
        _ now: (state: DragonFlightState, goal: DragonFlightGoal),
        settings: DragonFlightSettings,
        deltaTime: Float, heights: DragonFlightHeights, rootTravel: GraphRootTravel? = nil
    ) -> DragonFlightStep {
        let (state, goal) = now
        guard deltaTime.isFinite, deltaTime > 0 else {
            return DragonFlightStep(state: state, events: [])
        }
        var flight = Flight(
            state: state, settings: settings, deltaTime: deltaTime, ground: heights.ground,
            maxHeight: heights.maxHeight, rootTravel: rootTravel
        )
        flight.state.phaseSeconds += deltaTime
        flight.state.hasReachedMarker = false
        flight.state.hasFlownLap = false
        let pitch = state.pitch
        flight.advance(toward: goal)
        flight.state.pitchDelta = flight.state.phase.isFlying ? flight.state.pitch - pitch : 0
        return DragonFlightStep(state: flight.state, events: flight.events)
    }

    /// The graph entered a perch state (`FlightPerching`): a dragon that a perch landing
    /// brought onto its perch now sits (phase 5). Any other dragon is left as it is.
    public static func enterPerchState(_ state: DragonFlightState) -> DragonFlightStep {
        guard state.phase == .landing, let perch = state.perch else {
            return DragonFlightStep(state: state, events: [])
        }
        var seated = state
        seated.feet = perch.feet
        seated.yaw = perch.yaw
        seated.speed = 0
        seated.verticalSpeed = 0
        seated.landingPoint = nil
        seated.landingYaw = nil
        seated.tweenStart = nil
        seated.isApproaching = false
        seated.awaitsPerchState = false
        seated.phase = .perched
        seated.phaseSeconds = 0
        return DragonFlightStep(state: seated, events: [.perched])
    }

    /// The graph's take-off clip started (`FlightTakeOff`), on the ground or on a perch.
    public static func enterTakeOffState(_ state: DragonFlightState) -> DragonFlightState {
        guard state.phase == .grounded || state.phase == .perched else { return state }
        var leaving = state
        leaving.phase = .takingOff
        leaving.phaseSeconds = 0
        leaving.perch = nil
        leaving.takesOffVertically = false
        return leaving
    }

    /// The graph's take-off clip, hover stop, or flight sequence ended (`FlightCruising`):
    /// the dragon cruises.
    public static func enterCruiseState(_ state: DragonFlightState) -> DragonFlightState {
        guard [.takingOff, .hovering, .acting].contains(state.phase) else { return state }
        var cruising = state
        cruising.phase = .cruising
        cruising.phaseSeconds = 0
        cruising.path = nil
        cruising.takesOffVertically = false
        cruising.grabPlace = nil
        return cruising
    }

    /// The turn from `yaw` to `wanted` as a share of a full turn, 0 to 1. The game counts
    /// headings clockwise, so it has the other sign.
    public static func entryDirection(from yaw: Float, to wanted: Float) -> Float {
        let turn = (yaw - wanted).truncatingRemainder(dividingBy: 2 * .pi)
        return (turn < 0 ? turn + 2 * .pi : turn) / (2 * .pi)
    }

    /// The turn from `yaw` toward `target`, at most `limit` either way.
    static func turn(from yaw: Float, toward target: Float, limit: Float) -> Float {
        let wanted = remainder(target - yaw, 2 * Float.pi)
        return remainder(yaw + min(max(wanted, -limit), limit), 2 * Float.pi)
    }
}

/// One step's working state.
nonisolated private struct Flight {
    var state: DragonFlightState
    let settings: DragonFlightSettings
    let deltaTime: Float
    let ground: DragonGroundHeight
    let maxHeight: DragonGroundHeight?
    /// The graph's root travel since the last step; nil when the dragon runs no graph.
    let rootTravel: GraphRootTravel?
    var events: [DragonFlightEvent] = []

    /// A landing path stays one radius above the stored maximum heights around it
    /// (docs/skyrim/world/dragon-landing.md#path-to-the-approach-point).
    func raisedAboveMaxHeights(_ point: SIMD3<Float>) -> SIMD3<Float> {
        guard let maxHeight, state.landingPoint != nil else { return point }
        let clearance = DragonLandingClearance(radius: settings.flightRadius, maxHeight: maxHeight)
        var raised = point
        raised.z = max(point.z, clearance.highest(around: point) + clearance.radius)
        return raised
    }

    mutating func groundHeight(at point: SIMD2<Float>) -> Float {
        if let height = ground(point) {
            state.lastGround = height
            return height
        }
        return state.landingPoint?.z ?? state.lastGround ?? state.feet.z
    }

    var position: SIMD2<Float> {
        SIMD2(state.feet.x, state.feet.y)
    }

    mutating func advance(toward goal: DragonFlightGoal) {
        switch state.phase {
        case .grounded:
            guard goal.isAirborne else { return }
            state.lastGround = groundHeight(at: position)
            enter(.takingOff, raising: .takeOff)
            state.verticalSpeed = 0
        case .takingOff: takeOff(goal)
        case .cruising: cruise(goal)
        case .hovering: hover(goal)
        case .landing: land(goal)
        case .perched: sit(goal)
        // Only the clips move the dragon, and only their last event ends the phase.
        case .acting: rootTravel.map { ride($0) }
        }
    }

    mutating func enter(_ phase: DragonFlightPhase, raising event: DragonFlightEvent?) {
        state.phase = phase
        state.phaseSeconds = 0
        state.takesOffVertically = false
        if let event {
            events.append(event)
        }
    }

    private mutating func takeOff(_ goal: DragonFlightGoal) {
        // The take-off clip moves the dragon; its graph's `FlightCruising` ends the phase, also
        // when a landing is wanted by now.
        if let rootTravel {
            return ride(rootTravel)
        }
        guard goal.isAirborne else { return enterCruise(raising: nil) }
        let share = min(state.phaseSeconds / max(settings.takeOffSeconds, 0.01), 1)
        // A dragon that starts high in the air does not sink to the cruise height.
        let height = max(groundHeight(at: position) + settings.cruiseHeight, state.feet.z)
        let forward = state.takesOffVertically ? 0 : settings.cruiseSpeed * share * share
        move(heading: state.yaw, speed: forward, height: height)
        guard state.phaseSeconds >= settings.takeOffSeconds else { return }
        if case .hover = goal {
            enter(.hovering, raising: .startHover)
        } else {
            enterCruise(raising: nil)
        }
    }

    private mutating func enterCruise(raising event: DragonFlightEvent?) {
        state.path = nil
        enter(.cruising, raising: event)
    }

    private mutating func cruise(_ goal: DragonFlightGoal) {
        leaveGrabPath(for: goal)
        switch goal {
        case .ground, .perch: approach(goal)
        case .hover:
            cancelLanding()
            enter(.hovering, raising: .startHover)
        case let .circle(center, radius):
            cancelLanding()
            circle(center, radius: radius)
        case let .marker(point, radius):
            cancelLanding()
            fly(to: point, radius: radius)
        case let .grab(plan):
            cancelLanding()
            flyToGrab(plan)
        }
    }

    private mutating func hover(_ goal: DragonFlightGoal) {
        leaveGrabPath(for: goal)
        switch goal {
        // A hover is not ended for a grab (docs/skyrim/world/dragon-grab.md#the-approach).
        case let .grab(plan): flyToGrab(plan)
        case .ground, .perch, .circle, .marker:
            // The graph's `FlightCruising` ends the hover.
            guard let rootTravel else { return enterCruise(raising: .stopHover) }
            events.append(.stopHover)
            ride(rootTravel)
        case let .hover(facing, wantedHeight):
            let wanted = atan2(facing.y - state.feet.y, facing.x - state.feet.x)
            state.yaw = DragonFlightRules.turn(
                from: state.yaw, toward: wanted, limit: settings.hoverTurnRate * deltaTime
            )
            let height = wantedHeight ?? groundHeight(at: position) + settings.hoverHeight
            move(heading: state.yaw, speed: 0, height: height)
        }
    }

    // MARK: - The landing path

    private var forward: SIMD3<Float> {
        let climb = state.airSpeed > 1 ? state.pitch : 0
        return SIMD3(cos(state.yaw) * cos(climb), sin(state.yaw) * cos(climb), sin(climb))
    }

    /// A curve holds at most 8 points: the dragon, the lead point, and 6 more.
    static let curveWaypoints = DragonFlightPath.maximumPoints - 2

    func curve(through waypoints: [SIMD3<Float>]) -> DragonFlightPath {
        DragonFlightPath(
            from: state.feet, forward: forward,
            lead: 2 * DragonFlightWaypoints.radius(settings.flightRadius),
            through: waypoints
        )
    }

    /// The landing still wanted: on the ground, or on the same perch.
    private func keepsLanding(_ goal: DragonFlightGoal) -> Bool {
        guard let perch = state.perch else { return goal.perch == nil && !goal.isAirborne }
        return goal.perch?.reference == perch.reference
    }

    private mutating func cancelLanding() {
        guard state.landingPoint != nil else { return }
        state.landingPoint = nil
        state.landingYaw = nil
        state.landingRequest = .none
        state.perch = nil
        state.path = nil
        state.waypoints = []
        state.pathTarget = nil
        events.append(.cancelLanding)
    }

    private mutating func planLanding(_ goal: DragonFlightGoal) {
        let ahead = position + SIMD2(cos(state.yaw), sin(state.yaw)) * state.speed * 1.5
        var point = SIMD3(ahead.x, ahead.y, 0)
        var yaw: Float?
        state.landingRequest = .none
        state.perch = goal.perch
        switch goal {
        case let .ground(wanted, request):
            point = wanted ?? point
            point.z = groundHeight(at: SIMD2(point.x, point.y))
            state.landingRequest = request
        case let .perch(perch):
            point = perch.feet
            yaw = perch.yaw
        case .circle, .marker, .hover, .grab: point.z = groundHeight(at: SIMD2(point.x, point.y))
        }
        let flat = SIMD2(point.x, point.y) - position
        state.landingPoint = point
        state.landingYaw = yaw ?? (simd_length(flat) > 1 ? atan2(flat.y, flat.x) : state.yaw)
        state.path = nil
        events.append(.beginLanding)
    }

    /// Where the landing path ends: where the landing clip must start. It stays one
    /// flight radius above the ground.
    private mutating func approachPoint() -> SIMD3<Float>? {
        guard let point = state.landingPoint, let yaw = state.landingYaw else { return nil }
        var start = state.landingClip?.approachPoint(to: point, yaw: yaw) ?? point
        let floor = groundHeight(at: SIMD2(start.x, start.y)) + settings.flightRadius
        start.z = max(start.z, state.perch == nil ? floor : start.z)
        return start
    }

    /// Flies the landing path, and runs the fly stop where it ends.
    private mutating func approach(_ goal: DragonFlightGoal) {
        if state.landingPoint != nil, !keepsLanding(goal) {
            cancelLanding()
        }
        if state.landingPoint == nil {
            planLanding(goal)
        }
        guard state.landingRequest == .none, let target = approachPoint() else {
            return flyStop()
        }
        if state.pathTarget != target {
            state.pathTarget = target
            planPath(through: [target], speed: settings.cruiseSpeed)
        }
        guard takesNextCurve() else { return flyStop() }
        follow()
    }

    /// A path past its goals: steps of two radii to each and one step past the last,
    /// each raised above the ground and the stored heights (docs/skyrim/world/dragon-landing.md).
    mutating func planPath(through goals: [SIMD3<Float>], speed: Float) {
        state.path = nil
        let radius = DragonFlightWaypoints.radius(settings.flightRadius)
        let curve = DragonLandingCurve(
            radius: radius, turnRate: settings.turnRate,
            speed: max(state.airSpeed, speed)
        )
        let start = DragonLandingCurve.Start(feet: state.feet, yaw: state.yaw, pitch: state.pitch)
        state.waypoints = curve.path(from: start, through: goals) { point in
            var raised = raisedAboveMaxHeights(point)
            if let floor = ground(SIMD2(point.x, point.y)) {
                raised.z = max(raised.z, floor + radius)
            }
            return raised
        }
    }

    /// Follows the curve: the body turns toward a point ahead on it and moves along
    /// its own facing, so the curve steers the dragon and never places it. Without a curve it
    /// flies straight on.
    private mutating func follow() {
        var path = state.path
        var air = state.airSpeed
        var climb = air > 1 ? state.pitch : 0
        if let synced = rootTravel?.syncedSpeed {
            air = synced
        } else {
            let change = settings.acceleration * deltaTime
            air = min(max(settings.cruiseSpeed, air - change), air + change)
        }
        path?.travelled += air * deltaTime
        // The game steers only at the point 2r ahead (docs/skyrim/world/dragon-flight.md).
        let lead = 2 * DragonFlightWaypoints.radius(settings.flightRadius)
        let wanted = path.map { path in
            let aim = raisedAboveMaxHeights(path.point(at: path.travelled + lead)) - state.feet
            return simd_length(aim) > 1
                ? simd_normalize(aim) : path.direction(at: path.travelled) ?? forward
        } ?? forward
        let share = min(air / max(settings.runSpeed, 1), 1)
        let gain = min(settings.orientationGain * deltaTime * share, 1)
        let limit = settings.turnRate * deltaTime
        let turn = remainder(atan2(wanted.y, wanted.x) - state.yaw, 2 * Float.pi) * gain
        state.yaw = remainder(state.yaw + min(max(turn, -limit), limit), 2 * Float.pi)
        let rise = (asin(min(max(wanted.z, -1), 1)) - climb) * gain
        climb += min(max(rise, -limit), limit)
        state.speed = air * cos(climb)
        state.verticalSpeed = air * sin(climb)
        let next = state.feet + SIMD3(
            cos(state.yaw) * state.speed, sin(state.yaw) * state.speed, state.verticalSpeed
        ) * deltaTime
        let floor = groundHeight(at: SIMD2(next.x, next.y))
        state.feet = SIMD3(next.x, next.y, max(next.z, floor))
        state.path = path
    }

    /// Sits while the goal is this perch; any other goal takes off from it.
    private mutating func sit(_ goal: DragonFlightGoal) {
        if let perch = state.perch, goal.perch?.reference == perch.reference {
            state.feet = perch.feet
            state.yaw = perch.yaw
            state.speed = 0
            state.verticalSpeed = 0
            return
        }
        // The graph's `FlightTakeOff` ends the seat.
        guard rootTravel == nil else { return events.append(.takeOff) }
        state.perch = nil
        state.lastGround = groundHeight(at: position)
        enter(.takingOff, raising: .takeOff)
    }

    /// Eases the speed toward `speed`, moves along `heading`, and climbs or sinks toward
    /// `height`: the take-off and the hover, which follow no curve.
    private mutating func move(heading: Float, speed: Float, height: Float) {
        let change = settings.acceleration * deltaTime
        state.speed = min(max(speed, state.speed - change), state.speed + change)
        let step = SIMD2(cos(heading), sin(heading)) * state.speed * deltaTime
        let rise = min(
            max(height - state.feet.z, -settings.climbRate * deltaTime),
            settings.climbRate * deltaTime
        )
        state.verticalSpeed = rise / deltaTime
        let next = position + step
        let floor = groundHeight(at: next)
        state.feet = SIMD3(next.x, next.y, max(state.feet.z + rise, floor))
    }
}

/// The circle, the way to a Sky Marker, and the curves along a path.
nonisolated extension Flight {
    /// Flies round a centre. A flown lap starts the next one, from where the dragon is then.
    mutating func circle(_ center: SIMD3<Float>, radius: Float) {
        if state.pathTarget != nil {
            state.pathTarget = nil
            state.path = nil
            state.waypoints = []
        }
        if !takesNextCurve() {
            state.hasFlownLap = state.path != nil
            let goals = DragonFlightWaypoints.orbit(
                from: (state.feet, state.yaw), around: center,
                radii: (radius, settings.flightRadius), ground: ground
            )
            // Without a graph the dragon flies at cruise speed.
            let speed = rootTravel?.syncedSpeed == nil ? settings.cruiseSpeed : settings.gaitSpeed
            planPath(through: goals, speed: speed)
            _ = takesNextCurve()
        }
        follow()
    }

    /// Flies to a Sky Marker. The path is planned again at the marker, so a dragon with no
    /// other order steers back to it (docs/skyrim/world/dragon-package-flight.md#patrol).
    mutating func fly(to marker: SIMD3<Float>, radius: Float) {
        var target = marker
        if let maxHeight {
            let clearance = DragonLandingClearance(
                radius: settings.flightRadius, maxHeight: maxHeight
            )
            target.z = max(target.z, clearance.highest(around: marker) + clearance.radius)
        }
        let hasPath = state.pathTarget == target
        state.hasReachedMarker = hasPath
            && (isWithin(radius, of: target) || !takesNextCurve())
        if !hasPath || state.hasReachedMarker {
            state.pathTarget = target
            planPath(through: [target], speed: settings.gaitSpeed)
            _ = takesNextCurve()
        }
        follow()
    }

    mutating func leaveGrabPath(for goal: DragonFlightGoal) {
        if case .grab = goal {
            return
        }
        guard state.grabClipSpeed != nil else { return }
        state.grabClipSpeed = nil
        state.startNewPath()
    }

    /// Flies to the start of the approach clip, which plays where the path ends
    /// (docs/skyrim/world/dragon-grab.md#the-approach).
    mutating func flyToGrab(_ plan: DragonGrabPlan?) {
        guard let plan else {
            state.grabClipSpeed = nil
            state.startNewPath()
            return follow()
        }
        if state.grabClipSpeed == nil || state.pathTarget != plan.start {
            state.pathTarget = plan.start
            state.grabClipSpeed = plan.clipSpeed
            planPath(through: [plan.start], speed: settings.gaitSpeed)
        }
        guard takesNextCurve() else {
            state.grabClipSpeed = nil
            state.startNewPath()
            return enter(.acting, raising: .beginGrab)
        }
        follow()
    }

    private func isWithin(_ radius: Float, of marker: SIMD3<Float>) -> Bool {
        let offset = marker - state.feet
        return simd_length(SIMD2(offset.x, offset.y))
            <= (radius > 0 ? radius : DragonLandingClearance.defaultRadius)
            && abs(offset.z) <= DragonFlightRules.markerHeightTolerance
    }

    /// Takes the next points once the present curve is flown; false when the path is flown. A
    /// curve stops at the path's goal: the point past it is never flown to.
    mutating func takesNextCurve() -> Bool {
        guard state.path?.isUsedUp != false else { return true }
        let left = min(Self.curveWaypoints, state.waypoints.count - 1)
        guard left > 0 else { return false }
        state.path = curve(through: Array(state.waypoints.prefix(left)))
        state.waypoints.removeFirst(left)
        return true
    }
}

/// The last part of a landing: the straight run-in, the fly stop, and the touchdown.
nonisolated extension Flight {
    /// Moves the dragon by its graph's root travel. The ground stops it.
    mutating func ride(_ travel: GraphRootTravel) {
        let next = state.feet + travel.displacement
        let floor = groundHeight(at: SIMD2(next.x, next.y))
        state.feet = SIMD3(next.x, next.y, max(next.z, floor))
        state.yaw = remainder(state.yaw + travel.yawTurn, 2 * Float.pi)
        state.speed = simd_length(SIMD2(travel.displacement.x, travel.displacement.y)) / deltaTime
        state.verticalSpeed = travel.displacement.z / deltaTime
    }

    /// On the perch until the graph seats it; a goal off this perch takes off again.
    mutating func holdForPerchState(_ goal: DragonFlightGoal) {
        if let perch = state.perch, goal.perch?.reference == perch.reference {
            state.feet = perch.feet
            state.yaw = perch.yaw
            return
        }
        state.awaitsPerchState = false
        state.perch = nil
        state.lastGround = groundHeight(at: position)
        enter(.takingOff, raising: .takeOff)
    }

    mutating func flyStop() {
        guard let point = state.landingPoint else { return enterCruise(raising: nil) }
        let wanted = state.landingYaw ?? state.yaw
        state.path = nil
        state.waypoints = []
        state.pathTarget = nil
        state.isApproaching = true
        state.tweenStart = .init(yaw: state.yaw, distance: simd_distance(state.feet, point))
        state.tweenEntryDirection = DragonFlightRules.entryDirection(from: state.yaw, to: wanted)
        enter(.landing, raising: .beginApproach)
    }

    /// After the fly stop: straight to the landing point at the speed it has, turning
    /// to the landing heading on the way.
    mutating func land(_ goal: DragonFlightGoal) {
        if state.awaitsPerchState {
            return holdForPerchState(goal)
        }
        // The approach clip and the tweener carry the dragon; the graph's `FlightLanded`
        // or `FlightPerching` ends the landing.
        if let rootTravel, state.isApproaching {
            return ride(rootTravel)
        }
        guard let target = state.landingPoint else { return enterCruise(raising: .cancelLanding) }
        let offset = target - state.feet
        let left = simd_length(offset)
        let step = max(state.airSpeed, settings.landingSpeed) * deltaTime
        guard left > max(step, DragonFlightRules.arrivalDistance) else { return touchDown(target) }
        let velocity = offset / left * (step / deltaTime)
        state.feet += velocity * deltaTime
        state.speed = simd_length(SIMD2(velocity.x, velocity.y))
        state.verticalSpeed = velocity.z
        guard let start = state.tweenStart, let wanted = state.landingYaw else { return }
        let done = 1 - (left - step) / max(start.distance, 1)
        let turn = remainder(wanted - start.yaw, 2 * Float.pi) * min(max(done, 0), 1)
        state.yaw = remainder(start.yaw + turn, 2 * Float.pi)
    }

    mutating func touchDown(_ target: SIMD3<Float>) {
        state.yaw = state.landingYaw ?? state.yaw
        state.speed = 0
        state.verticalSpeed = 0
        state.landingPoint = nil
        state.landingYaw = nil
        state.tweenStart = nil
        state.isApproaching = false
        state.landingRequest = .none
        if let perch = state.perch {
            state.feet = perch.feet
            state.yaw = perch.yaw
            // Only the graph's perch state seats it; a landing with no clip does not.
            if state.landingClip?.endsOnPerch == true {
                state.awaitsPerchState = true
                return
            }
            state.perch = nil
            return enter(.grounded, raising: .landed)
        }
        state.feet = SIMD3(target.x, target.y, groundHeight(at: SIMD2(target.x, target.y)))
        enter(.grounded, raising: .landed)
    }
}
