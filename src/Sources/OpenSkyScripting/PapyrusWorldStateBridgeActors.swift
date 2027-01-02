// `PapyrusWorldActorBridge` conformance. Values go through `ActorValueRuntime`,
// deaths through `RagdollRuntime.noteZeroHealth(of:killer:)`, and fights through
// `CombatLoopRuntime`, like the player's. Collaborators are closures, so wiring
// order does not matter. See docs/opensky/scripting/papyrus-actor-natives.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge.ActorValueCalls {
    // MARK: - Reading

    public func actorState(for key: ReferenceKey) -> PapyrusActorState? {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key)
        else {
            return nil
        }
        let baseline = values.baseline(of: holder)
        return PapyrusActorState(
            current: values.current(of: holder),
            maximums: values.maximums(of: holder),
            isDead: bridge.worldState.component(ActorDeathState.self, for: key)?.isDead ?? false,
            isInCombat: isActorInCombat(key),
            weaponDrawState: bridge.natives.actor.weaponDrawState?(key),
            general: values.resolvedEntries(of: holder),
            generalBaseline: baseline.basesByIndex,
            level: baseline.level
        )
    }

    // MARK: - Writing

    @discardableResult
    public func damageActorValue(
        at index: Int32, by amount: Float, on key: ReferenceKey
    ) -> PapyrusActorState? {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key),
            values.damage(at: index, by: amount, on: holder) else { return nil }
        // The zero-health check is here rather than in the native because this
        // is the layer that can act on it: a blow that empties the bar has to
        // become a death on the same call, or a script that damages and then
        // asks `IsDead()` reads a live actor lying on the floor.
        if
            ActorValueIdentity.kind(at: index) == .health,
            values.hasZeroHealth(holder)
        {
            bridge.natives.actor.ragdollRuntime?()?.noteZeroHealth(of: key)
        }
        return actorState(for: key)
    }

    @discardableResult
    public func restoreActorValue(
        at index: Int32, by amount: Float, on key: ReferenceKey
    ) -> PapyrusActorState? {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key),
            values.restore(at: index, by: amount, on: holder) else { return nil }
        return actorState(for: key)
    }

    @discardableResult
    public func writeActorValue(
        _ write: PapyrusActorValueWrite,
        at index: Int32,
        to value: Float,
        on key: ReferenceKey
    ) -> PapyrusActorState? {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key)
        else {
            return nil
        }
        let before = values.value(at: index, on: holder)
        let written = switch write {
        case .setBase: values.setBase(at: index, to: value, on: holder)
        case .modify: values.addModifier(value, to: .permanent, at: index, on: holder)
        case .force: values.forceValue(at: index, to: value, on: holder)
        }
        guard written else { return nil }
        // The same zero-health route `damageActorValue` takes, and for the same
        // reason: a script that forces health to zero has killed the actor, and
        // the death has to land on this call rather than on the next frame.
        if
            ActorValueIdentity.kind(at: index) == .health,
            values.hasZeroHealth(holder)
        {
            bridge.natives.actor.ragdollRuntime?()?.noteZeroHealth(of: key)
        }
        if
            key == .player, index == ActorValueIdentity.index(named: "Dragon Souls"),
            let souls = values.value(at: index, on: holder)
        {
            if write == .modify, value > 0 {
                bridge.ports.presenter?.postWorldNotice(.dragonSoulAbsorbed(souls: Int(souls)))
            }
            // Once per rise, whatever the number of souls (docs/skyrim/progression/statistics.md).
            if souls > before ?? souls {
                bridge.worldState.incrementMiscStat("Dragon Souls Collected")
            }
        }
        return actorState(for: key)
    }

    @discardableResult
    public func startActorCombat(_ key: ReferenceKey, target: ReferenceKey) -> Bool {
        guard
            bridge.natives.actor.combatRuntime?()?.startCombat(key, with: target) == true
        else { return false }
        if target == .player {
            bridge.natives.actor.stopPlayerRest?()
        }
        return true
    }

    public func startCombatRefusal(
        of key: ReferenceKey, against target: ReferenceKey
    ) -> String? {
        if key == bridge.playerKey {
            return "Actor is the player, cannot start combat"
        }
        if isOutOfAnyFight(key) || isOutOfAnyFight(target) {
            return "Actor is dead, cannot start combat"
        }
        let speaker = bridge.natives.session.conditionEvaluator?().context.dialogue
            .speakerInDialogue
        if speaker == key, target != bridge.playerKey {
            return "Actor is in a dialogue, cannot start combat"
        }
        return nil
    }

    /// Dead, dying, or an essential actor in bleedout.
    private func isOutOfAnyFight(_ key: ReferenceKey) -> Bool {
        if bridge.worldState.component(ActorDeathState.self, for: key)?.isDead == true {
            return true
        }
        return bridge.scriptedState(of: key).flag(ScriptedStateName.bleedingOut) == true
            && actorFlags(of: key)?.contains(.essential) == true
    }

    @discardableResult
    public func stopActorCombat(_ key: ReferenceKey) -> Bool {
        bridge.natives.actor.endAlert?(key)
        bridge.natives.actor.forgetSeenCrimes?(key)
        return bridge.natives.actor.combatRuntime?()?.stopCombat(key) ?? false
    }

    public func stopActorCombatAlarm(_ key: ReferenceKey) {
        bridge.natives.actor.endAlert?(key)
        if key == .player {
            bridge.natives.actor.markBeingArrested?()
        }
        bridge.natives.actor.combatRuntime?()?.stopCombatAlarm(key)
    }

    @discardableResult
    public func killActor(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Bool {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key),
            bridge.worldState.component(ActorDeathState.self, for: key)?.isDead != true,
            !isInvulnerable(key), !values.baseline(of: holder).isChild,
            bridge.natives.actor.tryHeldDeath?(key) != true
        else {
            return false
        }
        let outcome = ZeroHealthOutcome(
            flags: actorFlags(of: key) ?? [], isKilledByPlayer: killer == .player
        )
        // The zero-health step takes the player and a bleedout. Any other kill leaves Health
        // as it is.
        guard key != .player, outcome == .dies else {
            values.set(.health, to: 0, on: holder)
            return key == .player && bridge.natives.actor.ragdollRuntime?()?
                .noteZeroHealth(of: key, killer: killer, manner: manner) == true
        }
        return bridge.natives.actor.ragdollRuntime?()?
            .noteZeroHealth(of: key, killer: killer, manner: manner) ?? false
    }

    public func isInvulnerable(_ key: ReferenceKey) -> Bool {
        actorFlags(of: key)?.contains(.invulnerable) == true
    }

    /// `KillEssential`: a Unique base stops being essential first.
    func dropEssential(_ key: ReferenceKey) {
        guard
            bridge.isUnique(key) == true,
            let base = bridge.baseObject(of: key).flatMap(bridge.referenceKey(forFormID:))
        else { return }
        bridge.updateScriptedState(of: base) { $0.setFlag(ScriptedStateName.essential, false) }
    }

    /// `Resurrect`: clears the death latch and refills every actor value. A ragdoll keeps
    /// its pose until the cell reloads.
    @discardableResult
    public func resurrectActor(_ key: ReferenceKey) -> Bool {
        guard
            let values = bridge.natives.actor.actorValueRuntime?(),
            let holder = actorHolder(for: key)
        else {
            return false
        }
        let death = bridge.worldState.component(ActorDeathState.self, for: key)
        bridge.countResurrection(of: key, wasDead: death?.isDead == true)
        _ = bridge.worldState.reset(ActorDeathState.componentKind, for: key)
        _ = values.restoreAll(on: holder)
        if let transform = bridge.referenceState(for: key)?.transform {
            // A resurrect sets the tilt to 0 (docs/skyrim/actors/actor-tilt.md).
            var level = transform
            level.placement = PlacedReference.Placement(
                position: transform.position,
                rotation: bridge.scriptMoved(
                    transform.rotation, previous: transform.rotation, of: key
                )
            )
            level.tilt = .zero
            bridge.write(level.erased, for: key)
        }
        bridge.recordReads.checkLocation(afterRevivalOf: key)
        return true
    }

    // MARK: - Perks

    @discardableResult
    public func addPerk(_ perk: ReferenceKey, to key: ReferenceKey) -> Bool {
        bridge.natives.progression.mutatePerks?(.add, perk, key) ?? false
    }

    @discardableResult
    public func removePerk(_ perk: ReferenceKey, from key: ReferenceKey) -> Bool {
        bridge.natives.progression.mutatePerks?(.remove, perk, key) ?? false
    }

    public func hasPerk(_ perk: ReferenceKey, on key: ReferenceKey) -> Bool? {
        guard let owned = bridge.natives.progression.perkOwnership?(key) else { return nil }
        return owned.contains(perk)
    }

    // MARK: - Skills

    @discardableResult
    public func advancePlayerSkill(
        _ advance: PapyrusSkillAdvance, at index: Int32, by magnitude: Float
    ) -> Bool {
        bridge.natives.progression.advanceSkill?(advance, index, magnitude) ?? false
    }

    // MARK: - Perk points

    public func playerPerkPoints() -> Int? {
        bridge.natives.progression.modifyPerkPoints.flatMap { $0(0) }
    }

    @discardableResult
    public func modifyPlayerPerkPoints(by delta: Int) -> Int? {
        bridge.natives.progression.modifyPerkPoints.flatMap { $0(delta) }
    }

    // MARK: - Private

    /// Whether `key` is in a fight: its behavior phase, not stored hostility.
    /// Searching counts. The player's comes from the actors it fights.
    private func isActorInCombat(_ key: ReferenceKey) -> Bool {
        guard bridge.worldState.component(ActorDeathState.self, for: key)?.isDead != true
        else { return false }
        return (bridge.natives.actor.combatRuntime?()?.activity(of: key) ?? .notFighting) !=
            .notFighting
    }

    /// The actor-value holder behind a reference: the player, or an ACHR, loaded or
    /// not. An actor's values belong to it wherever the player is. Nil for anything
    /// that is not an actor, so an `Actor` native on a crate is a tallied failure.
    public func actorHolder(for key: ReferenceKey) -> ActorValueHolder? {
        if key == bridge.playerKey {
            return .player
        }
        if let actor = bridge.ports.references?.referenceEntry(key: key)?.placedActor {
            return ActorValueHolder(
                key: key, subject: .actor(base: actor.base), cell: bridge.cellLocation(of: key)
            )
        }
        guard
            let placement = bridge.ports.references?.pluginPlacement(of: key),
            let actor = placement.entry.placedActor
        else { return nil }
        return ActorValueHolder(key: key, subject: .actor(base: actor.base), cell: placement.home)
    }
}

extension PapyrusWorldStateBridge.ActorValueCalls: PapyrusWorldActorBridge {}
