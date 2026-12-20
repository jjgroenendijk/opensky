// The factions, spells, and items a quest alias gives the reference in it, applied
// through the script bridge and the inventory (docs/skyrim/quests/state.md), and the cells
// an alias search walks
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldState

extension StoryWorldAdapter {
    func giveAliasData(_ changes: [QuestAliasDataChange]) {
        AliasGifts(host: self).giveAliasData(changes)
    }

    private func take(
        _ change: QuestAliasDataChange,
        through bridge: some PapyrusWorldStateBridgePort
    ) {
        for faction in change.factions {
            bridge.removeFromFaction(change.reference, faction: ReferenceKey(resolved: faction))
        }
        for spell in change.spells {
            bridge.removeSpell(ReferenceKey(resolved: spell), from: change.reference)
        }
    }
}

extension StoryWorldAdapter {
    /// Gives a quest alias its items.
    struct AliasGifts {
        let host: StoryWorldAdapter

        func giveAliasData(_ changes: [QuestAliasDataChange]) {
            let game = host.game
            guard let bridge = game.scripts.bridge else { return }
            for change in changes {
                if change.entered {
                    give(change, through: bridge)
                } else {
                    host.take(change, through: bridge)
                }
            }
        }

        func give(
            _ change: QuestAliasDataChange,
            through bridge: some PapyrusWorldStateBridgePort
        ) {
            let game = host.game
            for faction in change.factions {
                bridge.addToFaction(change.reference, faction: ReferenceKey(resolved: faction))
            }
            for spell in change.spells {
                bridge.addSpell(ReferenceKey(resolved: spell), to: change.reference)
            }
            for entry in change.items {
                guard let item = bridge.formIDResolver?.localFormID(of: entry.item)
                else { continue }
                _ = game.inventory.scriptItems.scriptAddItem(
                    item, count: entry.count, to: change.reference
                )
            }
        }
    }
}

extension StoryWorldAdapter {
    /// Each persistent reference's worldspace; interior ones are left out.
    static func persistentWorlds(of locations: LocationStore) -> [ReferenceKey: ResolvedFormID] {
        var worlds: [ReferenceKey: ResolvedFormID] = [:]
        for placement in locations.persistentPlacements {
            worlds[placement.key] = placement.worldspace
        }
        return worlds
    }

    /// Which references a quest alias search may pick, by the cells searched.
    enum SearchedCells {
        /// Limits `search` to the searched cells: the loaded references by the resident
        /// worldspace, the persistent ones by the worldspace whose persistent cell holds them.
        static func limit(
            _ search: inout QuestReferenceSearch, locations: LocationStore,
            residentWorldspace: String?, persistentWorlds: [ReferenceKey: ResolvedFormID]
        ) {
            let ranges = locations.worldspaceCellRanges
            let loaded = search.references
            let residentRange = residentWorldspace.flatMap(ranges.range(editorID:))
            search.isInSearchedCells = { key in
                isInRange(loaded[key], residentRange)
            }
            let persistent = search.persistent
            search.isInSearchedCellsOutside = { key in
                isInRange(
                    persistent?[key],
                    persistentWorlds[key].flatMap { ranges.byWorldspace[$0] }
                )
            }
        }

        /// With no range or no position the reference is not limited.
        private static func isInRange(
            _ entry: RuntimeReferenceEntry?, _ range: WorldspaceCellRange?
        ) -> Bool {
            guard
                let range,
                let position = entry?.placedReference?.placement.position
                ?? entry?.placedActor?.placement.position
            else { return true }
            return range.contains(position)
        }
    }
}

/// The searched references outside the loaded area. The persistent references and the
/// worldspace ranges come from the load order, so the list is built once per session.
@MainActor
final class SearchedOutside {
    private var built: [ReferenceKey]?

    func keys(of search: QuestReferenceSearch) -> [ReferenceKey]? {
        if let built {
            return built
        }
        built = search.outsideLoadedArea()?.searchedReferences()
        return built
    }
}
