// The picks a placed actor or container freezes when its cell loads
// (docs/skyrim/items/leveled-lists.md#leveled-actors).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated extension InventoryBaselineResolver {
    /// What `holder` rolls at `playerLevel`: the hops of its template chain, and each leveled
    /// list its container, outfits, carried items, and spells name. Nil when no record names
    /// a leveled list.
    public func frozenRoll(of holder: InventoryHolder, playerLevel: Int) -> FrozenLeveledRoll? {
        var frozen = FrozenLeveledRoll(playerLevel: playerLevel)
        guard let roll = roll(of: holder, frozen: frozen) else { return nil }
        switch holder.owner {
        case let .container(base):
            for entry in items.container(base)?.entries ?? [] {
                keep(entry.item, count: entry.count, roll: roll, in: &frozen.picks)
            }
        case let .actor(base):
            let templates = actors.rolling(roll)
            templates.keepLeveledHops(of: base, in: &frozen.picks)
            for (id, count) in actorEntries(of: base, templates: templates) {
                keep(id, count: count, roll: roll, in: &frozen.picks)
            }
        case .player, .generated:
            break
        }
        return frozen.picks.isEmpty ? nil : frozen
    }

    /// Every form an actor's outfits, carried items, and spells name, with its count.
    private func actorEntries(
        of base: FormID, templates: ActorTemplateResolver
    ) -> [(FormID, Int32)] {
        let resolved = attempt { try templates.resolve(base: base) }
        let worn = [resolved?.defaultOutfit.value, resolved?.sleepOutfit].compactMap(\.self)
            .flatMap { outfits[$0.rawValue]?.items ?? [] }
        let carried = attempt { try templates.resolveCarriedItems(base: base).value } ?? []
        let known = attempt { try templates.resolveSpells(base: base) }
        let racial = known?.race.value.flatMap { races[$0.rawValue]?.spells } ?? []
        return (worn + (known?.spells.value ?? []) + racial).map { ($0, 1) }
            + carried.map { ($0.item, $0.count) }
    }

    private func keep(
        _ id: FormID, count: Int32, roll: LeveledRoll, in kept: inout KeptLeveledPicks,
        depth: Int = 0, visiting: Set<UInt32> = []
    ) {
        guard
            depth < Self.maximumLeveledDepth, !visiting.contains(id.rawValue),
            let list = leveledItems[id.rawValue] ?? actors.leveledSpells[id.rawValue]
        else { return }
        let isSpellList = leveledItems[id.rawValue] == nil
        let picks = leveling.roll(list, count: count, by: roll)
        kept.keep(picks, of: id, count: count)
        for pick in picks {
            keep(
                pick.entry.reference, count: isSpellList ? 1 : pick.count, roll: roll,
                in: &kept, depth: depth + 1, visiting: visiting.union([id.rawValue])
            )
        }
    }
}
