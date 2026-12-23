// The one place a condition asks for an actor's current state, like
// `GlobalResolution` and `QuestResolution`. `ConditionContext` may run off the
// main actor, so the main-actor caller builds this snapshot from the world
// state, the actor values, and the combat loop. Weapon state is optional: only
// the player has a graph that tracks it. See docs/skyrim/scripting/condition-functions.md
// and docs/skyrim/combat/loop.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One actor's state as a condition sees it.
nonisolated public struct ActorConditionState: ActorValueReadable, Equatable, Sendable {
    /// Current health, magicka and stamina.
    public var current: ActorValues
    /// Re-derived maximums, which is what `GetBaseActorValue` reports and what
    /// the percentage divides by.
    public var maximums: ActorValues
    /// Whether `ActorDeathState` has latched.
    public var isDead: Bool
    /// What the actor is doing about a fight, which `GetCombatState` reports.
    /// Hostility says how an actor feels; this says whether it acts on it.
    public var combatActivity: ActorCombatActivity
    /// Where this actor's weapon is, or nil when nothing in this session
    /// observes a draw state for it.
    public var weaponDrawState: WeaponDrawState?
    /// Who this actor is fighting, or nil when it is fighting nobody.
    public var combatTarget: ReferenceKey?
    /// Non-primary actor values this actor has moved off its baseline, so
    /// `GetActorValue` can answer for a resistance.
    public var general: [Int32: ActorValueEntry]
    /// Non-primary base values this actor's records author.
    public var generalBaseline: [Int32: Float]
    /// The actor's level, which `GetLevel` reports: the derived level for an NPC,
    /// and the character level for the player.
    public var level: Int
    /// Whether the actor's race is a child race, which `IsChild` reports.
    public var isChild: Bool
    /// What the left hand holds out, or nil when nothing observes it.
    public var leftHandOut: ActorLeftHandOut?
    /// The actor's race, which `GetIsRace` compares, or nil when it is not known.
    public var race: FormID?
    /// The race's keywords, nil when the race is not known.
    public var raceKeywords: [FormID]?
    /// The actor base's keywords, through its template's Keywords flag.
    public var actorKeywords: [FormID] = []
    /// True while the actor plays either half of a paired animation, such as a kill move.
    public var isInPairedAnimation = false
    public var isFlying = false
    /// Nil when the actor's traits did not resolve.
    public var isFemale: Bool?
    /// Nil when nothing tracks the actor's gait.
    public var isSneaking: Bool?
    public var isSprinting: Bool?
    /// The player's swim gait, or an NPC whose mover swims.
    public var isSwimming: Bool?
    /// The base record's `ACBS` flags. Nil for the player, who has no NPC_ record here.
    public var recordFlags: ActorBase.Flags?
    /// Whether a summon or a raised corpse serves a caster now.
    public var isCommanded = false
    /// What the actor is doing in a fight. Nil when nothing observes it.
    public var action: ActorActionFacts?
    /// The `GetKnockedStateEnum` number.
    public var knockedState = 0
    /// The player's recent blows on the actor as a friend or an ally.
    public var friendlyHits = 0
    /// Carried weight above the carry weight. Nil when nothing weighs the inventory.
    public var isOverEncumbered: Bool?
    /// Whether a weapon is equipped in either hand. Nil when nothing reads equipment.
    public var holdsWeapon: Bool?
    /// The race's injured health share, 0 to 1.
    public var injuredHealthPercent: Float = 0

    /// `GetIsInjured`: health below the race's injured share (Creation Kit wiki).
    var isInjured: Bool {
        guard maximums.health > 0, !isDead else { return false }
        return current.health / maximums.health < injuredHealthPercent
    }

    public init(
        current: ActorValues,
        maximums: ActorValues,
        isDead: Bool = false,
        combatActivity: ActorCombatActivity = .notFighting,
        weaponDrawState: WeaponDrawState? = nil,
        combatTarget: ReferenceKey? = nil,
        general: [Int32: ActorValueEntry] = [:],
        generalBaseline: [Int32: Float] = [:],
        level: Int = PlayerLevelSource.startingLevel,
        isChild: Bool = false,
        leftHandOut: ActorLeftHandOut? = nil,
        race: FormID? = nil
    ) {
        self.current = current
        self.maximums = maximums
        self.isDead = isDead
        self.combatActivity = combatActivity
        self.weaponDrawState = weaponDrawState
        self.combatTarget = combatTarget
        self.general = general
        self.generalBaseline = generalBaseline
        self.level = max(PlayerLevelSource.startingLevel, level)
        self.isChild = isChild
        self.leftHandOut = leftHandOut
        self.race = race
    }

    /// This actor's combat state as `GetCombatState` spells it: 0 "Not in combat",
    /// 1 "In combat", 2 "Searching" (Creation Kit wiki). Searching is read first,
    /// because a searching actor is also engaged. A dead actor is never in combat.
    /// It reads the behavior phase, not stored hostility.
    public var combatStateValue: Float {
        isDead ? 0 : Float(combatActivity.rawValue)
    }

    /// This actor's `IsWeaponOut` value, or nil when no draw state is observed: 0
    /// sheathed, 1 only fists out, 2 a weapon in either hand. Unknown equipment reads 2.
    public var weaponOutValue: Float? {
        weaponDrawState.map { state in
            guard state.isWeaponInHand else { return 0 }
            return holdsWeapon == false ? 1 : 2
        }
    }
}

/// What an actor holds out in its left hand: `IsTorchOut` and `IsShieldOut`.
nonisolated public enum ActorLeftHandOut: Equatable, Sendable {
    case nothing
    case torch
    case shield
}

/// Resolved actor state for a whole evaluation, keyed by reference.
///
/// A value type over a dictionary: cheap to build, cheap to copy, and unable to
/// go stale mid-evaluation the way a live read could.
nonisolated public struct ActorStateResolution: Sendable {
    /// No actor state at all, which is what a context with no world running
    /// carries. Every actor function is then a reason-tagged false and a tally
    /// bucket.
    public static let empty = ActorStateResolution()

    private let states: [ReferenceKey: ActorConditionState]

    public init(states: [ReferenceKey: ActorConditionState] = [:]) {
        self.states = states
    }

    /// `states` with both sides of one fight filled in: the player fights
    /// `playerTarget`, and every engaged living actor fights the player. The engine
    /// models every fight as one against the player. An angry but not yet engaged
    /// actor has no target, and a dead actor has none, as in `CombatLoopState.derive`.
    public static func fight(
        states: [ReferenceKey: ActorConditionState],
        playerKey: ReferenceKey,
        playerTarget: ReferenceKey?
    ) -> ActorStateResolution {
        var resolved = states
        for (key, state) in states {
            guard !state.isDead else { continue }
            if key == playerKey {
                resolved[key]?.combatTarget = playerTarget
            } else if state.combatActivity != .notFighting {
                resolved[key]?.combatTarget = playerKey
            }
        }
        return ActorStateResolution(states: resolved)
    }

    /// `key`'s state, or nil when this resolution carries none for it.
    public func state(for key: ReferenceKey) -> ActorConditionState? {
        states[key]
    }

    /// Living NPCs that fight now. Every fight in OpenSky is one side against the player,
    /// so they form one combat group.
    var fightingNonPlayerCount: Int {
        states.count { $0.key != .player && !$0.value.isDead
            && $0.value.combatActivity != .notFighting
        }
    }

    /// Living actors that fight `target`: one combat group.
    func fightingCount(against target: ReferenceKey) -> Int {
        states.count { !$0.value.isDead && $0.value.combatTarget == target }
    }

    /// Who `key` is fighting, or nil when it is fighting nobody and when
    /// nothing is known about it.
    public func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        states[key]?.combatTarget
    }

    /// True when nothing was wired, which is what a context with no world
    /// running carries.
    var isEmpty: Bool {
        states.isEmpty
    }
}

nonisolated extension ActorStateResolution: ConditionResolution, ConditionCombatTargetResolving {}

nonisolated extension ConditionContext {
    /// The one seam actor values, death, hostility and the combat target come
    /// through, shaped exactly like the two above. Empty in a
    /// context with no world running, which makes every actor function a
    /// reason-tagged false rather than a convincing zero.
    public var actors: ActorStateResolution {
        _read { yield self[resolution: ActorStateResolution.self] }
        set {
            self[resolution: ActorStateResolution.self] = newValue
            combatTargetResolver = newValue
        }
    }

    /// Sets the actor seam to build on its first read, as `setDeferred` does.
    public mutating func setDeferredActors(
        _ build: @escaping @MainActor ()
            -> ActorStateResolution
    ) {
        combatTargetResolver = DeferredCombatTargets(source: setDeferred(build))
    }
}

/// The combat-target seam over an actor resolution that is still to build.
nonisolated private struct DeferredCombatTargets: ConditionCombatTargetResolving {
    let source: DeferredConditionResolution

    func combatTarget(of key: ReferenceKey) -> ReferenceKey? {
        (source.value as? ActorStateResolution)?.combatTarget(of: key)
    }
}
