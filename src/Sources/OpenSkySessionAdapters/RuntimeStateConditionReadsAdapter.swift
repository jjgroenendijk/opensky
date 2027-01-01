import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySave
import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What `RuntimeStateConditionReadsAdapter` reads from the session.
@MainActor
public protocol RuntimeStateConditionReadsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var crime: any CrimePort { get }
    var factions: any FactionPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var perks: any PerkPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateConditionReadsAdapter {
    public let game: any RuntimeStateConditionReadsHost
    public let core: RuntimeStateCoreAdapter
    public let liveSeams: RuntimeStateLiveSeamsAdapter
}

extension RuntimeStateConditionReadsAdapter {
    /// `aliasQuest` stays nil, because a music condition belongs to no quest.
    /// The references hold the crosshair and every resident actor, so a
    /// combat-target run-on resolves.
    public func conditionContext(
        crosshair: RuntimeReferenceEntry?, globals: GlobalResolution, indexing: [ReferenceKey]
    ) -> ConditionContext {
        let quests = game.scripts.bridge?.questRuntime
        let references = references(crosshair: crosshair, indexing: indexing)
        var context = ConditionContext(
            globals: globals,
            quests: quests?.resolution() ?? .empty,
            aliases: quests?.aliasResolution() ?? .empty,
            clock: game.gameSession?.gameClock,
            references: references,
            subject: crosshair?.key,
            target: crosshair?.key
        )
        addSeams(to: &context)
        return context
    }

    /// Adds every view of the world. One condition list reads few of them, so each is built
    /// on its first read.
    func addSeams(to context: inout ConditionContext) {
        context.setDeferredActors { [core] in core.actorResolution() }
        context.setDeferred { [game] in
            game.magic.magicConditionResolution().lookingElsewhere { [game] key in
                UnloadedActor(key: key, streamer: game.streamer)?.magic(in: game.magic)
            }
        }
        context.setDeferred { [game] in game.crime.conditionResolution() }
        context.setDeferred { [game] in
            game.factions.conditionResolution().lookingElsewhere { [game] key in
                UnloadedActor(key: key, streamer: game.streamer)
                    .flatMap { game.factions.conditionProfile(of: $0.holder) }
            }
        }
        // An actor outside the loaded cells has no perks there, so no second lookup is needed
        // (docs/skyrim/scripting/condition-functions-unloaded.md).
        context.setDeferred { [game] in
            PerkConditionResolution(
                store: game.perks.runtime?.perks, sourcePlugin: FormIDResolver.loadOrderSpaceName
            ).lookingElsewhere { [game] in game.perks.ownership(of: $0) }
        }
        let places = ReferenceWhereabouts(game: game, core: core)
        context.setDeferred { [core] in
            var data = core.conditionData()
            data.unloadedPlaces = { places.unloadedPlace(of: $0) }
            return data
        }
        context.setDeferred { [game] in
            var detection = game.perception.perceptionResolution()
            detection.standings = { places.standing(of: $0) }
            return detection
        }
        liveSeams.addLiveSeams(to: &context)
    }

    private func references(
        crosshair: RuntimeReferenceEntry?, indexing: [ReferenceKey]
    ) -> RuntimeReferenceIndex {
        var entries = crosshair.map { [$0] } ?? []
        var seen = Set(entries.map(\.key))
        for key in game.actorWorld.combatActors().map(\.key) + indexing {
            guard
                !seen.contains(key),
                let entry = game.streamer.referenceEntry(key: key)
            else { continue }
            seen.insert(key)
            entries.append(entry)
        }
        // Of the references outside the loaded cells, only a persistent one is in memory.
        return RuntimeReferenceIndex(entries: entries).lookingElsewhere { [game] key in
            let entry = game.streamer.referenceEntry(key: key)
                ?? game.streamer.pluginPlacement(of: key)?.entry
            return entry?.isPersistent == true ? entry : nil
        }
    }
}
