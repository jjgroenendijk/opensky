// The rules of the per-actor behaviour graphs: how often a graph steps at a distance,
// which locomotion events a change of motion raises, and what each step writes.
// Pure; `ActorGraphCoordinator` is the shell. See docs/skyrim/animation/actor-graphs.md.

import Foundation
public import OpenSkyBehavior
import OpenSkyGameData
public import simd

/// How far from the camera an actor's graph steps every frame, at a reduced rate, or
/// not at all. A graph that does not step keeps its last pose. The rates are the shared
/// update bands; past `maximumDistance` a graph stops, where other work keeps its
/// distant band.
nonisolated public struct ActorGraphCutoff: Equatable, Sendable {
    /// Seconds between steps past `fullRateDistance`: 15 steps per second.
    public static let reducedStepInterval = UpdateBand.reduced.interval
    /// Seconds between steps in the outer half of `fullRateDistance`: 30 steps per second.
    public static let nearStepInterval = UpdateBand.near.interval
    public static let standard = ActorGraphCutoff(fullRateDistance: 2048, maximumDistance: 6144)

    public var fullRateDistance: Float
    public var maximumDistance: Float

    public init(fullRateDistance: Float, maximumDistance: Float) {
        self.fullRateDistance = max(0, fullRateDistance)
        self.maximumDistance = max(self.fullRateDistance, maximumDistance)
    }

    /// Seconds between steps of a flyer past `maximumDistance`: its graph moves it, so it
    /// never stops (docs/skyrim/world/dragon-flight.md#far-away).
    public static let farFlyerStepInterval: Float = 0.25

    /// Zero steps every frame. Nil does not step.
    public func stepInterval(atDistance distance: Float, isFlying: Bool = false) -> Float? {
        guard distance <= maximumDistance else {
            return isFlying ? Self.farFlyerStepInterval : nil
        }
        return bands.band(atDistance: distance).interval
    }

    /// The bands up to `maximumDistance`, where a graph stops.
    var bands: UpdateBands {
        UpdateBands(
            nearDistance: fullRateDistance * 0.5,
            reducedDistance: fullRateDistance,
            distantDistance: maximumDistance
        )
    }
}

/// An NPC's measured speed, smoothed, and whether its walk has stalled. A mover blocked
/// in place still asks to walk; its graph is told it stopped, so it does not walk on the spot.
nonisolated public struct ActorGraphGait: Equatable, Sendable {
    /// Seconds over which the measured speed settles, so a frame without a move does
    /// not drop `Speed` to zero.
    public static let smoothingTime: Float = 0.2
    /// Below this many units per second a driven actor is not getting anywhere.
    public static let stallSpeed: Float = 10
    /// How long a driven actor stays below `stallSpeed` before its graph stops.
    static let stallDelay: Float = 0.5
    /// Faster than any gait; a teleport would read as a run otherwise.
    public static let maximumSpeed: Float = 1000

    public private(set) var speed: Float = 0
    public private(set) var stalledFor: Float = 0

    public init() {}

    public var isStalled: Bool {
        stalledFor >= Self.stallDelay
    }

    public mutating func sample(_ measured: Float, seconds: Float, isDriven: Bool) {
        guard seconds > 0 else { return }
        let clamped = measured.isFinite ? min(max(measured, 0), Self.maximumSpeed) : 0
        speed += (clamped - speed) * (1 - exp(-seconds / Self.smoothingTime))
        stalledFor = isDriven && speed < Self.stallSpeed ? stalledFor + seconds : 0
    }

    /// The drive's motion as the graph should hear it.
    public func shown(_ drive: ActorGraphMotion) -> ActorGraphMotion {
        guard isStalled else { return drive }
        var motion = drive
        motion.isMoving = false
        motion.isSprinting = false
        return motion
    }
}

/// Graph names an actor's step writes and raises. The human graph declares all of them;
/// a creature graph declares a subset, and a missing name is skipped.
nonisolated public enum ActorGraphNames {
    public static let speed = "Speed"
    public static let direction = "Direction"
    public static let turnDelta = "TurnDelta"
    public static let isSprinting = "IsSprinting"
    public static let isSneaking = "IsSneaking"
    public static let isInSneak = "iIsInSneak"
    public static let isPlayer = "IsPlayer"
    public static let isPlayerInt = "iIsPlayer"
    public static let isNPC = "IsNPC"
    /// The perspective, declared three times in the vanilla graphs. An NPC is always in third
    /// person; with the flags unset, the drawn weapon idle takes the first-person branch.
    public static let isFirstPerson = "IsFirstPerson"
    public static let firstPersonInt = "i1stPerson"
    public static let firstPersonReal = "fIsFirstPerson"
    public static let timeDelta = "TimeDelta"
    /// The actor's weight and worn armour as 0 to 1. It moves the sheathed weapons, and
    /// `mt_behavior.hkx` turns it into the body-weight layer
    /// weights `bodyMorphWeight` and `bodyMorphMuscular` with an expression. Real.
    public static let weaponAdjust = "weapAdj"
    public static let bodyMorphWeight = "bodyMorphWeight"
    public static let bodyMorphMuscular = "bodyMorphMuscular"

    /// 1 from the start of movement, 0 from its stop: the start state of the standing and
    /// moving machines. Int32.
    public static let syncIdleLocomotion = "iSyncIdleLocomotion"
    public static let moveStart = "moveStart"
    public static let moveStop = "moveStop"
    public static let sprintStart = "SprintStart"
    public static let sprintStop = "SprintStop"
    public static let sneakStart = "SneakStart"
    public static let sneakStop = "SneakStop"
    public static let swimStart = "SwimStart"
    public static let swimStop = "SwimStop"
    /// Takeoff on the spot.
    public static let jumpStart = "JumpStandingStart"
    public static let jumpFall = "JumpFall"
    public static let jumpLand = "JumpLand"
    /// The vertical speed of the last step in the air. Written just before a landing. Real.
    public static let velocityZ = "VelocityZ"
    /// 1 after a try to start a sprint, 0 after a try to stop one. Int32.
    public static let syncSprintState = "iSyncSprintState"
    public static let syncTurnState = "iSyncTurnState"
    public static let syncForwardState = "iSyncForwardState"
    public static let syncStrafeState = "iSyncStrafeState"
    /// Holds the blend of the movement directions as it is, and blends back to the live one.
    public static let cyclicFreeze = "CyclicFreeze"
    public static let cyclicCrossBlend = "CyclicCrossBlend"

    /// A horse graph picks its start state from its stance: 0 is
    /// `NonCombatIdleState`, 1 is `CombatIdleState` (docs/skyrim/world/riding.md).
    public static let combatStanceStart = "combatStanceStart"
    public static let combatStanceStop = "combatStanceStop"

    /// The events of the idles `IdleDrunkStart` and `IdleDrunkStop`; `mt_behavior.hkx`
    /// enters and leaves `MT_Drunk` on them.
    public static let drunkStart = "DrunkStart"
    public static let drunkStop = "DrunkStop"
    public static let state = "iState"
    /// The `iState` constants a drunk and a sober actor report.
    public static let drunkState = "iState_NPCDrunk"
}

/// What one actor's graph is fed in one step.
nonisolated public struct ActorGraphStepInput: Equatable, Sendable {
    public var motion: ActorGraphMotion
    /// Horizontal travel since the last step, world units per second.
    public var speed: Float
    /// Yaw change since the last step, radians.
    public var turnDelta: Float
    public var deltaTime: Float
    /// The NPC weight, 0 (thin) to 100 (heavy).
    public var weight: Float = 50
    /// The weapon adjust of the worn armour.
    public var wornWeaponAdjust: Float = 0

    public init(motion: ActorGraphMotion, speed: Float, turnDelta: Float, deltaTime: Float) {
        self.motion = motion
        self.speed = speed
        self.turnDelta = turnDelta
        self.deltaTime = deltaTime
    }
}

nonisolated public enum ActorGraphCore {
    /// The actions a drive change performs, move before sprint before sneak.
    public static func actions(
        from old: ActorGraphMotion, to new: ActorGraphMotion
    ) -> [LocomotionAction] {
        var actions: [LocomotionAction] = []
        if old.isMoving != new.isMoving {
            actions.append(new.isMoving ? .moveStart : .moveStop)
        }
        if old.isSprinting != new.isSprinting {
            actions.append(new.isSprinting ? .sprintStart : .sprintStop)
        }
        if old.isSneaking != new.isSneaking {
            actions.append(.sneak)
        }
        return actions
    }

    public static func stanceEvent(
        from old: ActorGraphMotion, to new: ActorGraphMotion
    ) -> String? {
        guard old.isInCombatStance != new.isInCombatStance else { return nil }
        return new.isInCombatStance
            ? ActorGraphNames.combatStanceStart : ActorGraphNames.combatStanceStop
    }

    /// The variables one step writes, in write order. The graph's speed sampler writes
    /// `SpeedSampled`.
    public static func variables(_ input: ActorGraphStepInput)
        -> [(name: String, value: BehaviorVariableValue)]
    {
        typealias Names = ActorGraphNames
        let speed = input.motion.isMoving ? input.speed : 0
        return [
            (Names.speed, .real(speed)),
            (Names.direction, .real(input.motion.isMoving ? input.motion.direction : 0)),
            (Names.turnDelta, .real(input.turnDelta)),
            (Names.isSprinting, .bool(input.motion.isSprinting)),
            (Names.isSneaking, .bool(input.motion.isSneaking)),
            (Names.isInSneak, .int(input.motion.isSneaking ? 1 : 0)),
            (Names.isPlayer, .bool(false)),
            (Names.isPlayerInt, .int(0)),
            (Names.isNPC, .bool(true)),
            (Names.isFirstPerson, .bool(false)),
            (Names.firstPersonInt, .int(0)),
            (Names.firstPersonReal, .real(0)),
            (Names.timeDelta, .real(input.deltaTime)),
            (
                Names.weaponAdjust,
                .real(weaponAdjust(weight: input.weight, worn: input.wornWeaponAdjust))
            )
        ]
    }

    /// `weapAdj` for an actor weight from 0 (thin) to 100 (heavy) and the sum of its worn
    /// armour (docs/skyrim/animation/weapon-adjust.md).
    public static func weaponAdjust(weight: Float, worn: Float) -> Float {
        let share = weight.isFinite ? weight / 100 * 0.5 : 0.25
        return min(max(share + (worn.isFinite ? worn : 0), 0), 1)
    }

    /// Horizontal speed between two feet positions, or 0 without a time step.
    public static func speed(from old: SIMD3<Float>, to new: SIMD3<Float>, seconds: Float)
        -> Float
    {
        guard seconds > 0 else { return 0 }
        return simd_length(SIMD2(new.x - old.x, new.y - old.y)) / seconds
    }

    /// `TurnDelta`: degrees per second, positive left (docs/skyrim/animation/locomotion-graph.md).
    public static func turnRate(radians: Float, seconds: Float) -> Float {
        seconds > 0 ? radians / seconds * 180 / .pi : 0
    }

    /// The shortest turn from `old` to `new`, in (-pi, pi].
    public static func turnDelta(from old: Float, to new: Float) -> Float {
        let turn = remainder(new - old, 2 * Float.pi)
        return turn == -Float.pi ? Float.pi : turn
    }

    /// The archive path of a race's behaviour graph project. The record names it
    /// relative to `Data\meshes`, such as `Actors\Canine\WolfProject.hkx`.
    public static func projectPath(modelPath: String) -> String {
        "meshes\\" + modelPath.replacingOccurrences(of: "/", with: "\\").lowercased()
    }

    /// A placement's Z rotation turns clockwise seen from above, and Havok's model
    /// forward is +Y, so the model turns by the negated angle.
    public static func worldRotation(placementRotationZ angle: Float) -> simd_quatf {
        simd_quatf(angle: -angle, axis: SIMD3(0, 0, 1))
    }
}
