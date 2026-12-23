// App side of `CellResetCoordinator`: answers its record questions from the load-order
// stores and runs it around the scripts' cell attach (docs/skyrim/world/cell-reset.md).

import OpenSkyCells
import OpenSkyFactions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyRuntimeState
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Builds the session's cell reset over the scope's world state.
enum GameSessionScopeCellReset {
    static func build(
        scope: GameSessionScope,
        provider: WorldDataStores,
        gameSession: GameSession,
        streamer: CellStreamer
    ) {
        let store = scope.worldState
        var queries = CellResetQueries()
        queries.respawns = Self.respawnPolicy(provider: provider)
        queries.neverResets = { scene in
            guard let zone = scene.encounterZone, let plugin = scene.ownerPluginName else {
                return false
            }
            return provider.rules.encounterZoneStore?.resolve(zone, fromPlugin: plugin)?
                .zone.flags.contains(.neverResets) ?? false
        }
        queries.ownZoneNeverResets = { entry in
            let links = entry.placedReference?.details.links ?? entry.placedActor?.details.links
            return links?["XEZN"].flatMap {
                provider.rules.encounterZoneStore?.resolve(
                    $0, fromPlugin: FormIDResolver.loadOrderSpaceName
                )
            }?.zone.flags.contains(.neverResets)
        }
        queries.inventoryWithQuestItem = { [weak scope] entry in
            guard let scope else { return nil }
            return Self.inventoryWithQuestItem(entry, scope: scope, provider: provider)
        }
        queries.isCleared = { [weak store] scene in
            guard
                let link = scene.locationLink, let plugin = scene.ownerPluginName,
                let location = provider.locationStore?.resolvedID(link, fromPlugin: plugin)
            else { return false }
            return store?.component(
                ScriptedReferenceState.self,
                for: ReferenceKey(resolved: location)
            )?
                .flag(ScriptedStateName.cleared) == true
        }
        let reset = CellResetCoordinator(
            store: store, settings: provider.rules.cellResetSettings, queries: queries
        ) { [weak gameSession] in gameSession?.gameTime.clock }
        gameSession.cellReset = reset
        // The prepare step hands its keys to the enqueue step of the same attach.
        var resetKeys: [ReferenceKey] = []
        let events = streamer.events
        events.onCellAttached.register(.resetPrepare) { [weak scope, weak reset] attachment in
            resetKeys = attachment.isFirstIntegration
                ? reset?.cellAttached(attachment.scene) ?? [] : []
            scope?.scripts.runtime?.lifecycle.prepareReset(of: resetKeys)
        }
        registerLeveledRolls(store: store, provider: provider, streamer: streamer) { resetKeys }
        registerBareActors(scope: scope, streamer: streamer)
        streamer.events.onCellAttached.register(.resetEnqueue) { [weak scope, weak reset] _ in
            scope?.scripts.runtime?.lifecycle.enqueueReset(of: resetKeys)
            for key in resetKeys {
                scope?.scripts.bridge?.removeAshPile(of: key)
                scope?.scripts.bridge?.checkLocation(afterRevivalOf: key)
            }
            for actor in reset?.takeResurrected() ?? [] {
                scope?.scripts.bridge?.countResurrection(of: actor.key, wasDead: actor.wasDead)
            }
            resetKeys = []
        }
        registerDetach(scope: scope, streamer: streamer)
    }

    /// The actors of a cell that leaves are no longer at the High level, so what they kept
    /// about others goes too (docs/skyrim/ai/hostility.md).
    private static func registerDetach(scope: GameSessionScope, streamer: CellStreamer) {
        streamer.events.onCellDetached.register(.reset) { [weak scope] location in
            guard let scope else { return }
            scope.gameSession?.cellReset?.cellDetached(location)
            scope.factions.dropAbsentObservers()
            scope.worldState.dropEyeTextures(in: location)
        }
    }

    /// Freezes the picks of each new or reset reference that rolls a leveled list, an actor
    /// a script placed in a loaded cell included. A reset one rolls again at a level its cell
    /// was not built with, so the cell rebuilds.
    private static func registerLeveledRolls(
        store: WorldStateStore, provider: WorldDataStores, streamer: CellStreamer,
        resetKeys: @escaping () -> [ReferenceKey]
    ) {
        guard let baselines = provider.inventoryBaselines else { return }
        let events = streamer.events
        events.onCellAttached.register(.leveledRolls) { [weak store, weak streamer] attachment in
            guard let store else { return }
            let location = attachment.scene.location
            let frozen = LeveledRollFreeze.freeze(attachment.scene, in: store) { entry, level in
                baselines.frozenRoll(
                    of: InventoryHolder(
                        key: entry.key, owner: Self.inventoryOwner(of: entry, baselines: baselines),
                        cell: store.delta(for: entry.key)?.cell ?? location
                    ),
                    playerLevel: level ?? baselines.leveling.playerLevel.level
                )
            }
            guard !Set(frozen).isDisjoint(with: resetKeys()) else { return }
            streamer?.runtimeStates.noteStateMutation(
                in: attachment.scene.location, sequence: store.nextJournalSequence
            )
        }
    }

    /// Dresses the actors of a new cell that wear nothing
    /// (docs/skyrim/items/inventory-equipment.md#when-the-routine-runs).
    private static func registerBareActors(scope: GameSessionScope, streamer: CellStreamer) {
        streamer.events.onCellAttached.register(.bareActors) { [weak scope] attachment in
            guard attachment.isFirstIntegration else { return }
            scope?.inventory.teammateTrades.dressBareActors(
                attachment.scene.references.sortedEntries()
                    .filter { $0.placedActor != nil }.map(\.key)
            )
        }
    }

    /// Nil when `entry` holds no item that a quest alias holds.
    private static func inventoryWithQuestItem(
        _ entry: RuntimeReferenceEntry, scope: GameSessionScope, provider: WorldDataStores
    ) -> ReferenceInventoryState? {
        let store = scope.worldState
        guard
            let baselines = provider.inventoryBaselines,
            let held = store.component(ReferenceInventoryState.self, for: entry.key)
        else { return nil }
        let questItems = scope.inventory.scriptItems.questItems
        guard held.stacks.contains(where: { questItems.contains($0.item) }) else { return nil }
        let holder = InventoryHolder(
            key: entry.key, owner: inventoryOwner(of: entry, baselines: baselines),
            cell: store.delta(for: entry.key)?.cell
        )
        return baselines.rerolled(
            held, of: holder, frozen: store.frozenLeveledRoll(of: entry.key)
        )
    }

    private static func inventoryOwner(
        of entry: RuntimeReferenceEntry, baselines: InventoryBaselineResolver
    ) -> InventoryOwner {
        if let actor = entry.placedActor {
            return .actor(base: actor.base)
        }
        guard let base = entry.placedReference?.base, baselines.items.container(base) != nil else {
            return .generated
        }
        return .container(base: base)
    }

    /// An actor or container respawns only with its base's respawn flag; any other
    /// reference, such as a door or a trap, always returns to its plugin state.
    private static func respawnPolicy(provider: WorldDataStores)
        -> (RuntimeReferenceEntry) -> Bool
    {
        let baselines = provider.inventoryBaselines
        return { entry in
            if let actor = entry.placedActor {
                return baselines?.actors.actors[actor.base.rawValue]?.flags
                    .contains(.respawns) ?? false
            }
            guard
                let base = entry.placedReference?.base,
                let container = baselines?.items.container(base) else { return true }
            return container.flags.contains(.respawns)
        }
    }
}
