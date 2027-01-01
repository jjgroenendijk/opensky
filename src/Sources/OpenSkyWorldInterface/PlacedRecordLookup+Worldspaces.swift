// Worldspace parents and door owners for quest marker routes
// (docs/skyrim/formats/quest-records.md#objective-targets).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// Every worldspace by editor ID and FormID, and the parent each one names.
nonisolated public struct WorldspaceTree: Sendable {
    let editorIDs: [FormID: String]
    let formIDs: [String: FormID]
    let parents: [String: String]
    /// Parents inside parents stop here, so a loop in bad data cannot hang.
    static let depth = 8

    public init(editorIDs: [FormID: String], parents: [String: String]) {
        self.editorIDs = editorIDs
        formIDs = Dictionary(editorIDs.map { ($1, $0) }) { first, _ in first }
        self.parents = parents
    }

    public func editorID(of world: FormID) -> String? {
        editorIDs[world]
    }

    public func formID(of world: String) -> FormID? {
        formIDs[world]
    }

    public func formID(ignoringCaseOf world: String) -> FormID? {
        formIDs[world] ?? formIDs.first { $0.key.lowercased() == world.lowercased() }?.value
    }

    /// The parent of the parent, up to the worldspace that has none: a city to Tamriel.
    public func topParent(of world: String) -> String {
        var current = world
        for _ in 0 ..< Self.depth {
            guard let parent = parents[current], parent != current else { break }
            current = parent
        }
        return current
    }
}

/// Who owns a door: an `NPC_` base or a faction, with the rank a member needs.
nonisolated public struct DoorOwner: Equatable, Sendable {
    public let owner: ReferenceKey
    public let requiredRank: Int32?

    /// The player's own `NPC_` base, which owns the player's houses.
    static let playerBase = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x7)

    public init(owner: ReferenceKey, requiredRank: Int32?) {
        self.owner = owner
        self.requiredRank = requiredRank
    }

    public var isPlayer: Bool {
        owner == Self.playerBase
    }
}

nonisolated extension PlacedRecordLookup {
    /// A later plugin's `WRLD` replaces an earlier one.
    public func worldspaceTree() -> WorldspaceTree {
        LoadOrderMaps(index: index).worldspaceTree()
    }

    /// The winning `WRLD` with this editor ID; nil when no plugin of the load order has it.
    public func worldspace(editorID: String) -> Worldspace? {
        worldspacesByName.value[editorID.lowercased()]
    }

    /// The door's own `XOWN`, or else the `XOWN` of the interior cell it stands in.
    public func owner(of door: TeleportDoorRecord) -> DoorOwner? {
        if let owner = door.reference.owner, !owner.isNull {
            return referenceKey(of: owner).map {
                DoorOwner(owner: $0, requiredRank: door.reference.ownerFactionRank)
            }
        }
        guard
            case let .interior(cellID) = door.space, let cell = cellRecord(cellID),
            let owner = cell.owner, !owner.isNull
        else { return nil }
        return referenceKey(of: owner).map {
            DoorOwner(owner: $0, requiredRank: cell.ownerFactionRank)
        }
    }

    /// The encounter zone of a door: its own `XEZN`, or else that of the CELL it stands in,
    /// or else its worldspace's. An exterior door stands in the grid cell at its position,
    /// because the record of a persistent one is under the worldspace's persistent CELL.
    public func encounterZone(of door: TeleportDoorRecord) -> EncounterZone? {
        guard let formID = entry(for: door.key)?.formID else { return nil }
        let link = door.reference.details.links["XEZN"]
            ?? encounterZone(aroundRecord: formID, at: door.reference.placement.position)
        return link.flatMap(encounterZoneRecord)
    }

    private func encounterZoneRecord(_ link: FormID) -> EncounterZone? {
        guard let found = index.record(withFormID: link), found.record.type == "ECZN" else {
            return nil
        }
        return attempt { try found.decode(EncounterZone.init(record:)) }
    }

    /// Whether an actor at `feet` that goes through `door` stays in its encounter zone, or its
    /// zone has the "Disable Combat Boundary" flag.
    public func keepsEncounterZone(
        through door: TeleportDoorRecord, from feet: SIMD3<Float>
    ) -> Bool {
        guard
            let near = entry(for: door.key)?.formID, let far = entry(for: door.destination),
            let arrival = far.placedReference?.placement.position
        else { return false }
        let own = encounterZone(aroundRecord: near, at: feet)
        return own == encounterZone(aroundRecord: far.formID, at: arrival)
            || own.flatMap(encounterZoneRecord)?.flags.contains(.disablesCombatBoundary) == true
    }

    /// Whether the zone of a placed actor, of its editor cell, or of that cell's worldspace has
    /// the "Never Resets" flag.
    public func isInZoneThatNeverResets(_ actor: RuntimeReferenceEntry) -> Bool {
        guard let placed = actor.placedActor else { return false }
        var links = [placed.details.links["XEZN"]]
        if let world = worldFormID(holding: actor.formID) {
            let square = CellCoordinate(containing: placed.placement.position)
            links.append(index.gridCell(ofWorld: world, at: square)?.encounterZone)
            links.append(worldspaceRecord(world)?.encounterZone)
        } else {
            links.append(cellFormID(holding: actor.formID).flatMap(cellRecord)?.encounterZone)
        }
        return links.contains { link in
            guard
                let link, let found = index.record(withFormID: link), found.record.type == "ECZN"
            else { return false }
            let zone = attempt { try found.decode(EncounterZone.init(record:)) }
            return zone?.flags.contains(.neverResets) == true
        }
    }

    /// The CELL record at `location`; `worldspace` is the editor ID of an exterior one's world.
    public func cellFormID(at location: CellSceneLocation, worldspace: String?) -> FormID? {
        switch location {
        case let .interior(cell): cell
        case let .exterior(square):
            worldspace.flatMap { self.worldspace(editorID: $0) }
                .flatMap { index.gridCell(ofWorld: $0.formID, at: square)?.formID }
        }
    }

    /// What decides the location of a cell, loaded or not.
    public func locationKey(at location: CellSceneLocation, worldspace: String?)
        -> CellLocationKey?
    {
        let world = worldspace.flatMap { self.worldspace(editorID: $0) }
        let cell = cellFormID(at: location, worldspace: worldspace).flatMap(cellRecord)
        guard cell != nil || world != nil else { return nil }
        let isInterior = cell?.isInterior == true
        return CellLocationKey(
            location: location, locationLink: cell?.location,
            encounterZone: cell?.encounterZone ?? (isInterior ? nil : world?.encounterZone),
            ownerPluginName: FormIDResolver.loadOrderSpaceName,
            worldspace: isInterior ? nil : world?.formID
        )
    }

    /// The worldspace whose persistent cell `world` uses: itself, or its parent while the
    /// "use sky cell" flag is set.
    public func persistentCellWorld(of world: String) -> String {
        var current = world
        var visited: Set<String> = [world]
        while
            let record = worldspace(editorID: current), record.parentFlags.contains(.useSkyCell),
            let parent = record.parent.flatMap(worldspaceRecord)?.editorID,
            visited.insert(parent).inserted
        {
            current = parent
        }
        return current
    }

    private func encounterZone(aroundRecord formID: FormID, at position: SIMD3<Float>) -> FormID? {
        guard let world = worldFormID(holding: formID) else {
            return cellFormID(holding: formID).flatMap(cellRecord)?.encounterZone
        }
        let cell = index.gridCell(ofWorld: world, at: CellCoordinate(containing: position))
        return cell?.encounterZone ?? worldspaceRecord(world)?.encounterZone
    }

    /// The `FULL` name of a cell, loaded or not.
    public func name(ofCell formID: FormID) -> LString? {
        cellRecord(formID)?.name
    }

    func cellRecord(_ formID: FormID) -> Cell? {
        guard let found = index.record(withFormID: formID), found.record.type == "CELL" else {
            return nil
        }
        return attempt { try found.decode { try Cell(record: $0, localized: found.localized) } }
    }

    func worldspaceRecord(_ formID: FormID) -> Worldspace? {
        guard let found = index.record(withFormID: formID), found.record.type == "WRLD" else {
            return nil
        }
        return attempt {
            try found.decode { try Worldspace(record: $0, localized: found.localized) }
        }
    }

    /// The runtime key of a load-order FormID.
    public func referenceKey(of formID: FormID) -> ReferenceKey? {
        ReferenceKey.resolve(formID, using: resolver)
    }
}

nonisolated extension PlacedRecordLookup.LoadOrderMaps {
    /// Every worldspace, each as its last plugin writes it.
    var worldspaces: [(formID: FormID, record: Worldspace)] {
        var winners: [FormID: Worldspace] = [:]
        for plugin in index.plugins {
            guard let group = plugin.file.topGroup(of: "WRLD") else { continue }
            var skipped = SkippedRecords()
            for case let .record(record) in skipped.children(of: group)
                where record.type == "WRLD" && !record.isDeleted
            {
                guard
                    let world = attempt({
                        try plugin.decode {
                            try Worldspace(record: record, localized: plugin.localized)
                        }
                    }),
                    world.editorID != nil
                else { continue }
                winners[plugin.formID(of: record)] = world
            }
        }
        return winners.map { ($0.key, $0.value) }
    }

    func worldspacesByName() -> [String: Worldspace] {
        let named = worldspaces.compactMap { world in
            world.record.editorID.map { ($0.lowercased(), world.record) }
        }
        return Dictionary(named) { first, _ in first }
    }

    func worldspaceTree() -> WorldspaceTree {
        var editorIDs: [FormID: String] = [:]
        var parentIDs: [FormID: FormID] = [:]
        for (formID, world) in worldspaces {
            editorIDs[formID] = world.editorID
            parentIDs[formID] = world.parent
        }
        var parents: [String: String] = [:]
        for (world, parent) in parentIDs {
            guard let name = editorIDs[world], let parentName = editorIDs[parent] else { continue }
            parents[name] = parentName
        }
        return WorldspaceTree(editorIDs: editorIDs, parents: parents)
    }
}
