// The player's recent blows on friendly actors in a save, as the seconds since each. The
// game keeps those of the last 10 seconds
// (docs/skyrim/scripting/condition-functions-world.md#friendly-hits).

import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldState

@MainActor
enum RuntimeStateFriendlyHitsSave {
    /// Blows half a second apart for ten seconds fill at most this many slots.
    private static let slots = 20

    private static func name(_ slot: Int) -> String {
        "engine:friendlyHit\(slot)"
    }

    /// An actor whose blows are all forgotten loses the slots of an earlier save.
    static func store(_ ages: [ReferenceKey: [Double]], in store: any WorldStateStorePort) {
        for actor in ages.keys.sorted() {
            write(ages[actor] ?? [], of: actor, in: store)
        }
    }

    /// Takes the blows out of the store, where they would only go stale.
    static func take(from store: any WorldStateStorePort) -> [ReferenceKey: [Double]] {
        var ages: [ReferenceKey: [Double]] = [:]
        for actor in store.sortedDirtyKeys() {
            guard let state = store.component(ScriptedReferenceState.self, for: actor)
            else { continue }
            let saved = (0 ..< slots).compactMap { state.value(name($0)).map(Double.init) }
            guard !saved.isEmpty else { continue }
            ages[actor] = saved
            write([], of: actor, in: store)
        }
        return ages
    }

    private static func write(
        _ ages: [Double], of actor: ReferenceKey, in store: any WorldStateStorePort
    ) {
        let old = store.component(ScriptedReferenceState.self, for: actor)
        var state = old ?? ScriptedReferenceState()
        for slot in 0 ..< slots {
            state.setValue(name(slot), slot < ages.count ? Float(ages[slot]) : nil)
        }
        guard state != old else { return }
        if state.isEmpty {
            store.reset(ScriptedReferenceState.componentKind, for: actor)
        } else {
            store.set(state, for: actor)
        }
    }
}
