// The rules of a dragon's flight: the take-off, the circle around a centre, the hover,
// and the landing. Pure; `DragonFlightCoordinator` and the player's mount drive are the
// shells. See docs/skyrim/world/dragon-flight.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// Where a dragon wants to be.
nonisolated public enum DragonFlightGoal: Equatable, Sendable {
    /// On the ground: at the point, or ahead of where it flies when nil.
    case ground(SIMD3<Float>?, DragonLandingRequest = .none)
    case circle(center: SIMD3<Float>, radius: Float)
    /// Still in the air, turned toward the point.
    case hover(facing: SIMD3<Float>)
    case perch(DragonPerch)

    public var isAirborne: Bool {
        if case .ground = self {
            return false
        }
        return true
    }

    var perch: DragonPerch? {
        if case let .perch(perch) = self {
            return perch
        }
        return nil
    }

    public var perchReference: ReferenceKey? {
        perch?.reference
    }
}

/// The flight numbers. Speeds and turns are the vanilla dragon movement types, and the
/// take-off time is the clip length of `mttakeoff45`; the rest are OpenSky's.
nonisolated public struct DragonFlightSettings: Equatable, Sendable {
    /// Units per second: `Dragon_Flying_MT` forward walk.
    public var cruiseSpeed: Float = 2000
    /// Radians per second: `Dragon_Flying_MT` rotate in place.
    public var turnRate: Float = .pi / 2
    /// Radians per second: `Dragon_Hovering_MT` rotate in place.
    public var hoverTurnRate: Float = .pi / 4
    /// Height above the ground under the dragon while it circles.
    var cruiseHeight: Float = 1500
    var hoverHeight: Float = 700
    /// Units per second, up or down.
    var climbRate: Float = 500
    public var takeOffSeconds: Float = 5
    /// The slowest a dragon moves to its landing point after the fly stop.
    public var landingSpeed: Float = 300
    /// The race's flight radius times the actor's scale. A curve starts with a lead
    /// point two radii ahead, and a path's goal stays one radius above the ground.
    public var flightRadius: Float = 0
    /// Per second: the share of the turn still wanted that the body makes, at full speed.
    var orientationGain: Float = 9
    /// `fAIMarkerDestinationRadius`: this close to the end of its path a dragon has arrived.
    public var arrivalRadius: Float = 25
    /// `fCombatLandingSearchDistance`: how far from its target a dragon looks for a perch.
    public var perchSearchDistance: Float = 6000
    /// `fCombatPerchMaxTargetAngle`, in radians: how far off a perch's facing the target may be.
    public var perchMaxTargetAngle: Float = 75 * .pi / 180

    public static let standard = Self()

    public init() {}

    public static let flyingType = "Dragon_Flying_MT"
    public static let hoveringType = "Dragon_Hovering_MT"

    /// The vanilla numbers, with the load order's dragon movement types and perch settings.
    public static func resolve(
        movementTypes: MovementTypeStore, settings store: GameSettingStore
    ) -> Self {
        var settings = Self.standard
        if let distance = store.number("fCombatLandingSearchDistance") {
            settings.perchSearchDistance = distance
        }
        if let degrees = store.number("fCombatPerchMaxTargetAngle") {
            settings.perchMaxTargetAngle = degrees * .pi / 180
        }
        if let radius = store.number("fAIMarkerDestinationRadius") {
            settings.arrivalRadius = radius
        }
        // A movement type without a turn rate turns at `fFlyingActorDefaultTurningSpeed`.
        let defaultTurn = store.number("fFlyingActorDefaultTurningSpeed") ?? settings.turnRate
        settings.turnRate = defaultTurn
        if let flying = movementTypes.type(editorID: flyingType)?.speeds {
            settings.cruiseSpeed = flying.forwardWalk
            settings.turnRate = flying.rotateInPlaceWalk > 0 ? flying
                .rotateInPlaceWalk : defaultTurn
        }
        if let hovering = movementTypes.type(editorID: hoveringType)?.speeds {
            settings.hoverTurnRate =
                hovering.rotateInPlaceWalk > 0 ? hovering.rotateInPlaceWalk : defaultTurn
        }
        return settings
    }

    /// Speed gained or lost per second.
    var acceleration: Float {
        cruiseSpeed / 2
    }
}

nonisolated public struct DragonFlightState: Equatable, Sendable {
    struct TweenStart: Equatable, Sendable {
        let yaw: Float
        let distance: Float
    }

    public var phase: DragonFlightPhase
    public var feet: SIMD3<Float>
    /// Walk yaw, counter-clockwise from +X.
    public var yaw: Float
    /// Horizontal speed, units per second.
    public var speed: Float = 0
    public var verticalSpeed: Float = 0
    /// The climb angle change of the last step, radians.
    public var pitchDelta: Float = 0
    public var phaseSeconds: Float = 0
    public var landingPoint: SIMD3<Float>?
    /// The walk yaw the landing ends at: the perch's, or the way the dragon came.
    public var landingYaw: Float?
    /// The clip the landing idle tree picked. The path ends where this clip must start.
    public var landingClip: DragonLandingClip?
    /// The curve it follows while it cruises.
    public var path: DragonFlightPath?
    /// The fly stop ran: the dragon moves to its landing point and cannot turn back.
    public var isApproaching = false
    /// The yaw and the distance to the landing point when the fly stop ran.
    var tweenStart: TweenStart?
    /// `TweenEntryDirection`: the heading still to turn at the fly stop, as a share of
    /// a full turn, 0 to 1.
    public var tweenEntryDirection: Float = 0
    public var landingRequest = DragonLandingRequest.none
    /// The take-off idle tree picked a clip with no flat travel, so it climbs in place.
    public var takesOffVertically = false
    /// The perch it lands on or sits on.
    public var perch: DragonPerch?
    /// The last ground height known, for where the ground has no height.
    var lastGround: Float?

    public init(feet: SIMD3<Float>, yaw: Float, phase: DragonFlightPhase = .grounded) {
        self.feet = feet
        self.yaw = yaw
        self.phase = phase
    }

    /// The climb angle, radians; positive climbs.
    public var pitch: Float {
        atan2(verticalSpeed, max(speed, 1))
    }

    /// Units per second along the flight direction.
    public var airSpeed: Float {
        simd_length(SIMD2(speed, verticalSpeed))
    }

    /// The unit vector of the current velocity: `speed` along the yaw and `verticalSpeed` up.
    /// Zero at rest.
    public var movementDirection: SIMD3<Float> {
        let velocity = SIMD3(cos(yaw) * speed, sin(yaw) * speed, verticalSpeed)
        let length = simd_length(velocity)
        return length > 0.001 ? velocity / length : .zero
    }

    /// While the dragon flies a landing or hover path, which is when the game writes
    /// `HasTweenSpeed`.
    public var followsTweenPath: Bool {
        isApproaching || path != nil && (phase == .landing || phase == .hovering)
    }
}

/// What a step asks of the dragon's graph.
nonisolated public enum DragonFlightEvent: Equatable, Sendable {
    case takeOff
    case startHover
    case stopHover
    case beginLanding
    case cancelLanding
    /// The fly stop: the landing path is flown, so the landing clip starts.
    case beginApproach
    case landed
    /// Sat down on its perch.
    case perched
}

nonisolated public struct DragonFlightStep: Equatable, Sendable {
    public var state: DragonFlightState
    public var events: [DragonFlightEvent]
}

nonisolated public enum DragonFlightRules {
    /// A dragon this close to its landing point, in units, has arrived.
    public static let arrivalDistance: Float = 8
    /// The dragon steers at the curve point this many seconds of flight ahead, so a
    /// body that drifts off the curve comes back to it.
    static let lookAheadSeconds: Float = 0.25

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
        deltaTime: Float, heights: DragonFlightHeights
    ) -> DragonFlightStep {
        let (state, goal) = now
        guard deltaTime.isFinite, deltaTime > 0 else {
            return DragonFlightStep(state: state, events: [])
        }
        var flight = Flight(
            state: state, settings: settings, deltaTime: deltaTime, ground: heights.ground,
            maxHeight: heights.maxHeight
        )
        flight.state.phaseSeconds += deltaTime
        let pitch = state.pitch
        flight.advance(toward: goal)
        flight.state.pitchDelta = flight.state.phase.isFlying ? flight.state.pitch - pitch : 0
        return DragonFlightStep(state: flight.state, events: flight.events)
    }

    /// How far apart, in radians round the circle, the points of a circle path are.
    static let circleStep: Float = .pi / 4
    /// How many points of a circle one curve takes.
    static let circlePoints = 2

    /// The next points of a circle flown counter-clockwise, from where the dragon is.
    static func circleWaypoints(
        from heading: (position: SIMD2<Float>, yaw: Float),
        around circle: (center: SIMD2<Float>, radius: Float), height: Float
    ) -> [SIMD3<Float>] {
        let (position, yaw) = heading
        let (center, radius) = circle
        let offset = position - center
        let angle = simd_length(offset) > 1 ? atan2(offset.y, offset.x) : yaw
        return (1 ... circlePoints).map { index in
            let turned = angle + Float(index) * circleStep
            let flat = center + SIMD2(cos(turned), sin(turned)) * max(radius, 0)
            return SIMD3(flat.x, flat.y, height)
        }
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
        switch goal {
        case .ground, .perch: approach(goal)
        case .hover:
            cancelLanding()
            enter(.hovering, raising: .startHover)
        case let .circle(center, radius):
            cancelLanding()
            if state.path?.isUsedUp != false {
                let height = max(groundHeight(at: position), center.z) + settings.cruiseHeight
                state.path = curve(through: DragonFlightRules.circleWaypoints(
                    from: (position, state.yaw), around: (SIMD2(center.x, center.y), radius),
                    height: height
                ))
            }
            follow()
        }
    }

    private mutating func hover(_ goal: DragonFlightGoal) {
        switch goal {
        case .ground, .perch, .circle: enterCruise(raising: .stopHover)
        case let .hover(facing):
            let wanted = atan2(facing.y - state.feet.y, facing.x - state.feet.x)
            state.yaw = DragonFlightRules.turn(
                from: state.yaw, toward: wanted, limit: settings.hoverTurnRate * deltaTime
            )
            let height = groundHeight(at: position) + settings.hoverHeight
            move(heading: state.yaw, speed: 0, height: height)
        }
    }

    // MARK: - The landing path

    private var forward: SIMD3<Float> {
        let climb = state.airSpeed > 1 ? state.pitch : 0
        return SIMD3(cos(state.yaw) * cos(climb), sin(state.yaw) * cos(climb), sin(climb))
    }

    private func curve(through waypoints: [SIMD3<Float>]) -> DragonFlightPath {
        DragonFlightPath(
            from: state.feet, forward: forward, lead: 2 * settings.flightRadius,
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
        case .circle, .hover: point.z = groundHeight(at: SIMD2(point.x, point.y))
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
        if state.path?.end != target {
            state.path = curve(through: [target])
        }
        if state.path?.isUsedUp == false {
            follow()
        } else {
            close(on: target)
        }
        if simd_distance(state.feet, target) <= settings.arrivalRadius {
            flyStop()
        }
    }

    /// Follows the curve: the body turns toward a point ahead on it and moves along
    /// its own facing, so the curve steers the dragon and never places it.
    private mutating func follow() {
        guard var path = state.path else { return }
        var air = state.airSpeed
        var climb = air > 1 ? state.pitch : 0
        let change = settings.acceleration * deltaTime
        air = min(max(settings.cruiseSpeed, air - change), air + change)
        path.travelled += air * deltaTime
        let lead = max(2 * settings.flightRadius, air * DragonFlightRules.lookAheadSeconds)
        let aim = raisedAboveMaxHeights(path.point(at: path.travelled + lead)) - state.feet
        let wanted = simd_length(aim) > 1
            ? simd_normalize(aim) : path.direction(at: path.travelled) ?? forward
        let share = min(air / max(settings.cruiseSpeed, 1), 1)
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

/// The last part of a landing: the straight run-in, the fly stop, and the touchdown.
nonisolated extension Flight {
    /// The body lags the curve it steers along, so the curve can end before the body
    /// reaches the approach point. It then flies the rest in a straight line.
    mutating func close(on target: SIMD3<Float>) {
        let offset = target - state.feet
        let left = simd_length(offset)
        guard left > 0.001 else { return }
        let air = max(state.airSpeed, settings.landingSpeed)
        let velocity = offset / left * min(air, left / max(deltaTime, 0.0001))
        state.feet += velocity * deltaTime
        state.speed = simd_length(SIMD2(velocity.x, velocity.y))
        state.verticalSpeed = velocity.z
        if state.speed > 1 {
            state.yaw = atan2(velocity.y, velocity.x)
        }
    }

    mutating func flyStop() {
        guard let point = state.landingPoint else { return enterCruise(raising: nil) }
        let wanted = state.landingYaw ?? state.yaw
        state.path = nil
        state.isApproaching = true
        state.tweenStart = .init(yaw: state.yaw, distance: simd_distance(state.feet, point))
        // The game counts headings clockwise, so the turn left over has the other sign.
        let turn = (state.yaw - wanted).truncatingRemainder(dividingBy: 2 * .pi)
        state.tweenEntryDirection = (turn < 0 ? turn + 2 * .pi : turn) / (2 * .pi)
        enter(.landing, raising: .beginApproach)
    }

    /// After the fly stop: straight to the landing point at the speed it has, turning
    /// to the landing heading on the way.
    mutating func land(_: DragonFlightGoal) {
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
            guard state.landingClip?.endsOnPerch == false else {
                return enter(.perched, raising: .perched)
            }
            state.perch = nil
            return enter(.grounded, raising: .landed)
        }
        state.feet = SIMD3(target.x, target.y, groundHeight(at: SIMD2(target.x, target.y)))
        enter(.grounded, raising: .landed)
    }
}
