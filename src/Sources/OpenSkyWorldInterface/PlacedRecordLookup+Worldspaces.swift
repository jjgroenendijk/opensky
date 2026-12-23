// Worldspace parents and door owners for quest marker routes
// (docs/skyrim/formats/quest-records.md#objective-targets).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldState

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
        let wanted = editorID.lowercased()
        return LoadOrderMaps(index: index).worldspaces
            .first { $0.record.editorID?.lowercased() == wanted }?.record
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
        guard let link, let found = index.record(withFormID: link), found.record.type == "ECZN"
        else { return nil }
        return attempt { try found.decode(EncounterZone.init(record:)) }
    }

    private func encounterZone(aroundRecord formID: FormID, at position: SIMD3<Float>) -> FormID? {
        guard let world = worldFormID(holding: formID) else {
            return cellFormID(holding: formID).flatMap(cellRecord)?.encounterZone
        }
        let cell = index.gridCell(ofWorld: world, at: CellCoordinate(containing: position))
        return cell?.encounterZone ?? worldspaceRecord(world)?.encounterZone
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
