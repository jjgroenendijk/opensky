// Graph names the locomotion bridge binds to, from the census of this install
// (docs/skyrim/formats/hkx-behavior.md), never memory, and the status of those bindings. An
// unresolved name is reported, not dropped.

import Foundation
import OpenSkyBehavior
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated public enum LocomotionGraphNames: Sendable {
    // MARK: - Variables (`0_master.hkx` unless noted)

    /// Current gait speed, units per second. Real.
    public static let speed = "Speed"
    /// The damped copy `mt_behavior.hkx` blends its locomotion tree against.
    static let speedSampled = "SpeedSampled"
    /// Movement direction relative to facing, radians. Real.
    public static let direction = "Direction"
    /// Yaw change over the step, radians. Real.
    public static let turnDelta = "TurnDelta"
    /// Walk and run gait speeds the graph's own blends scale against.
    public static let speedWalk = "SpeedWalk"
    public static let speedRun = "SpeedRun"
    /// Sprinting and sneaking, as bools.
    public static let isSprinting = "IsSprinting"
    public static let isSneaking = "IsSneaking"
    /// The int32 spelling of sneak that both `0_master.hkx` and
    /// `mt_behavior.hkx` declare beside the bool.
    public static let isInSneak = "iIsInSneak"
    /// True while off the ground. Bool. The graph sets it, and the landing idles ask for it.
    public static let inJumpState = "bInJumpState"
    /// Which perspective the instance runs as: a bool both vanilla `0_master.hkx` files
    /// declare. Not in `variables`: it is seeded once and differs between the two graphs.
    public static let isFirstPerson = "IsFirstPerson"
    /// The int and float spellings both files also declare. The first-person
    /// `1hm_behavior.hkx` reaches its weapon idle only through `i1stPerson == 1`.
    public static let firstPersonInt = "i1stPerson"
    public static let firstPersonReal = "fIsFirstPerson"
    /// The graph's own output, true while a paired machine such as a kill move's victim
    /// half runs. The clip then places the player, so a fall or a landing is not news.
    public static let isSynced = "bIsSynced"
    /// 1 from the start of movement, 0 from its stop. Int32.
    public static let syncIdleLocomotion = ActorGraphNames.syncIdleLocomotion

    /// Every variable the bridge writes, in write order.
    /// Which kind of actor runs the graph, as bool and int, for the player graph.
    public static let isPlayer = "IsPlayer"
    public static let isPlayerInt = "iIsPlayer"
    public static let isNPC = "IsNPC"
    /// Seconds in this step. Real; the graph's expressions integrate with it.
    public static let timeDelta = "TimeDelta"
    /// The vertical speed of the last step in the air, written just before a landing. Real.
    public static let velocityZ = ActorGraphNames.velocityZ

    public static let variables = [
        speed, direction, turnDelta,
        isSprinting, isSneaking, isInSneak,
        speedWalk, speedRun, isPlayer, isPlayerInt, isNPC, timeDelta, velocityZ,
        syncIdleLocomotion
    ]

    /// The perspective variables, which differ between the two graphs.
    public static let perspectiveVariables = [isFirstPerson, firstPersonInt, firstPersonReal]

    // MARK: - Events

    public static let moveStart = "moveStart"
    public static let moveStop = "moveStop"
    public static let sprintStart = "SprintStart"
    public static let sprintStop = "SprintStop"
    static let sneakStart = "SneakStart"
    static let sneakStop = "SneakStop"
    /// Takeoff on the spot, a fall, and a hard landing. The idle records pick between these and
    /// their directional forms.
    static let jumpStart = ActorGraphNames.jumpStart
    static let jumpFall = ActorGraphNames.jumpFall
    static let jumpLand = ActorGraphNames.jumpLand
    /// The graph's own event when the landing clip ends and it stands again.
    static let jumpLandEnd = "JumpLandEnd"
    static let swimStart = ActorGraphNames.swimStart
    static let swimStop = ActorGraphNames.swimStop

    /// The events the bridge raises in a session with no idle records.
    static let events = [
        moveStart, moveStop, sprintStart, sprintStop, sneakStart, sneakStop,
        jumpStart, jumpFall, jumpLand, swimStart, swimStop
    ]
}

/// What the bridge did, for the locomotion readout and for
/// the tests. Value type, snapshot-per-read, like the other readout bridges.
nonisolated public struct LocomotionStatus: Equatable, Sendable {
    /// Whether a behavior graph is attached at all.
    public var graphAvailable = false
    /// Whether the first-person graph is attached beside it.
    public var firstPersonGraphAvailable = false
    public var gait: LocomotionGait = .walk
    public var lastPlan: LocomotionStepPlan = .still
    /// Capsule bottom after the last planned step.
    public var feetPosition = SIMD3<Float>()
    public var verticalVelocity: Float = 0
    /// The last step's horizontal travel per second, world units.
    public var horizontalVelocity = SIMD2<Float>()
    /// Walk yaw of the last step, counter-clockwise from +X.
    public var yaw: Float = 0
    public var isGrounded = true
    /// Water surface height where the capsule stands, when it is over water.
    public var waterSurfaceHeight: Float?
    /// Graph updates this bridge has driven.
    var graphUpdates = 0
    /// Names written and raised successfully, and the ones the graph declares
    /// no home for. Sorted for a stable readout.
    public var boundVariables: [String] = []
    public var missingVariables: [String] = []
    public var raisedEvents: [String] = []
    public var missingEvents: [String] = []
    /// Names the graph reported back on the most recent update, newest last.
    public var recentGraphEvents: [String] = []
    /// The same four tallies for the first-person graph, kept apart so a first-person
    /// miss stays visible.
    var firstPersonGraphUpdates = 0
    public var firstPersonBoundVariables: [String] = []
    public var firstPersonMissingVariables: [String] = []
    public var firstPersonRaisedEvents: [String] = []
    public var firstPersonMissingEvents: [String] = []
    var firstPersonRecentGraphEvents: [String] = []

    /// Where each motion source has carried the capsule so far, world units.
    /// Two running totals rather than one, because "the graph drove the
    /// character" and "the configured gait drove it" are the two answers the
    /// movement-authority rule allows and a readout that summed them could not
    /// tell them apart.
    var rootMotionDistance: Float = 0
    var configuredSpeedDistance: Float = 0

    /// How many recent graph events are kept for the readout.
    static let recentEventLimit = 12

    public init(graphAvailable: Bool = false, firstPersonGraphAvailable: Bool = false) {
        self.graphAvailable = graphAvailable
        self.firstPersonGraphAvailable = firstPersonGraphAvailable
    }

    var isSwimming: Bool {
        lastPlan.isSwimming
    }

    var motionSource: LocomotionMotionSource {
        lastPlan.motionSource
    }

    public mutating func update(
        gait: LocomotionGait,
        plan: LocomotionStepPlan,
        state: LocomotionStepState,
        waterSurface: Float?
    ) {
        self.gait = gait
        lastPlan = plan
        feetPosition = state.feetPosition
        verticalVelocity = state.verticalVelocity
        horizontalVelocity = state.dt > 0 ? plan.horizontalDisplacement / state.dt : .zero
        yaw = state.yaw
        isGrounded = state.isGrounded
        waterSurfaceHeight = waterSurface
        recordMotion(plan: plan)
    }

    /// Adds the step's travel to its source's total.
    private mutating func recordMotion(plan: LocomotionStepPlan) {
        let travelled = simd_length(plan.horizontalDisplacement)
        switch plan.motionSource {
        case .rootMotion: rootMotionDistance += travelled
        case .configuredSpeed: configuredSpeedDistance += travelled
        case .idle: break
        }
    }

    mutating func noteGraphUpdate(events: [BehaviorEvent]) {
        graphUpdates += 1
        guard !events.isEmpty else { return }
        recentGraphEvents += events.map { $0.name ?? "event \($0.id)" }
        if recentGraphEvents.count > Self.recentEventLimit {
            recentGraphEvents.removeFirst(recentGraphEvents.count - Self.recentEventLimit)
        }
    }

    public mutating func noteVariableWritten(_ name: String) {
        Self.insert(name, into: &boundVariables)
    }

    public mutating func noteVariableMissing(_ name: String) {
        Self.insert(name, into: &missingVariables)
    }

    public mutating func noteEventRaised(_ name: String) {
        Self.insert(name, into: &raisedEvents)
    }

    public mutating func noteEventMissing(_ name: String) {
        Self.insert(name, into: &missingEvents)
    }

    mutating func noteFirstPersonGraphUpdate(events: [BehaviorEvent]) {
        firstPersonGraphUpdates += 1
        guard !events.isEmpty else { return }
        firstPersonRecentGraphEvents += events.map { $0.name ?? "event \($0.id)" }
        let overflow = firstPersonRecentGraphEvents.count - Self.recentEventLimit
        if overflow > 0 {
            firstPersonRecentGraphEvents.removeFirst(overflow)
        }
    }

    public mutating func noteFirstPersonVariableWritten(_ name: String) {
        Self.insert(name, into: &firstPersonBoundVariables)
    }

    public mutating func noteFirstPersonVariableMissing(_ name: String) {
        Self.insert(name, into: &firstPersonMissingVariables)
    }

    public mutating func noteFirstPersonEventRaised(_ name: String) {
        Self.insert(name, into: &firstPersonRaisedEvents)
    }

    public mutating func noteFirstPersonEventMissing(_ name: String) {
        Self.insert(name, into: &firstPersonMissingEvents)
    }

    private static func insert(_ name: String, into names: inout [String]) {
        guard let index = names.firstIndex(where: { $0 >= name }) else {
            names.append(name)
            return
        }
        guard names[index] != name else { return }
        names.insert(name, at: index)
    }
}
