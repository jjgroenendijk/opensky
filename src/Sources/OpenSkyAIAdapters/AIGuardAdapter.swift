// The actors a guard may take for an intruder
// (docs/skyrim/ai/guard-procedure.md#who-is-an-intruder).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `AIGuardAdapter` reads from the session.
@MainActor
public protocol AIGuardHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
struct AIGuardAdapter {
    /// An actor counts as detected for this long after the guard lost it.
    static let recentSeconds = AggroRadiusRule.forgetSeconds

    let game: any AIGuardHost
    let packageMoves: AIPackageMovesAdapter

    /// The player first, then the loaded actors, as detection lists its targets.
    func candidates() -> [GuardCandidate] {
        let actors = [.player] + game.actorWorld.combatActors().filter { !$0.isDead }.map(\.key)
        return actors.compactMap { key in
            guard !isDown(key) else { return nil }
            return packageMoves.packageActorPosition(key)
                .map { GuardCandidate(key: key, point: $0) }
        }
    }

    func suspects(
        of guardKey: ReferenceKey, matching query: GuardSuspectQuery,
        among candidates: [GuardCandidate]
    ) -> [GuardSuspect] {
        guard let loop = game.combat.loop else { return [] }
        let suspicion = suspicion(of: guardKey, query)
        let owner = query.center.flatMap { game.crime.crimeOwner(of: $0) }
        return candidates.compactMap { candidate in
            let key = candidate.key
            guard
                key != guardKey, key != query.center, matches(key, suspicion),
                owner.map({ game.crime.crimeActor(key).mayUse($0) }) != true,
                loop.wouldAttack(key, observer: guardKey)
            else { return nil }
            return GuardSuspect(
                key: key, point: candidate.point, isKnown: isKnown(key, to: guardKey)
            )
        }
    }

    /// A guard that cannot turn, such as a flying one, still says its line.
    func turnsToWarn(_ intruder: ReferenceKey, by guardKey: ReferenceKey) -> Bool {
        guard !packageMoves.packageActorFlies(guardKey), let loop = game.combat.loop else {
            return true
        }
        return loop.turnToWarn(intruder, by: guardKey, starts: false)
    }

    func isDownedEssential(_ key: ReferenceKey) -> Bool {
        game.ragdoll.isDownedEssential(key)
    }

    func isDown(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: key)?.isDead == true
            || game.ragdoll.knockdowns.isKnockedDown(key)
            || game.magic.archetypeActions.influence(of: key).isParalysed
            || game.scripts.bridge?.scriptedState(of: key)
            .flag(ScriptedStateName.unconscious) == true
    }

    private func isKnown(_ key: ReferenceKey, to guardKey: ReferenceKey) -> Bool {
        guard let pair = game.perception.runtime?.state(observer: guardKey, target: key) else {
            return false
        }
        return pair.isDetected || pair.secondsSinceDetected < Self.recentSeconds
    }

    /// The SuspiciousOf input with its forms resolved.
    private enum Suspicion {
        case anyone
        case nobody
        case reference(ReferenceKey)
        case form(ResolvedFormID)
    }

    private func suspicion(
        of guardKey: ReferenceKey, _ query: GuardSuspectQuery
    ) -> Suspicion {
        guard let input = query.suspiciousOf else { return .anyone }
        let places = packageMoves.places
        switch input.kind {
        case .specificReference:
            return places.packageTargetKey(input, aliasQuest: query.aliasQuest)
                .map { .reference($0) } ?? .anyone
        case .objectID:
            guard input.value != 0 else { return .anyone }
            return resolved(FormID(input.value)).map { .form($0) } ?? .anyone
        case .objectType:
            return input.value == 0 ? .anyone : .nobody
        case .linkedReference:
            return places.linkedReference(of: guardKey, keyword: input.value)
                .map { .reference($0) } ?? .anyone
        case .referenceAlias:
            return places.packageTargetKey(input, aliasQuest: query.aliasQuest)
                .map { .reference($0) } ?? .nobody
        // The guard itself, which it never picks.
        case .actor, .unknown, nil:
            return .nobody
        }
    }

    private func matches(_ key: ReferenceKey, _ suspicion: Suspicion) -> Bool {
        switch suspicion {
        case .anyone: true
        case .nobody: false
        case let .reference(wanted): key == wanted
        case let .form(form): matches(key, form: form)
        }
    }

    /// A faction's member, an actor of the base, or either through a form list.
    private func matches(_ key: ReferenceKey, form: ResolvedFormID) -> Bool {
        switch game.aiRecords?.locationKeywords?.recordType(of: form) {
        case "FACT":
            (game.factions.memberships(of: key)?.rank(in: ReferenceKey(resolved: form)) ?? -1) >= 0
        case "NPC_":
            base(of: key) == form
        case "FLST":
            game.aiRecords?.formListStore?.flattened(form)?.entries.contains { entry in
                entry.map { $0 != form && matches(key, form: $0) } ?? false
            } ?? false
        default: false
        }
    }

    func base(of key: ReferenceKey) -> ResolvedFormID? {
        guard key != .player else { return resolved(MenuRecordData.playerBase) }
        return game.streamer.referenceEntry(key: key)
            .flatMap { resolved(ConditionFunctions.baseForm(of: $0)) }
    }

    private func resolved(_ form: FormID) -> ResolvedFormID? {
        game.aiRecords?.locationKeywords?
            .resolvedID(form, fromPlugin: FormIDResolver.loadOrderSpaceName)
    }
}
