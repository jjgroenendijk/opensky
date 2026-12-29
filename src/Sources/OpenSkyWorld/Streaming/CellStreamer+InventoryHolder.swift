// The inventory holder of a loaded reference.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CellStreamer.ResidentSteps {
    /// The holder of the player, a resident actor, or a placed container; nil for anything else.
    public func inventoryHolder(of key: ReferenceKey) -> InventoryHolder? {
        if key == .player {
            return .player
        }
        guard let entry = referenceEntry(key: key) else { return nil }
        let cell = cellLocation(of: key)
        if let actor = entry.placedActor {
            return .resident(key, base: actor.base, cell: cell)
        }
        guard
            let base = entry.placedReference?.base,
            streamer.placedRecords?.recordType(ofBase: base) == "CONT"
        else { return nil }
        return InventoryHolder(key: key, owner: .container(base: base), cell: cell)
    }
}

extension InventoryHolder {
    /// A resident actor's holder: it owns what its base record gives it.
    static func resident(
        _ key: ReferenceKey, base: FormID, cell: CellSceneLocation?
    ) -> InventoryHolder {
        InventoryHolder(key: key, owner: .actor(base: base), cell: cell)
    }
}
