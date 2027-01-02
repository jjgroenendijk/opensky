// What a combat group knows of its targets, from detection, the cells, and the factions.
// See docs/skyrim/combat/groups.md and docs/skyrim/combat/loop.md#choosing-a-target.

import OpenSkyActorsInterface
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `CombatGroupsAdapter` reads from the session.
@MainActor
public protocol CombatGroupsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var crime: any CrimePort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var factions: any FactionPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatGroupsAdapter: CombatGroupWorld {
    let game: any CombatGroupsHost

    // MARK: - Detection

    public func record(of target: ReferenceKey, group: Int) -> CombatTargetRecord {
        game.perception.runtime?.combatRecord(of: target, group: group) ?? CombatTargetRecord()
    }

    public func mergeRecords(of incoming: Int, into receiver: Int) {
        game.perception.runtime?.mergeCombatRecords(of: incoming, into: receiver)
    }

    public func copyRecords(of group: Int, to other: Int) {
        game.perception.runtime?.copyCombatRecords(of: group, to: other)
    }

    public func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        game.perception.runtime?.notices(target, by: observer) == true
    }

    public func playerDetects(_ key: ReferenceKey) -> Bool {
        game.perception.runtime?.detects(key, by: .player) == true
    }

    /// A pair without a fresh check has not seen anything.
    public func sight(of target: ReferenceKey, by observer: ReferenceKey) -> CombatTargetSight {
        guard
            let runtime = game.perception.runtime,
            runtime.hasFreshCheck(of: target, by: observer)
        else { return CombatTargetSight() }
        let pair = runtime.state(observer: observer, target: target)
        return CombatTargetSight(
            isSeen: pair.hasLineOfSight && pair.isInViewCone, isInViewCone: pair.isInViewCone
        )
    }

    // MARK: - Places

    public func place(of target: ReferenceKey, for observer: ReferenceKey) -> CombatTargetPlace {
        let here = location(of: observer)
        let there = location(of: target)
        var place = CombatTargetPlace()
        place.isOut = isOut(target) || there == nil && isDead(target)
        place.isElsewhere = there == nil || !SceneSpace.match(space(here), space(there))
        place.isOutOfReach = there == nil && !isPersistent(observer)
        place.isInOtherZone = isInOtherZone(there, from: here)
        return place
    }

    private func isOut(_ key: ReferenceKey) -> Bool {
        let scripted = game.worldState.component(ScriptedReferenceState.self, for: key)
        return game.ragdoll.isDownedEssential(key)
            || scripted?.flag(ScriptedStateName.unconscious) == true
    }

    /// Where `key` stands now, which outdoors may be another cell than its own.
    private func location(of key: ReferenceKey) -> CellSceneLocation? {
        guard key != .player else { return game.streamer.currentCellLocation }
        guard
            let home = game.streamer.cellLocation(of: key), case .exterior = home,
            let feet = game.actorWorld.combatActor(key: key)?.feet
        else { return game.streamer.cellLocation(of: key) }
        return .exterior(CellCoordinate(containing: feet))
    }

    /// Only one worldspace is loaded at a time, so two exterior cells are one place.
    private func space(_ location: CellSceneLocation?) -> SceneSpace? {
        SceneSpace(location: location, worldspace: "")
    }

    private func isPersistent(_ key: ReferenceKey) -> Bool {
        guard key != .player else { return true }
        let entry = game.streamer.referenceEntry(key: key)
            ?? game.streamer.pluginPlacement(of: key)?.entry
        return entry?.isPersistent == true
    }

    public func staysInFight(_ key: ReferenceKey) -> Bool {
        isPersistent(key) && !isOut(key) && !isDead(key)
            && game.worldState.component(ReferenceEnableState.self, for: key)?.isEnabled != false
    }

    private func isDead(_ key: ReferenceKey) -> Bool {
        game.worldState.component(ActorDeathState.self, for: key)?.isDead == true
    }

    /// A fighter does not follow a target out of its zone. The zone's "Disable Combat
    /// Boundary" flag lifts the rule.
    private func isInOtherZone(
        _ there: CellSceneLocation?, from here: CellSceneLocation?
    ) -> Bool {
        guard let here, let there, here != there else { return false }
        let own = zone(at: here)
        guard own?.zone.flags.contains(.disablesCombatBoundary) != true else { return false }
        return own?.id != zone(at: there)?.id
    }

    private func zone(at location: CellSceneLocation) -> ResolvedEncounterZone? {
        guard
            let scene = game.streamer.residentScene(at: location),
            let zone = scene.encounterZone, let plugin = scene.ownerPluginName
        else { return nil }
        return game.combatRecords?.encounterZones?.resolve(zone, fromPlugin: plugin)
    }

    // MARK: - A script's start

    public func isHelpless(_ key: ReferenceKey) -> Bool {
        let scripted = game.worldState.component(ScriptedReferenceState.self, for: key)
        return scripted?.flag(ScriptedStateName.restrained) == true
            || scripted?.flag(ScriptedStateName.unconscious) == true
    }

    public func isArrestingPlayer(_ key: ReferenceKey) -> Bool {
        game.crime.conditionResolution().situation?.alarmed.contains(key) == true
    }

    /// An actor without a race goes anywhere.
    public func reaches(targetThatSwims: Bool, _ key: ReferenceKey) -> Bool {
        guard let race = game.effectsWorld.race(of: key)?.flags else { return true }
        if targetThatSwims {
            return race.contains(.swims) || race.contains(.flies) || !race.contains(.walks)
        }
        return race.contains(.walks) || race.contains(.flies)
    }

    // MARK: - Feelings

    public func shareSpecialCombat(_ one: ReferenceKey, _ other: ReferenceKey) -> Bool {
        guard
            let store = game.combatRecords?.factionStore,
            let first = game.factions.memberships(of: one),
            let second = game.factions.memberships(of: other)
        else { return false }
        return first.joinedFactions.contains {
            second.isMember(of: $0)
                && store.faction(key: $0)?.faction.flags.contains(.specialCombat) == true
        }
    }

    /// The mark that a blow of the player or a crime left, not what the factions derive.
    public func isAngry(_ key: ReferenceKey) -> Bool {
        game.crime.isAngry(key)
            || game.worldState.component(ActorCombatState.self, for: key)?.hostility == .hostile
    }

    // MARK: - Flight outside a fight

    public func startFlight(of key: ReferenceKey, from foe: ReferenceKey) {
        game.packages.startFlight(of: key, from: foe)
    }

    public func isInFlight(_ key: ReferenceKey) -> Bool {
        game.packages.isFleeing(key)
    }
}
