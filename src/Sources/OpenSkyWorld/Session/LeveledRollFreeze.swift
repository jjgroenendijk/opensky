// Freezes what each placed actor and container rolled from its leveled lists, when its
// cell joins the live world. It stays until the cell resets.
// See docs/skyrim/items/leveled-lists.md.

public import OpenSkyCells
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

@MainActor
public enum LeveledRollFreeze {
    /// Freezes what `roll` answers for each reference of `scene` that has no frozen roll
    /// yet. `roll` gets the player level an older save froze without the picks, and answers
    /// nil for a reference without a leveled list.
    /// - Returns: the keys whose player level it froze.
    @discardableResult
    public static func freeze(
        _ scene: CellScene, in store: WorldStateStore,
        roll: (RuntimeReferenceEntry, _ savedLevel: Int?) -> FrozenLeveledRoll?
    ) -> [ReferenceKey] {
        var frozen: [ReferenceKey] = []
        for entry in scene.references.sortedEntries() {
            let saved = store.frozenLeveledRoll(of: entry.key)
            guard
                saved?.picks.isEmpty ?? true, let new = roll(entry, saved?.playerLevel),
                let level = new.playerLevel
            else { continue }
            store.set(
                LeveledRollState(playerLevel: level, picks: new.picks),
                for: entry.key, in: scene.location
            )
            if saved?.playerLevel == nil {
                frozen.append(entry.key)
            }
        }
        return frozen
    }
}
