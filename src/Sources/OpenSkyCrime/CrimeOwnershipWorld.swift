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
    var runtime: CrimeRuntime?
    let encounterZones: EncounterZoneStore?
    let formLists: FormListStore?
    /// The authored `RELA` ranks, for the friends of a cell's owner.
    let relationships: RelationshipStore?
    /// The owner a script set on a reference with `SetActorOwner` or `SetFactionOwner`.
    /// `.some(nil)` means a script cleared the owner; nil means no script set one.
    var scriptedOwner: ((ReferenceKey) -> ReferenceOwner??)?
    let locations: LocationStore?
    /// The unique member of a faction that has an actor in the world, once looked up.
    var uniqueMembers: [ReferenceKey: ReferenceKey?] = [:]
    var fullAIActors = FullAIActorList()
    /// Whether the owner opened the cell `key`, or a script made it public.
    var scriptedCellOpened: ((ReferenceKey) -> Bool)?

    init(world: any CrimeSessionWorld, data: CrimeSessionData?) {
        self.world = world
        pluginName = data?.pluginName
        runtime = data?.runtime
        encounterZones = data?.encounterZones
        formLists = data?.formLists
        relationships = data?.relationships
        locations = data?.locations
        ownership = data.map {
            OwnershipResolver(factions: $0.runtime.factions, pluginName: $0.pluginName)
        }
        crimeFactions = data.flatMap { data in
            data.locations.map {
                CrimeFactionResolver(locations: $0, factions: data.runtime.factions)
            }
        }
    }

    /// The cell's own owner, then the owner of its encounter zone. An owner a script set
    /// or cleared (`Cell.SetActorOwner`, `Cell.SetFactionOwner`) replaces the `XOWN`.
    func cellOwner(at location: CellSceneLocation?) -> ReferenceOwner? {
        guard let location else { return nil }
        let own = scriptedCellOwner(at: location)
            ?? world.cellOwnership(at: location).flatMap { ownership?.owner(of: $0) }
        return own ?? zoneOwner(world.cellZoneLink(at: location))
    }

    private func scriptedCellOwner(at location: CellSceneLocation) -> ReferenceOwner?? {
        cellKey(location).flatMap { scriptedOwner?($0) }
    }

    /// The owner unlocked the cell's doors, or a script called `Cell.SetPublic`.
    func isCellOpened(at location: CellSceneLocation?) -> Bool {
        cellKey(location).map { scriptedCellOpened?($0) == true } ?? false
    }

    /// The `CELL` record of a place. An exterior location is a grid, so its loaded scene
    /// names the record.
    private func cellKey(_ location: CellSceneLocation?) -> ReferenceKey? {
        guard let location else { return nil }
        let record: FormID? = if case let .interior(cell) = location {
            cell
        } else {
            world.cellRecord(at: location)
        }
        guard
            let record, let pluginName,
            let resolved = runtime?.factions.resolvedID(record, fromPlugin: pluginName)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }

    func favourAllowance(in faction: ReferenceKey) -> Int32? {
        runtime?.favourAllowance(in: faction) { [world, runtime] friend in
            let bases = runtime?.memberships(ofBase: friend) ?? []
            let placed = world.factionMemberships(of: friend)
            return ([placed].compactMap(\.self) + bases).first { $0.isMember(of: faction) }
        }
    }

    func ignoresCrime(_ event: CrimeEvent, witness: ReferenceKey) -> Bool {
        guard event.kind != .werewolf else { return ignoresBeastChange(witness) }
        guard
            let runtime, CrimeFavourTest.applies(to: event, witness: witness),
            let terms = world.crimeFavourTerms(of: witness, target: event.victim)
        else { return false }
        let value = CrimeFavourTest.crimeValue(of: event, quoted: runtime.quote(event))
        return CrimeFavourTest.ignores(crimeValue: value, terms: terms, settings: runtime.settings)
    }

    func isUniqueOwner(_ witness: ReferenceKey, _ owner: ReferenceOwner) -> Bool {
        guard case let .actor(base) = owner, actorBaseKey(of: witness) == base else { return false }
        return world.crimeFavourTerms(of: witness, target: nil)?.witnessIsUnique == true
    }

    /// One of the witness's factions ignores werewolves, or the witness itself says nothing.
    private func ignoresBeastChange(_ witness: ReferenceKey) -> Bool {
        let factions = world.factionMemberships(of: witness)?.joinedFactions ?? []
        return factions.contains { flags(of: $0).contains(.ignoreWerewolf) }
            || world.crimeFavourTerms(of: witness, target: nil)
            .map(CrimeFavourTest.ignoresBeastChange) == true
    }

    /// The target trespasses now, one of its factions, script-set ones too, does not
    /// report crimes against members, or its crime faction ignores pickpocketing and the
    /// target is no member of it. A friend does not let it go.
    func letsPickpocketGo(_ target: ReferenceKey) -> Bool {
        let memberships = world.factionMemberships(of: target) ?? ActorFactionState()
        let protects = memberships.joinedFactions.contains {
            flags(of: $0).contains(.doNotReportCrimesAgainstMembers)
        }
        if protects || isTrespassing(target) {
            return true
        }
        guard let faction = world.socialProfile(of: target)?.crimeFaction else { return false }
        return flags(of: faction).contains(.ignorePickpocket)
            && !memberships.isMember(of: faction)
    }

    func flags(of faction: ReferenceKey) -> Faction.Flags {
        runtime?.factions.faction(key: faction)?.faction.flags ?? []
    }

    /// Whether `key` stands in an owned cell that is not open and that it may not use.
    func isTrespassing(_ key: ReferenceKey) -> Bool {
        let location = crimeCell(of: key)
        guard
            !world.isPublicArea(location), !isCellOpened(at: location),
            let owner = cellOwner(at: location)
        else { return false }
        return !mayEnter(key, ownedBy: owner)
    }

    /// The game's order: a script-set owner, the reference's own `XOWN`, the owner of the
    /// door at the other end of a teleport link, the encounter zone's owner, then the
    /// owner of the cell. A door, an activator, and furniture take neither the zone's nor
    /// the cell's. Nor does an actor: what the player loots from a body is never stolen.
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
        guard !world.takesOnlyOwnOwner(key) else { return nil }
        if let owner = zoneOwner(world.encounterZoneLink(of: key)) {
            return owner
        }
        return cellOwner(at: crimeCell(of: key))
    }

    func crimeOwner(of owner: ItemOwner) -> ReferenceOwner? {
        ownership?.owner(of: RecordOwnership(owner: owner.form, requiredRank: owner.rank))
    }

    func ownOwner(of key: ReferenceKey) -> ItemOwner? {
        if let scripted = scriptedOwner?(key) {
            return scripted.flatMap(ownerForm(of:)).map { ItemOwner(form: $0, rank: nil) }
        }
        let references = world.references
        let placed = references?.referenceEntry(key: key)?.placedReference
            ?? references?.pluginPlacement(of: key)?.entry.placedReference
        return placed.flatMap(RecordOwnership.init(reference:)).map {
            ItemOwner(form: $0.owner, rank: $0.requiredRank)
        }
    }

    func ownerMark(for owner: ReferenceOwner) -> ItemOwner? {
        let rank: Int32? = if case let .faction(_, rank) = owner {
            rank
        } else {
            nil
        }
        return ownerForm(of: owner).map { ItemOwner(form: $0, rank: rank) }
    }

    private func ownerForm(of owner: ReferenceOwner) -> FormID? {
        pluginName.flatMap { runtime?.factions.localFormID(of: owner.key, inPlugin: $0) }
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
    private func zoneOwner(_ link: (link: FormID, plugin: String)?) -> ReferenceOwner? {
        guard
            let link,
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

    func isAmmunition(_ item: FormID) -> Bool {
        world.isAmmunition(item)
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
    /// is what an `XOWN` actor link names. The actor need not be loaded.
    func actorBaseKey(of key: ReferenceKey) -> ReferenceKey? {
        let references = world.references
        guard
            let base = references?.referenceEntry(key: key)?.placedActor?.base
            ?? references?.pluginPlacement(of: key)?.entry.placedActor?.base,
            let pluginName,
            let resolved = runtime?.factions.resolvedID(base, fromPlugin: pluginName)
        else { return nil }
        return ReferenceKey(resolved: resolved)
    }
}
