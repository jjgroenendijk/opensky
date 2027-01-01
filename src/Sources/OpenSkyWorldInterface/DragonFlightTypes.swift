// The values of a dragon's flight: its goal, settings, state, and the events a step
// sends (docs/skyrim/world/dragon-flight.md).

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// Where a dragon wants to be.
nonisolated public enum DragonFlightGoal: Equatable, Sendable {
    /// On the ground: at the point, or ahead of where it flies when nil.
    case ground(SIMD3<Float>?, DragonLandingRequest = .none)
    case circle(center: SIMD3<Float>, radius: Float)
    /// To a Sky Marker and on past it, reached within `radius`.
    case marker(SIMD3<Float>, radius: Float)
    /// Still in the air, turned toward the point: at `height`, or a set height above the
    /// ground when nil.
    case hover(facing: SIMD3<Float>, height: Float? = nil)
    case perch(DragonPerch)
    /// To the start of a grab's approach clip; straight on while there is no path.
    case grab(DragonGrabPlan?)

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
    /// Units per second: `Dragon_Flying_MT` forward walk, the speed without a graph.
    public var cruiseSpeed: Float = 2000
    /// Units per second: `Dragon_Flying_MT` forward run, the `TargetSpeed` in a fight and
    /// the top speed of the steering share.
    public var runSpeed: Float = 7400
    /// The dragon flies a package path at walk speed.
    public var isWalkGait = false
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
        // A movement type without a turn rate turns at `fFlyingActorDefaultTurningSpeed`.
        let defaultTurn = store.number("fFlyingActorDefaultTurningSpeed") ?? settings.turnRate
        settings.turnRate = defaultTurn
        if let flying = movementTypes.type(editorID: flyingType)?.speeds {
            settings.cruiseSpeed = flying.forwardWalk
            settings.runSpeed = flying.forwardRun
            settings.turnRate = flying.rotateInPlaceWalk > 0 ? flying
                .rotateInPlaceWalk : defaultTurn
        }
        if let hovering = movementTypes.type(editorID: hoveringType)?.speeds {
            settings.hoverTurnRate =
                hovering.rotateInPlaceWalk > 0 ? hovering.rotateInPlaceWalk : defaultTurn
        }
        return settings
    }

    /// The speed of the dragon's gait: a path is planned for it, and it is the `TargetSpeed`.
    public var gaitSpeed: Float {
        isWalkGait ? cruiseSpeed : runSpeed
    }

    /// Speed gained or lost per second.
    var acceleration: Float {
        cruiseSpeed / 2
    }
}

/// How a dragon in the air moves now, in units a second, and the curve it follows.
nonisolated public struct DragonFlightMotion: Equatable, Sendable {
    public let velocity: SIMD3<Float>
    public let path: DragonFlightPath?
    /// How fast it can turn, in radians a second.
    public var turnSpeed: Float = 0

    public init(velocity: SIMD3<Float>, path: DragonFlightPath?) {
        self.velocity = velocity
        self.path = path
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
    /// The points of a circle or a landing path after those of the current curve.
    public internal(set) var waypoints: [SIMD3<Float>] = []
    /// The approach point or the Sky Marker the path was built for.
    var pathTarget: SIMD3<Float>?
    /// The last step reached the Sky Marker of its goal.
    public internal(set) var hasReachedMarker = false
    /// The last step flew the last point of a circle.
    public internal(set) var hasFlownLap = false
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
    /// The flat speed of the approach clip while the dragon flies to the start of a grab.
    public internal(set) var grabClipSpeed: Float?
    /// Where the tweener bends the clips of a grab to.
    public var grabPlace: DragonGrabPlace?
    /// The perch it lands on or sits on.
    public var perch: DragonPerch?
    /// A perch landing clip brought it onto the perch; it sits once its graph enters a
    /// perch state (docs/skyrim/world/dragon-flight.md#the-flight-path).
    public var awaitsPerchState = false
    /// The last ground height known, for where the ground has no height.
    public internal(set) var lastGround: Float?

    public init(feet: SIMD3<Float>, yaw: Float, phase: DragonFlightPhase = .grounded) {
        self.feet = feet
        self.yaw = yaw
        self.phase = phase
    }

    /// Another circle: the next step plans it from where the dragon is.
    public mutating func startNewPath() {
        path = nil
        waypoints = []
        pathTarget = nil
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

    public var motion: DragonFlightMotion {
        DragonFlightMotion(velocity: movementDirection * airSpeed, path: path)
    }

    /// While the dragon flies a landing, hover, or grab path, which is when the game writes
    /// `HasTweenSpeed`.
    public var followsTweenPath: Bool {
        isApproaching || path != nil
            && (phase == .landing || phase == .hovering || phase == .cruising
                && grabClipSpeed != nil)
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
    /// The path of a grab is flown, so its approach clip starts.
    case beginGrab
}

nonisolated public struct DragonFlightStep: Equatable, Sendable {
    public var state: DragonFlightState
    public var events: [DragonFlightEvent]
}
