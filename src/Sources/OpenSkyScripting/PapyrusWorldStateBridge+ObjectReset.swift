// Papyrus `Reset` on a reference that is not an actor. See docs/skyrim/physics/traps.md#reset.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PapyrusWorldStateBridge {
    /// Gives a container its contents of the record back and moves the object it to its editor
    /// place, or to
    /// the position of `target`. Its script variables stay.
    ///
    /// - Returns: false when the world refuses the reset.
    func resetObject(
        _ key: ReferenceKey, to target: ReferenceKey?, through trapWorld: any PapyrusTrapWorldBridge
    ) -> Bool {
        if
            let entry = ports.references?.referenceEntry(key: key)
            ?? ports.references?.pluginPlacement(of: key)?.entry
        {
            trapWorld.resetContents(of: entry)
        }
        guard target == nil, let plugin = ports.references?.pluginPlacement(of: key) else {
            return trapWorld.resetReference(key, to: target)
        }
        // Only a persistent object goes back to an editor cell that is not loaded.
        guard plugin.entry.isPersistent || world?.attachedByCell[plugin.home] != nil else {
            return true
        }
        let current = placement(of: key)
        guard trapWorld.resetReference(key, to: nil) else { return false }
        if let current, current.location != plugin.home || current.worldspace != plugin.worldspace {
            relocate(key, to: plugin.home, worldspace: plugin.worldspace)
        }
        return true
    }
}
