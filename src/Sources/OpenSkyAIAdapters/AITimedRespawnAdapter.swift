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
        let settings = game.aiRecords.map { CellResetSettings.resolve(store: $0.gameSettings) }
            ?? .vanilla
        let departures = world.delta(for: .player)?.component(CellResetLedger.self)?
            .departures ?? [:]
        let loadedWorld = persistentWorld(of: game.streamer.worldspaceEditorID, lookup: lookup)
        for key in dead {
            guard
                let plugin = schedule.home(of: key), mayRespawn(key, plugin: plugin),
                let actor = OffscreenRoster.actor(
                    key, plugin: plugin, delta: world.delta(for: key)
                ),
                !isLoaded(actor.place, loadedWorld: loadedWorld, lookup: lookup),
                settings.isRespawnDue(
                    departedAt: bodyCell(of: actor, lookup: lookup)
                        .flatMap { departures[.interior($0)] },
                    now: hour, cleared: isCleared(key)
                ),
                !neverResets(plugin.entry, lookup: lookup)
            else { continue }
            game.scripts.bridge?.respawnActor(key)
        }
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

    private func bodyCell(of actor: OffscreenActor, lookup: PlacedRecordLookup) -> FormID? {
        let place = actor.place
        if
            let known = cache.bodyCells[actor.key], known.location == place.location,
            known.worldspace == place.worldspace
        {
            return known.cell
        }
        let cell = lookup.cellFormID(at: place.location, worldspace: place.worldspace)
        cache.bodyCells[actor.key] = OffscreenHomeCache.BodyCell(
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
