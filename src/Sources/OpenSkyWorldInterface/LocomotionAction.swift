// The actions a change of movement performs. The idle records under an action pick the graph
// event (docs/skyrim/animation/locomotion-graph.md#how-the-game-drives-the-graph).

/// One movement action, by the editor ID of its `AACT` record.
nonisolated public enum LocomotionAction: String, CaseIterable, Sendable {
    case moveStart = "ActionMoveStart"
    case moveStop = "ActionMoveStop"
    case turnRight = "ActionTurnRight"
    case turnLeft = "ActionTurnLeft"
    case turnStop = "ActionTurnStop"
    case moveForward = "ActionMoveForward"
    case moveBackward = "ActionMoveBackward"
    case moveRight = "ActionMoveRight"
    case moveLeft = "ActionMoveLeft"
    case sprintStart = "ActionSprintStart"
    case sprintStop = "ActionSprintStop"
    /// Both starts and stops the sneak.
    case sneak = "ActionSneak"
    case swimStateChange = "ActionSwimStateChange"
    case waterWalkStart = "ActionWaterwalkStart"
    case jump = "ActionJump"
    case fall = "ActionFall"
    case land = "ActionLand"

    /// The graph variable every try writes, accepted or refused.
    public var sync: (name: String, value: Int)? {
        switch self {
        case .moveStart: (ActorGraphNames.syncIdleLocomotion, 1)
        case .moveStop: (ActorGraphNames.syncIdleLocomotion, 0)
        case .turnRight: (ActorGraphNames.syncTurnState, 0)
        case .turnStop: (ActorGraphNames.syncTurnState, 1)
        case .turnLeft: (ActorGraphNames.syncTurnState, 2)
        case .moveForward: (ActorGraphNames.syncForwardState, 0)
        case .moveBackward: (ActorGraphNames.syncForwardState, 1)
        case .moveRight: (ActorGraphNames.syncStrafeState, 0)
        case .moveLeft: (ActorGraphNames.syncStrafeState, 1)
        case .sprintStart: (ActorGraphNames.syncSprintState, 1)
        case .sprintStop: (ActorGraphNames.syncSprintState, 0)
        case .sneak, .swimStateChange, .waterWalkStart, .jump, .fall, .land: nil
        }
    }

    /// The action right after an instant idle stop, so the graph goes on moving or turning.
    /// The values are those of the sync variables.
    public static func afterInstantStop(locomotion: Int?, turn: Int?) -> LocomotionAction? {
        if locomotion == 1 {
            return .moveStart
        }
        return switch turn {
        case 0: .turnRight
        case 2: .turnLeft
        default: nil
        }
    }
}

/// What the conditions of an action's idles ask about the actor at that moment.
nonisolated public struct LocomotionActionFacts: Equatable, Sendable {
    public var isSwimming: Bool
    /// The stance before the action.
    public var isSneaking: Bool
    public var isSprinting: Bool
    /// The actor's place and velocity, when nothing else reports them, as for a ridden mount.
    public var motion: ReferenceMotionFacts?

    public init(
        isSwimming: Bool = false, isSneaking: Bool = false, isSprinting: Bool = false,
        motion: ReferenceMotionFacts? = nil
    ) {
        self.isSwimming = isSwimming
        self.isSneaking = isSneaking
        self.isSprinting = isSprinting
        self.motion = motion
    }

    /// The event of a human graph, for a session with no idle records.
    public func plainEvent(for action: LocomotionAction) -> String? {
        switch action {
        case .moveStart: ActorGraphNames.moveStart
        case .moveStop: ActorGraphNames.moveStop
        case .sprintStart: ActorGraphNames.sprintStart
        case .sprintStop: ActorGraphNames.sprintStop
        case .sneak: isSneaking ? ActorGraphNames.sneakStop : ActorGraphNames.sneakStart
        case .swimStateChange:
            isSwimming ? ActorGraphNames.swimStart : ActorGraphNames.swimStop
        case .waterWalkStart, .turnRight, .turnLeft, .turnStop, .moveForward, .moveBackward,
             .moveRight, .moveLeft: nil
        case .jump: ActorGraphNames.jumpStart
        case .fall: ActorGraphNames.jumpFall
        case .land: ActorGraphNames.jumpLand
        }
    }
}

/// What carries an actor in one step: the ground, the water, or nothing.
nonisolated public struct ActorFooting: Equatable, Sendable {
    public var isSwimming: Bool
    public var isInAir: Bool
    /// Units per second, positive up.
    public var verticalVelocity: Float

    public init(isSwimming: Bool = false, isInAir: Bool = false, verticalVelocity: Float = 0) {
        self.isSwimming = isSwimming
        self.isInAir = isInAir
        self.verticalVelocity = verticalVelocity
    }

    /// The fall is tried in every step of a fall, so an idle that waits for a speed starts late.
    public func groundAction(after old: ActorFooting) -> LocomotionAction? {
        guard old.isInAir else { return nil }
        guard isInAir else { return .land }
        return verticalVelocity <= 0 ? .fall : nil
    }
}
