// The crime reporter's world: who owns a reference or a cell, which crime faction
// polices a place, and who an actor is. See docs/skyrim/crime/bounty.md.

import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The `CrimeWorld` part of `CrimeCoordinator`. It holds the session world and the
/// load order's resolvers, not the coordinator.
final class CrimeOwnershipWorld: CrimeWorld {
    let world: any CrimeSessionWorld
    let ownership: OwnershipResolver?
    let crimeFactions: CrimeFactionResolver?
    let pluginName: String?
    let runtime: CrimeRuntime?
    let encounterZones: EncounterZoneStore?
    let formLists: FormListStore?
    /// The owner a script set on a reference with `SetActorOwner` or `SetFactionOwner`.
    /// `.some(nil)` means a script cleared the owner; nil means no script set one.
    var scriptedOwner: ((ReferenceKey) -> ReferenceOwner??)?
    /// Whether the owner opened the cell `key`, or a script made it public.
    var scriptedCellOpened: ((ReferenceKey) -> Bool)?

    init(world: any CrimeSessionWorld, data: CrimeSessionData?) {
        self.world = world
        pluginName = data?.pluginName
        runtime = data?.runtime
        encounterZones = data?.encounterZones
        formLists = data?.formLists
        ownership = data.map {
            OwnershipResolver(factions: $0.runtime.factions, pluginName: $0.pluginName)
        }
        crimeFactions = data.flatMap { data in
            data.locations.map {
                CrimeFactionResolver(locations: $0, factions: data.runtime.factions)
            }
        }
    }

    /// A script-set owner first (`Cell.SetActorOwner`, `Cell.SetFactionOwner`), then
    /// the cell's own `XOWN`.
    func cellOwner(at location: CellSceneLocation?) -> ReferenceOwner? {
        if let scripted = scriptedCellOwner(at: location) {
            return scripted
        }
        guard let location, let ownership = world.cellOwnership(at: location) else { return nil }
        return self.ownership?.owner(of: ownership)
    }

    private func scriptedCellOwner(at location: CellSceneLocation?) -> ReferenceOwner?? {
        interiorCellKey(location).flatMap { scriptedOwner?($0) }
    }

    /// The owner unlocked the cell's doors, or a script called `Cell.SetPublic`.
    func isCellOpened(at location: CellSceneLocation?) -> Bool {
        interiorCellKey(location).map { scriptedCellOpened?($0) == true } ?? false
    }

    /// Only an interior is named by its `CELL` FormID here; an exterior is a grid.
    private func interiorCellKey(_ location: CellSceneLocation?) -> ReferenceKey? {
        guard
            case let .interior(cell)? = location, let pluginName,
            let resolved = runtime?.factions.resolvedID(cell, fromPlugin: pluginName)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    /// Whether the player may stay where `owner` owns the cell: they may use what it
    /// owns, or a resident actor from the owner's base is their friend or closer.
    func playerMayEnter(_ owner: ReferenceOwner) -> Bool {
        if crimeActor(.player).mayUse(owner) {
            return true
        }
        guard case let .actor(base) = owner, let runtime else { return false }
        return runtime.relationships(of: .player).overrides.contains {
            $0.rank >= 1 && actorBaseKey(of: $0.other) == base
        }
    }

    func favourAllowance(in faction: ReferenceKey) -> Int32? {
        runtime?.favourAllowance(in: faction) { [world] in world.factionMemberships(of: $0) }
    }

    func ignoresCrime(_ event: CrimeEvent, witness: ReferenceKey) -> Bool {
        guard
            let runtime, CrimeFavourTest.applies(to: event, witness: witness),
            let terms = world.crimeFavourTerms(of: witness, target: event.victim)
        else { return false }
        let value = CrimeFavourTest.crimeValue(of: event, quoted: runtime.quote(event))
        return CrimeFavourTest.ignores(crimeValue: value, terms: terms, settings: runtime.settings)
    }

    /// The target trespasses now, one of its factions, script-set ones too, does not
    /// report crimes against members, or its crime faction ignores pickpocketing and the
    /// target is no member of it. A friend does not let it go.
    func letsPickpocketGo(_ target: ReferenceKey) -> Bool {
        let memberships = world.factionMemberships(of: target) ?? ActorFactionState()
        let protects = memberships.memberships.contains {
            flags(of: $0.faction).contains(.doNotReportCrimesAgainstMembers)
        }
        if protects || isTrespassing(target) {
            return true
        }
        guard let faction = world.socialProfile(of: target)?.crimeFaction else { return false }
        return flags(of: faction).contains(.ignorePickpocket)
            && !memberships.isMember(of: faction)
    }

    private func flags(of faction: ReferenceKey) -> Faction.Flags {
        runtime?.factions.faction(key: faction)?.faction.flags ?? []
    }

    /// Whether `key` stands in an owned cell that is not open and that it may not use.
    private func isTrespassing(_ key: ReferenceKey) -> Bool {
        let location = crimeCell(of: key)
        guard
            !world.isPublicArea(location), !isCellOpened(at: location),
            let owner = cellOwner(at: location)
        else { return false }
        return !crimeActor(key).mayUse(owner)
    }

    /// The game's order: a script-set owner, the reference's own `XOWN`, the owner of the
    /// door at the other end of a teleport link, the encounter zone's owner, then the
    /// owner of the cell, which a script may have set too. An actor takes no place's owner:
    /// what the player loots from a body is never stolen.
    func crimeOwner(of key: ReferenceKey) -> ReferenceOwner? {
        if let scripted = scriptedOwner?(key) {
            return scripted
        }
        let entry = world.references?.referenceEntry(key: key)
        guard entry?.placedActor == nil else { return nil }
        let reference = entry?.placedReference
        if let owner = reference.flatMap(ownOwner(of:)) {
            return owner
        }
        if let door = reference?.teleportDestination?.door, let owner = partnerOwner(door) {
            return owner
        }
        if let owner = zoneOwner(of: key) {
            return owner
        }
        return cellOwner(at: crimeCell(of: key))
    }

    private func ownOwner(of reference: PlacedReference) -> ReferenceOwner? {
        RecordOwnership(reference: reference).flatMap { ownership?.owner(of: $0) }
    }

    /// The far door's own owner, loaded or not.
    private func partnerOwner(_ door: FormID) -> ReferenceOwner? {
        let resident = world.references?.referenceEntry(formID: door)?.placedReference
        if let resident {
            return ownOwner(of: resident)
        }
        guard
            let pluginName,
            let resolved = runtime?.factions.resolvedID(door, fromPlugin: pluginName),
            let placed = world.references?.pluginPlacement(of: ReferenceKey(resolved: resolved))?
                .entry.placedReference
        else { return nil }
        return ownOwner(of: placed)
    }

    /// An `ECZN` owner. Only a reference's own required rank is checked, so the zone's
    /// rank is not.
    private func zoneOwner(of key: ReferenceKey) -> ReferenceOwner? {
        guard
            let link = world.encounterZoneLink(of: key),
            let zone = encounterZones?.resolve(link.link, fromPlugin: link.plugin),
            let owner = zone.zone.owner, !owner.isNull
        else { return nil }
        return ownership?.owner(
            of: RecordOwnership(owner: owner), inPlugin: zone.sourcePlugin
        )
    }

    func crimeFaction(in cell: CellSceneLocation?) -> ReferenceKey? {
        guard
            let cell,
            let link = world.cellLocationLink(at: cell),
            let resolvers = crimeFactions,
            let location = resolvers.locations.resolve(link.link, fromPlugin: link.plugin),
            let faction = resolvers.crimeFaction(of: location)
        else { return nil }
        return ReferenceKey(resolved: faction.id)
    }

    /// `.some(nil)` when the witnesses are known and none has a crime faction.
    func crimeFaction(ofWitnesses witnesses: [ReferenceKey]) -> ReferenceKey?? {
        let profiles = witnesses.compactMap { world.socialProfile(of: $0) }
        guard !profiles.isEmpty else { return nil }
        if
            let guardFaction = runtime?.factions.guardFactionKey,
            let policed = profiles.lazy.compactMap({
                GuardRecognition.policedFaction(of: $0, guardFaction: guardFaction)
            }).first
        {
            return .some(policed)
        }
        return .some(profiles.lazy.compactMap(\.crimeFaction).first)
    }

    func crimeCell(of key: ReferenceKey) -> CellSceneLocation? {
        world.references?.cellLocation(of: key)
    }

    func crimeItemValue(of item: FormID) -> Int64 {
        world.itemValue(of: item)
    }

    /// The player has no `NPC_` base here, so a base-owned reference is never
    /// theirs. Memberships are seeded first, so an actor nobody asked about
    /// answers from its authored `SNAM` run.
    func crimeActor(_ key: ReferenceKey) -> CrimeActor {
        var actor = CrimeActor(
            base: actorBaseKey(of: key),
            memberships: world.factionMemberships(of: key) ?? ActorFactionState()
        )
        actor.ignoresRequiredRank = key == .player
        return actor
    }

    /// The runtime identity of the `NPC_` record `key` was placed from, which
    /// is what an `XOWN` actor link names.
    private func actorBaseKey(of key: ReferenceKey) -> ReferenceKey? {
        guard
            let base = world.references?.referenceEntry(key: key)?.placedActor?.base,
            let pluginName,
            let resolved = runtime?.factions.resolvedID(base, fromPlugin: pluginName)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }
}
