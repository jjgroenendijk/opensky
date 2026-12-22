// The use-key presses an actor or a piece of furniture refuses. Most refusals show nothing;
// the few notices are string settings. See docs/skyrim/world/interaction.md#refused-activations.

public import OpenSkyGameData
public import OpenSkyWorldInterface

nonisolated public enum ActivationRefusalText: String, GameSettingTextKey {
    case inScene = "sSceneBlockingActorActivation"
    case usedBySomeoneElse = "sFailedActivation"
    case combat = "sCombatCannotActivate"

    public var fallback: String {
        switch self {
        case .inScene: "This person is busy."
        case .usedBySomeoneElse: "Someone else is using this."
        case .combat: "You cannot use this while in combat."
        }
    }
}

/// What the gate knows about the target and the player when the use key goes down.
nonisolated public struct ActivationFacts: Equatable, Sendable {
    /// The state of a living actor. Nil for an object.
    public var actor: ActorActivationState?
    public var furniture: FurnitureActivationState?

    public init(
        actor: ActorActivationState? = nil, furniture: FurnitureActivationState? = nil
    ) {
        self.actor = actor
        self.furniture = furniture
    }
}

nonisolated public struct ActorActivationState: Equatable, Sendable {
    /// A playing scene holds the actor with the "no player activation" flag.
    public var sceneBlocks = false
    public var isUnconscious = false
    public var isParalysed = false
    public var isFleeing = false
    /// The player can mount it now, so fleeing and fighting do not refuse the use.
    public var isMount = false
    public var isInCombat = false
    public var isBleedingOut = false
    public var isChangingSeat = false
    public var isReanimated = false

    public init() {}
}

nonisolated public struct FurnitureActivationState: Equatable, Sendable {
    /// A bed answers for its own places, after the checks for resting.
    public var isBed = false
    /// Other actors hold or walk to every place.
    public var isFull = false
    /// The player sits in any furniture, not only in this one.
    public var playerIsSeated = false
    public var playerInCombat = false

    public init() {}
}

nonisolated public enum ActivationRefusalRule {
    /// Why the target refuses the press, or nil to let it through.
    public static func refusal(
        _ facts: ActivationFacts, texts: GameSettingTexts<ActivationRefusalText>
    ) -> ActivationRefusal? {
        if let actor = facts.actor {
            return refusal(actor, texts)
        }
        return facts.furniture.flatMap { refusal($0, texts) }
    }

    private static func refusal(
        _ actor: ActorActivationState, _ texts: GameSettingTexts<ActivationRefusalText>
    ) -> ActivationRefusal? {
        if actor.sceneBlocks {
            return .notice(texts[.inScene])
        }
        if actor.isUnconscious || actor.isParalysed || (actor.isFleeing && !actor.isMount) {
            return .refusedUse
        }
        let isBusy = (actor.isInCombat && !actor.isMount) || actor.isBleedingOut || actor
            .isChangingSeat
        return isBusy || actor.isReanimated ? .refusedUse : nil
    }

    private static func refusal(
        _ furniture: FurnitureActivationState, _ texts: GameSettingTexts<ActivationRefusalText>
    ) -> ActivationRefusal? {
        if furniture.playerIsSeated {
            return nil
        }
        if furniture.playerInCombat {
            return .notice(texts[.combat])
        }
        return furniture.isFull && !furniture.isBed ? .notice(texts[.usedBySomeoneElse]) : nil
    }
}
