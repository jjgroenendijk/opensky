// The dragon graph names flight raises, reads, and writes. Read from
// `dragonbehavior.hkx` and the dragon clips on the install (docs/skyrim/world/dragon-flight.md).

import Foundation
public import OpenSkyBehavior
import simd

nonisolated public enum DragonFlightGraphNames {
    /// Moves the graph from the ground into the take-off clip, which ends in cruising.
    public static let takeOff = "TakeOff"
    /// Moves the graph from the ground straight into cruising, with no clip.
    public static let cruiseStart = "FlyStartCruise"
    /// Moves the cruising graph into the approach clip; it then touches down by itself.
    public static let land = "FlyStopDefault"
    public static let hoverStart = "HoverStart"
    public static let hoverStop = "HoverStop"
    /// The idle action whose tree picks the landing event: a perch by its furniture,
    /// then the hasty, crash, and injured landings (`FlyStopRootDragon`).
    public static let landingAction = "ActionFlyStop"
    /// The take-off actions: from a hover, and from anything else.
    public static let hoverStopAction = "ActionHoverStop"
    public static let takeOffAction = "ActionFlyStart"
    public static let hastyLanding = "FlyStopHasty"
    public static let crashLanding = "FlyStopCrash"

    /// Moves the flying graph into the breath's inhale clip.
    public static let breathStart = "shoutStart"
    /// Moves the inhale into the exhale, whose `Voice_SpellFire_Event` casts the breath.
    public static let breathRelease = "shoutRelease"
    public static let breathFire = "Voice_SpellFire_Event"

    /// Wing beats of the landing approach clips, close over the ground.
    public static let landingEffect = "FlightLandingEffect"
    /// On the crash approach clips, before the crash.
    public static let crashLandLoadEffect = "FlightCrashLandLoadEffect"
    /// The feet touch the ground in a vertical or short crash landing.
    public static let forcefulLandStart = "FlightForcefulLandStart"
    /// The body touches the ground in a long crash landing.
    public static let crashLandStart = "FlightCrashLandStart"
    /// The take-off clip started (phase 1).
    public static let takingOff = "FlightTakeOff"
    /// The take-off clip ended: the dragon cruises (phase 2).
    public static let cruising = "FlightCruising"
    /// The touchdown ended: the dragon is on the ground (phase 0).
    public static let landed = "FlightLanded"
    /// A perch state starts: the dragon sits (phase 5).
    public static let perching = "FlightPerching"
    /// The clip events of a grab; the node's name follows a dot after the two joint events
    /// (docs/skyrim/world/dragon-grab.md#the-events).
    public static let actionEntryEnd = "FlightActionEntryEnd"
    public static let actionGrab = "FlightActionGrab"
    public static let actionRelease = "FlightActionRelease"

    /// The long crash slide ends.
    public static let crashLandEnd = "FlightCrashLandEnd"

    /// The clip events the engine reacts to; `openskycli gaps` counts them as done.
    public static let observedEvents = [
        landingEffect, crashLandLoadEffect, forcefulLandStart, crashLandStart, crashLandEnd,
        perching, takingOff, cruising, landed, actionEntryEnd, actionGrab, actionRelease
    ]

    public static let targetSpeed = "TargetSpeed"
    public static let pitchDelta = "PitchDelta"
    /// The unit vector of the current velocity, written in flight only. The graph works out
    /// `MoveDirZ` from it; the engine never writes that.
    public static let movementDirection = "MovementDirection"
    public static let distanceToGoal = "DistToGoal"
    /// Bound to `BSTweenerModifier.targetPosition`, a world position.
    public static let tweenPosition = "TweenPosition"
    /// Bound to `BSTweenerModifier.targetRotation`, a world rotation.
    public static let tweenRotation = "TweenRotation"
    /// The heading still to turn when the fly stop runs, as a share of a full turn.
    public static let tweenEntryDirection = "TweenEntryDirection"
    /// Landing plans blended at `tweenEntryDirection` are cached per this share of a turn.
    static let tweenEntryDirectionStep: Float = 1.0 / 64

    /// `value` rounded to a cached step, so a dragon asks for few landing plans.
    public static func tweenEntryDirectionKey(_ value: Float) -> Float {
        (value / tweenEntryDirectionStep).rounded() * tweenEntryDirectionStep
    }

    /// The flat speed of the landing clip the landing path was built for.
    public static let tweenSpeed = "TweenSpeed"
    /// True only while the movement controller follows a landing, hover, or grab path.
    public static let hasTweenSpeed = "HasTweenSpeed"
    public static let isOnGround = "IsOnGround"
    /// True in the part of a clip that a tweener bends onto its place; the graph sets it.
    public static let isTweening = "bTweenUpdate"

    /// The rider's graph: how far the mount's climb tilts the rider's aim, radians.
    public static let riderPitchOffset = "PitchOffset"

    /// Every variable flight writes, the rider's included.
    public static let variables = [
        targetSpeed, pitchDelta, movementDirection, distanceToGoal, tweenPosition, tweenRotation,
        tweenEntryDirection, tweenSpeed, hasTweenSpeed, isOnGround, riderPitchOffset
    ]

    /// `DistToGoal` with no landing point: farther than any test in the graph.
    public static let noGoalDistance: Float = 100_000

    /// The graph event for one step event.
    public static func event(for flight: DragonFlightEvent) -> String? {
        switch flight {
        case .takeOff: takeOff
        case .startHover: hoverStart
        case .stopHover: hoverStop
        case .beginApproach: land
        case .beginLanding, .cancelLanding, .landed, .perched, .beginGrab: nil
        }
    }

    /// The landing event when no idle tree picks one.
    public static func landingEvent(for request: DragonLandingRequest) -> String {
        switch request {
        case .none: land
        case .hasty: hastyLanding
        case .crash: crashLanding
        }
    }

    /// The variables one flight step writes, in write order. A target speed is the
    /// gait's speed in the air and 0 on the ground.
    public static func inputs(
        _ state: DragonFlightState, settings: DragonFlightSettings
    ) -> [(name: String, value: BehaviorVariableValue)] {
        // The tween target is the landing point once the fly stop ran; before that it
        // is the dragon itself, so the tweener moves nothing.
        let lands = state.isApproaching
        let place = state.phase == .acting ? state.grabPlace : nil
        let goal = place?.point ?? (lands ? state.landingPoint : nil) ?? state.feet
        let goalYaw = place?.yaw ?? (lands ? state.landingYaw : nil) ?? state.yaw
        let distance = state.path?.remaining
            ?? state.landingPoint.map { simd_distance($0, state.feet) } ?? noGoalDistance
        let target: Float = switch state.phase {
        case .hovering where state.grabClipSpeed != nil: settings.gaitSpeed
        case .grounded, .hovering, .perched: 0
        case .takingOff, .cruising, .acting: settings.gaitSpeed
        case .landing: settings.landingSpeed
        }
        let heading = Float.pi / 2 - goalYaw
        let rotation = ActorGraphCore.worldRotation(placementRotationZ: heading)
        let tweens = state.followsTweenPath
        var inputs: [(name: String, value: BehaviorVariableValue)] = [
            (targetSpeed, .real(target)),
            (pitchDelta, .real(state.pitchDelta)),
            (tweenPosition, .quad(SIMD4(goal, 0))),
            (tweenRotation, .quad(rotation.vector)),
            (tweenEntryDirection, .real(state.tweenEntryDirection)),
            (hasTweenSpeed, .bool(tweens)),
            (isOnGround, .bool(state.phase == .grounded || state.phase == .perched))
        ]
        if state.phase != .acting {
            inputs.append((distanceToGoal, .real(distance)))
        }
        if tweens {
            let speed = state.grabClipSpeed ?? state.landingClip?.flatSpeed ?? 0
            inputs.append((tweenSpeed, .real(speed)))
        }
        if state.phase != .grounded, state.phase != .perched {
            inputs.append((movementDirection, .quad(SIMD4(state.movementDirection, 0))))
        }
        return inputs
    }
}
