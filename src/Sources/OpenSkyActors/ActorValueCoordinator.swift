// The shell of the actor-value domain: owns the runtime, steps regeneration,
// and runs the Combat readout's actor-value controls. The rules live in
// `ActorValueRuntime`. See docs/opensky/core/coordinators.md.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// Owns the actor-value runtime and reads the world through `ActorValueWorld`.
/// Without game data the runtime stays nil, and the readout reports itself
/// unavailable rather than showing a convincing zero.
@MainActor
public final class ActorValueCoordinator {
    /// Nil without stat indexes in the load order.
    public let runtime: ActorValueRuntime?
    /// Which target the readout's controls act on.
    var target = ActorValueTargetSelector.player
    /// Which actor value they act on, by vanilla table index. Health first.
    var selection: Int32 = 24
    var lastAction = ActorValueActionOutcome.idle
    /// Kept here, not in the runtime: the runtime is a struct over a shared
    /// store, and a per-copy accumulator would split the simulation.
    private var regenAccumulator: Double = 0
    /// Regeneration walks holders in key order; this keeps that order between frames.
    private var holderOrder = ReferenceKeyOrder()
    /// Who fought in the last frame.
    private var fighting: Set<ReferenceKey> = []
    /// The over-encumbered state last sent to the world, so the HUD message shows once.
    private(set) var isPlayerOverencumbered = false
    /// What sprinting costs.
    public let stamina: StaminaSettings

    let store: WorldStateStore
    weak let world: (any ActorValueWorld)?

    public init(
        store: WorldStateStore,
        world: (any ActorValueWorld)?,
        baselines: ActorValueBaselineResolver?,
        regeneration: RegenerationSettings = .vanilla,
        stamina: StaminaSettings = .vanilla
    ) {
        self.store = store
        self.world = world
        self.stamina = stamina
        runtime = baselines.map {
            ActorValueRuntime(store: store, baselines: $0, regeneration: regeneration)
        }
    }

    /// Runs whole regeneration steps for the delta this frame simulated. Combat
    /// slows each value, and casting stops magicka (`RegenerationSettings`).
    public func advance(delta: Float) {
        guard let runtime, let world else { return }
        drainSprint(delta: delta, runtime: runtime, world: world)
        let holders = holderOrder.sorted(world.regeneratingHolders(), by: \.key)
        noteEndedFights(holders, runtime: runtime, world: world)
        runtime.advance(delta: delta, accumulator: &regenAccumulator, over: holders) {
            Self.situation(of: $0.key, in: world)
        }
    }

    /// The end of a fight clears the player's health pause and gives an NPC one.
    private func noteEndedFights(
        _ holders: [ActorValueHolder], runtime: ActorValueRuntime, world: any ActorValueWorld
    ) {
        var now: Set<ReferenceKey> = []
        for holder in holders {
            if world.isInCombat(holder.key) {
                now.insert(holder.key)
            } else if fighting.contains(holder.key) {
                if holder.subject == .player {
                    runtime.endPause(.health, on: holder)
                } else {
                    runtime.pauseRegeneration(
                        .health, on: holder, for: runtime.regeneration.healthDelay
                    )
                }
            }
        }
        fighting = now
    }

    public func gainPerSecond(_ kind: ActorValueKind, of holder: ActorValueHolder) -> Float {
        runtime?.gainPerSecond(
            kind, of: holder,
            situation: world.map { Self.situation(of: holder.key, in: $0) } ?? .calm
        ) ?? 0
    }

    /// The health a kneeling actor regains in `seconds`, from a `share` of its maximum.
    public func bleedoutRefill(
        share: Float, seconds: Float, on holder: ActorValueHolder
    ) -> Float {
        guard let runtime else { return 0 }
        return runtime.bleedoutRefill(
            share: share, seconds: seconds, on: holder,
            situation: world.map { Self.situation(of: holder.key, in: $0) } ?? .calm
        )
    }

    /// Pays one hit frame of an attack.
    public func payAttackStamina(_ cost: Float, on holder: ActorValueHolder) {
        runtime?.payAttackStamina(
            cost, on: holder,
            situation: world.map { Self.situation(of: holder.key, in: $0) } ?? .calm
        )
    }

    private static func situation(
        of key: ReferenceKey, in world: any ActorValueWorld
    ) -> RegenerationSituation {
        var situation = RegenerationSituation(
            isInCombat: world.isInCombat(key), isCasting: world.isCasting(key)
        )
        situation.isSprinting = isSprinting(key, in: world)
        situation.isBleedingOut = world.isBleedingOut(key)
        situation.isUnkillable = key != .player && world.isUnkillable(key)
        situation.healthPerks = { world.recoveredHealth($0, of: key) }
        situation.uncounted = { world.playerSpellModifier(of: $0) }
        return situation
    }

    private static func isSprinting(
        _ key: ReferenceKey, in world: any ActorValueWorld
    ) -> Bool {
        if key == .player {
            return world.playerSprintLoad() != nil
        }
        if world.riddenHorse()?.key == key {
            return world.isRiddenHorseSprinting()
        }
        return world.isSprinting(key)
    }

    /// Sprinting drains the player's stamina, and an empty bar stops the sprint.
    private func drainSprint(delta: Float, runtime: ActorValueRuntime, world: any ActorValueWorld) {
        guard delta.isFinite, delta > 0 else { return }
        if let worn = world.playerSprintLoad() {
            runtime.damage(.stamina, by: stamina.sprintDrain(wornWeight: worn) * delta, on: .player)
        }
        world.setPlayerSprintAllowed(runtime.current(of: .player).stamina > 0)
        drainHorseSprint(delta: delta, runtime: runtime, world: world)
        let overencumbered = Self.isOverencumbered(
            carried: world.playerCarriedWeight(),
            capacity: runtime.value(at: ActorValueIdentity.carryWeightIndex, on: .player)
        )
        if overencumbered != isPlayerOverencumbered {
            isPlayerOverencumbered = overencumbered
            world.setPlayerOverencumbered(overencumbered)
        }
    }

    /// A ridden horse sprints on its own stamina (UESP "Skyrim:Horses"). It pays the
    /// player's rule at no worn weight; an empty bar stops the sprint.
    private func drainHorseSprint(
        delta: Float, runtime: ActorValueRuntime, world: any ActorValueWorld
    ) {
        guard let horse = world.riddenHorse() else { return }
        if world.isRiddenHorseSprinting() {
            runtime.damage(.stamina, by: stamina.sprintDrain(wornWeight: 0) * delta, on: horse)
        }
        world.setRiddenHorseSprintAllowed(runtime.current(of: horse).stamina > 0)
    }

    /// UESP "Skyrim:Carry Weight": past the `CarryWeight` actor value the player
    /// can only walk. Unknown weight or capacity is never over.
    static func isOverencumbered(carried: Float?, capacity: Float?) -> Bool {
        guard let carried, let capacity, carried.isFinite, capacity.isFinite else { return false }
        return carried > capacity
    }
}
