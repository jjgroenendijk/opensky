// Who could see an attack or a killing, and what each one knows of it.
// See docs/skyrim/combat/detection-dialogue.md#detectfrienddie.

import OpenSkyActorsInterface
public import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface

/// What `CombatWitnessAdapter` reads from the session.
@MainActor
public protocol CombatWitnessHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var dialogue: any DialoguePort { get }
    var factions: any FactionPort { get }
    var magic: any MagicPort { get }
    var mountWorld: any MountWorldPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatWitnessAdapter: CombatWitnessWorld {
    let game: any CombatWitnessHost
    let groups: CombatGroupsAdapter

    public func isEvent(_ event: CombatWitnessEvent) -> Bool {
        guard game.crime.reportsPlayerCrimes else { return false }
        return switch event.kind {
        case .attack: !game.crime.hasReportedAttack(on: event.victim, by: event.attacker)
        case .killing: !groups.shareSpecialCombat(leader(of: event.victim), .player)
        }
    }

    /// A summon and a teammate count as their leader.
    private func leader(of key: ReferenceKey) -> ReferenceKey {
        if
            game.scripts.bridge?.scriptedState(of: key).flag(ScriptedStateName.playerTeammate)
            == true
        {
            return .player
        }
        return game.combat.loop?.commanders[key] ?? key
    }

    public func witnesses(of _: CombatWitnessEvent) -> [ReferenceKey] {
        game.actorWorld.combatActors().filter { !$0.isDead && canSee($0.key) }.map(\.key)
    }

    private func canSee(_ key: ReferenceKey) -> Bool {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        return key != .player && scripted?.flag(ScriptedStateName.unconscious) != true
            && !game.magic.archetypeActions.influence(of: key).isParalysed
            && game.mountWorld.riddenMount != key
    }

    public func facts(
        of witness: ReferenceKey, about event: CombatWitnessEvent
    ) -> CombatWitnessFacts? {
        guard let runtime = game.perception.runtime else { return nil }
        // Both are asked for, so the two checks run in the same pass.
        let knowsAttacker = runtime.hasFreshCheck(of: event.attacker, by: witness)
        let knowsVictim = runtime.hasFreshCheck(of: event.victim, by: witness)
        guard knowsAttacker, knowsVictim else { return nil }
        var facts = CombatWitnessFacts()
        facts.detectsAttacker = detects(event.attacker, witness)
        facts.detectsVictim = detects(event.victim, witness)
        facts.caresAboutCrime = game.crime.cares(witness, aboutCrimeAgainst: event.victim)
        facts.isInCombat = game.combat.loop?.combatTargets(of: witness).isEmpty == false
        facts.isGuard = game.crime.isGuard(witness)
        facts.isHostileToAttacker = event.attacker == .player
            ? game.factions.hostility(of: witness) == .hostile
            : game.factions.isHostile(witness, toward: event.attacker)
        facts.isFriendOfAttacker = isFriend(witness, of: event.attacker)
        facts.isFriendOfVictim = isFriend(witness, of: event.victim)
        return facts
    }

    private func detects(_ target: ReferenceKey, _ witness: ReferenceKey) -> Bool {
        guard let runtime = game.perception.runtime else { return false }
        return target == .player
            ? runtime.state(observer: witness, target: .player).state == .detected
            : runtime.detects(target, by: witness)
    }

    private func isFriend(_ key: ReferenceKey, of other: ReferenceKey) -> Bool {
        game.factions.reaction(of: key, toward: other).map { $0 <= .friend } ?? false
    }

    public func turnAngry(_ witness: ReferenceKey) {
        game.factions.setHostility(.hostile, on: witness)
    }

    public func chargeLater(_ victim: ReferenceKey, by witness: ReferenceKey) {
        game.crime.chargeLaterAssault(on: victim, by: witness)
    }

    public func sayFriendDied(_ witness: ReferenceKey) {
        guard
            let id = game.dialogue.friendDeathLine(speaker: witness),
            let info = game.dialogue.runtime?.dialogue.info(id)
        else { return }
        game.storyWorld.speak(
            info: id, speaker: witness, lookAt: nil,
            seconds: game.storyWorld.lineDuration(of: info, speaker: witness)
                ?? SceneLine.defaultSeconds
        )
    }
}
