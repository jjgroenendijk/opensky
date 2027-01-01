// Dead persistent actors outside the loaded area come back by time, without the player
// (docs/skyrim/actors/timed-respawn.md).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
struct AITimedRespawnAdapter {
    let game: any AIPackageStateHost
    let schedule: AIOffscreenScheduleAdapter

    private var cache: OffscreenHomeCache {
        schedule.cache
    }

    func respawn(hour: Double) {
        let world = game.worldState
        let dead = schedule.roster().filter {
            world.delta(for: $0)?.component(ActorDeathState.self)?.isDead == true
        }
        guard !dead.isEmpty, let lookup = game.streamer.placedRecords else { return }
        let loadedWorld = persistentWorld(of: game.streamer.worldspaceEditorID, lookup: lookup)
        for key in dead {
            guard
                let plugin = schedule.home(of: key), mayRespawn(key, plugin: plugin),
                let actor = schedule.placed(key, plugin: plugin),
                !isLoaded(actor.place, loadedWorld: loadedWorld, lookup: lookup),
                isTimeOver(for: key, at: actor.place, hour: hour, cleared: isCleared(key)),
                !neverResets(plugin.entry, lookup: lookup)
            else { continue }
            game.scripts.bridge?.respawnActor(key)
        }
    }

    /// The test a quest alias makes, which leaves out neither an essential, a protected, nor a
    /// Start Dead actor (docs/skyrim/quests/alias-search.md#an-actor-that-is-due-to-respawn).
    /// A loaded actor is at the High level. The ref type list does not read the Respawn flag,
    /// and waits the longer time for an actor that is not in memory.
    func isDue(_ key: ReferenceKey, asListEntry: Bool) -> Bool {
        guard
            let lookup = game.streamer.placedRecords, let clock = game.gameSession?.gameClock,
            game.streamer.referenceEntry(key: key) == nil,
            let plugin = schedule.home(of: key), plugin.entry.placedActor != nil,
            asListEntry
            || game.scripts.bridge?.actorFlags(of: key)?.contains(.respawns) == true,
            !neverResets(plugin.entry, lookup: lookup)
        else { return false }
        let moved = game.worldState.delta(for: key)?.component(ReferenceRelocation.self)
        let place = OffscreenPlace(
            location: moved?.location ?? plugin.home,
            worldspace: moved.map(\.worldspace) ?? plugin.worldspace,
            point: .zero
        )
        return isTimeOver(
            for: key, at: place, hour: clock.totalGameSeconds / GameClock.secondsPerHour,
            cleared: isCleared(key) || (asListEntry && !plugin.entry.isPersistent)
        )
    }

    /// The time counts from the hour the cell with the body was left.
    private func isTimeOver(
        for key: ReferenceKey, at place: OffscreenPlace, hour: Double, cleared: Bool
    ) -> Bool {
        let settings = game.aiRecords.map { CellResetSettings.resolve(store: $0.gameSettings) }
            ?? .vanilla
        let departures = game.worldState.delta(for: .player)?.component(CellResetLedger.self)?
            .departures ?? [:]
        return settings.isRespawnDue(
            departedAt: game.streamer.placedRecords
                .flatMap { bodyCell(of: key, at: place, lookup: $0) }
                .flatMap { departures[.interior($0)] },
            now: hour, cleared: cleared
        )
    }

    private func mayRespawn(_ key: ReferenceKey, plugin: PluginPlacement) -> Bool {
        guard
            plugin.entry.placedActor?.startsDead == false,
            let flags = game.scripts.bridge?.actorFlags(of: key)
        else { return false }
        return flags.contains(.respawns) && flags.isDisjoint(with: [.essential, .protected])
    }

    /// The persistent cell of the last worldspace stays loaded while the player is in an
    /// interior entered from there.
    private func isLoaded(
        _ place: OffscreenPlace, loadedWorld: String, lookup: PlacedRecordLookup
    ) -> Bool {
        guard case .exterior = place.location else {
            return game.streamer.residentCellLocations.contains(place.location)
        }
        guard let world = place.worldspace else { return false }
        return persistentWorld(of: world, lookup: lookup).lowercased() == loadedWorld.lowercased()
    }

    private func persistentWorld(of world: String, lookup: PlacedRecordLookup) -> String {
        if let known = cache.persistentWorlds[world] {
            return known
        }
        let found = lookup.persistentCellWorld(of: world)
        cache.persistentWorlds[world] = found
        return found
    }

    private func bodyCell(
        of actor: ReferenceKey, at place: OffscreenPlace, lookup: PlacedRecordLookup
    ) -> FormID? {
        if
            let known = cache.bodyCells[actor], known.location == place.location,
            known.worldspace == place.worldspace
        {
            return known.cell
        }
        let cell = lookup.cellFormID(at: place.location, worldspace: place.worldspace)
        cache.bodyCells[actor] = OffscreenHomeCache.BodyCell(
            location: place.location, worldspace: place.worldspace, cell: cell
        )
        return cell
    }

    private func neverResets(_ entry: RuntimeReferenceEntry, lookup: PlacedRecordLookup) -> Bool {
        if let known = cache.neverResets[entry.key] {
            return known
        }
        let answer = lookup.isInZoneThatNeverResets(entry)
        cache.neverResets[entry.key] = answer
        return answer
    }

    private func isCleared(_ key: ReferenceKey) -> Bool {
        guard let location = game.aiRecords?.locationStore?.editorLocations[key] else {
            return false
        }
        return game.worldState.delta(for: ReferenceKey(resolved: location))?
            .component(ScriptedReferenceState.self)?.flag(ScriptedStateName.cleared) == true
    }
}
