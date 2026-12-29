// A trap hit with a cause (`SetActorCause`): the cause is the attacker for the reaction only
// (docs/skyrim/scripting/papyrus-world-reads.md#setactorcause).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface

/// What `EffectsTrapBlameAdapter` reads from the session.
@MainActor
public protocol EffectsTrapBlameHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var furniture: any FurniturePort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
struct EffectsTrapBlameAdapter {
    let game: any EffectsTrapBlameHost

    /// The damage keeps no attacker, so the cause never becomes the killer. The friend and
    /// ally allowances count only for the player; the first hit of an NPC is an assault,
    /// unless the victim is in a kill move.
    func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage: Float) {
        guard blames(victim, cause) else { return }
        reportAssault(on: victim, by: cause)
        game.perception.runtime?.noteAttack(by: cause, on: victim)
        game.scripts.bridge?.recordHit(
            ScriptHitEvent(target: victim, aggressor: cause, damage: damage)
        )
        game.crime.noteStrikeWithoutKiller(on: victim)
        turn(victim, on: cause)
    }

    /// An attack without a hit, such as the throw of Grab Actor
    /// (docs/skyrim/physics/grab.md#the-end-of-a-magic-hold).
    func noteAttack(on victim: ReferenceKey, by cause: ReferenceKey) {
        guard blames(victim, cause) else { return }
        game.magic.archetypeActions.endCalm(of: victim)
        reportAssault(on: victim, by: cause)
        game.furniture.stand(victim, exit: .quick)
        turn(victim, on: cause)
    }

    private func blames(_ victim: ReferenceKey, _ cause: ReferenceKey) -> Bool {
        cause != victim && reacts(victim) && (cause == .player || isActor(cause))
            && !holdsNonHostileWeapon(cause)
    }

    private func reportAssault(on victim: ReferenceKey, by cause: ReferenceKey) {
        guard cause == .player || !game.combat.isInKillMove(victim) else { return }
        game.crime.reportAssault(
            on: victim, wasHostile: isHostile(victim, to: cause), aggressor: cause
        )
    }

    private func turn(_ victim: ReferenceKey, on cause: ReferenceKey) {
        if cause == .player {
            game.combat.loop?.notePlayerHits([victim], staggered: [])
        } else {
            game.combat.loop?.noteHit(on: victim, by: cause)
        }
    }

    /// A weapon with the "Non-hostile" flag in the right hand makes no enemy, even through a
    /// trap.
    private func holdsNonHostileWeapon(_ cause: ReferenceKey) -> Bool {
        let held = cause == .player
            ? game.combat.playerWeapon()
            : game.inventory.scriptItems.scriptEquippedWeapon(on: cause, leftHand: false)
            .flatMap(\.self)
            .flatMap { game.combat.items?.weapon($0) }
        return held?.moreFlags.contains(.nonHostile) == true
    }

    /// A dead victim, a ghost, and one whose AI is off do nothing.
    private func reacts(_ victim: ReferenceKey) -> Bool {
        guard game.scripts.bridge?.actorFlags(of: victim)?.contains(.ghost) != true else {
            return false
        }
        return victim == .player || (
            game.actorWorld.combatActor(key: victim)?.isDead == false
                && !game.aiWorld.isAIDisabled(victim)
        )
    }

    private func isActor(_ cause: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: cause) != nil
    }

    private func isHostile(_ victim: ReferenceKey, to cause: ReferenceKey) -> Bool {
        guard cause != .player else { return game.combat.combatHostility(of: victim) == .hostile }
        return game.combat.loop?.combatTarget(of: victim) == cause
            || game.factions.reaction(of: victim, toward: cause) == .enemy
    }
}
