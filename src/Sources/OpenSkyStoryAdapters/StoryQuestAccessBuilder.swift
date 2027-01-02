// The quest runtime's access to the world: where its alias searches look, and what a filled
// alias does (docs/skyrim/quests/alias-search.md).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Builds the quest runtime's access to the world, and the alias base reads it uses.
struct StoryQuestAccessBuilder {
    let owner: StoryWorldAdapter

    static func questAccess(
        of owner: StoryWorldAdapter,
        store: WorldStateStore, quests: QuestStore, locations: LocationStore?
    ) -> any QuestAccess {
        var runtime = QuestRuntime(store: store, quests: quests, locations: locations)
        runtime.referenceSearch = referenceSearch(of: owner, store: store, locations: locations)
        runtime.referenceCreator = { [weak owner] creation in
            owner?.createQuestReference(creation)
        }
        runtime.aliasDataChanged = { [weak owner] changes in
            owner?.giveAliasData(changes)
        }
        runtime.aliasLocationObject = { [weak owner] location in
            owner?.game.scripts.bridge?.localFormID(of: ReferenceKey(resolved: location))
        }
        runtime.aliasBaseObject = { [weak owner] key in
            owner?.aliasBaseObject(of: key)
        }
        runtime.globalValue = { [weak owner] global in
            owner?.game.runtimeState.globalResolution().floatValue(for: global)
        }
        runtime.authoredGlobalValue = { [weak owner] global in
            GlobalResolution(defaults: owner?.game.runtimeState.globalStore)
                .floatValue(for: global)
        }
        return runtime
    }

    /// What comes from the load order is built here once; each search reads the rest anew.
    private static func referenceSearch(
        of owner: StoryWorldAdapter, store: WorldStateStore, locations: LocationStore?
    ) -> @MainActor () -> QuestReferenceSearch? {
        let persistent = locations.map {
            owner.frames.state.persistentReferences
                ?? RuntimeReferenceIndex(persistent: $0.persistentPlacements)
        }
        let worlds = locations.map(StoryWorldAdapter.persistentWorlds(of:)) ?? [:]
        let outside = locations.map(OutsideMemory.init(locations:))
        let deaths = outside.map { SavedDeaths(bases: $0.actorBases) }
        let searchedOutside = SearchedOutside()
        let listChanges = SpecialReferenceChanges()
        return { [weak owner] in
            guard let owner, var search = owner.questReferenceSearch() else { return nil }
            search.persistent = persistent
            if let locations {
                SearchedCells.limit(
                    &search, locations: locations,
                    residentWorldspace: owner.socialSearch.game.streamer.residentWorldspace,
                    persistentWorlds: worlds
                )
                search.searchedOutside = searchedOutside.keys(of: search)
            }
            search.isDestroyed = { StoryWorldAdapter.isDestroyed($0, in: store) }
            search.isLocationCleared = { [weak owner] location in
                owner?.game.scripts.bridge?.isClearedThisHour(location)
                    ?? StoryWorldAdapter.isCleared(location, in: store)
            }
            search.rolledObject = { [weak owner] in owner?.firstRoll(of: $0) }
            outside?.apply(to: &search, in: store)
            deaths?.apply(to: &search, in: store)
            addMemoryRules(to: &search, of: owner, listChanges: listChanges)
            return search
        }
    }

    /// The rules of an alias search that ask the live actors in memory.
    private static func addMemoryRules(
        to search: inout QuestReferenceSearch, of owner: StoryWorldAdapter,
        listChanges: SpecialReferenceChanges
    ) {
        let (scripts, world) = (owner.game.scripts, owner.socialSearch.game)
        search.isUnique = { [weak scripts] in scripts?.bridge?.isUnique($0) ?? true }
        search.isDueToRespawn = { [weak world] in
            world?.aiWorld.isDueToRespawn($0, asListEntry: false) ?? false
        }
        search.isListEntryDueToRespawn = { [weak world] in
            world?.aiWorld.isDueToRespawn($0, asListEntry: true) ?? false
        }
        search.specialReferenceChanges = { [weak world] in
            listChanges.changes(in: world?.streamer.placedRecords)
        }
    }

    /// The base of a reference, with a leveled actor resolved to the NPC that owns its name.
    func aliasBaseObject(of key: ReferenceKey) -> FormID? {
        guard key != .player else { return MenuRecordData.playerBase }
        let bridge = owner.game.scripts.bridge
        guard let base = bridge?.baseObject(of: key) else { return nil }
        guard let menus = bridge?.menus else { return base }
        return menus.storedNPC(of: key, base: base)
    }
}
