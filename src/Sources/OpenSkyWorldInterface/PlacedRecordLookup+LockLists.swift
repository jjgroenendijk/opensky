// A cell's lock list, `XILL`: docs/skyrim/world/locks.md#cell-lock-lists.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated extension PlacedRecordLookup {
    /// Whether the interior has an owner of its own, else through its encounter zone.
    public func hasOwner(interiorCell cell: FormID) -> Bool {
        guard
            let found = index.record(withFormID: cell), found.record.type == "CELL",
            let decoded = attempt({
                try found.decode { try Cell(record: $0, localized: found.localized) }
            })
        else { return false }
        if decoded.owner != nil {
            return true
        }
        guard
            let link = decoded.encounterZone, let zone = index.record(withFormID: link),
            zone.record.type == "ECZN",
            let owner = attempt({ try zone.decode(EncounterZone.init(record:)) })?.owner
        else { return false }
        return !owner.isNull
    }

    /// The `NPC_` bases an interior cell's lock list names: the `NPC_` itself, or the direct
    /// members of a `FLST`. A list inside the list is not followed. Empty without a list.
    public func lockListActors(ofCell cell: FormID) -> Set<FormID> {
        guard
            let found = index.record(withFormID: cell), found.record.type == "CELL",
            let decoded = attempt({
                try found.decode { try Cell(record: $0, localized: found.localized) }
            }),
            decoded.isInterior, let list = decoded.extras.lockList,
            let named = index.record(withFormID: list), !named.record.isDeleted
        else { return [] }
        switch named.record.type {
        case "NPC_":
            return [list]
        case "FLST":
            let entries = attempt { try named.decode(FormList.init(record:)) }?.entries ?? []
            return Set(entries.compactMap(\.self).filter {
                index.record(withFormID: $0)?.record.type == "NPC_"
            })
        default:
            return []
        }
    }
}
