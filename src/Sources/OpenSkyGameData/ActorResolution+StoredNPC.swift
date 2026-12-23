// Which NPC a quest alias with "stores text" stores for an actor
// (docs/skyrim/quests/flags.md).

public import OpenSkyFormatsESM

nonisolated extension ActorTemplateResolver {
    /// The NPC a "stores text" alias stores: up from the rolled base while the NPC takes its
    /// base data from its template. Nil when that ends at a leveled list or at nothing.
    public func storedNPC(of base: FormID) -> FormID? {
        guard let rolled = leveledBase(of: base), rolled != base else { return base }
        var current = rolled
        var visited: Set<UInt32> = []
        while let npc = actors[current.rawValue], visited.insert(current.rawValue).inserted {
            guard npc.templateFlags.contains(.useBaseData) else { return current }
            guard let template = npc.template else { return nil }
            current = template
        }
        return nil
    }
}
