// Whether a container or an actor holds the item of a reference that the game still keeps.
// See docs/skyrim/scripting/condition-functions-world.md#reference-state.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct KeptItemReads {
    /// Weak, because a condition context can outlive the session.
    private weak var game: (any RuntimeStateReferenceMotionHost)?

    init(game: any RuntimeStateReferenceMotionHost) {
        self.game = game
    }

    func holds(_ holder: ReferenceKey, itemOf reference: ReferenceKey) -> Bool {
        guard
            let game,
            let copies = game.worldState.component(ItemCopyState.self, for: holder)?.copies
        else { return false }
        return copies.values.contains { $0.contains { $0.reference?.key == reference } }
            && isKept(reference, game)
    }

    /// Persistent, held by an alias, or used by a script. A drop makes a reference
    /// persistent, so one made in play counts.
    private func isKept(
        _ reference: ReferenceKey, _ game: any RuntimeStateReferenceMotionHost
    ) -> Bool {
        if case .generated = reference { return true }
        let entry = game.streamer.referenceEntry(key: reference)
            ?? game.streamer.pluginPlacement(of: reference)?.entry
        return entry?.isPersistent == true
            || game.scripts.bridge?.questRuntime?.aliasResolution().holds(reference) == true
            || game.scripts.runtime?.isUsedByScript(reference) == true
    }
}
