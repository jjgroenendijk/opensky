// The running state a save keeps beside the world state: the idle each actor plays,
// its behaviour graph,
// the scripted moves, the sequences that scripts play, the social timers, and the scene clock.
// Each lives in its coordinator while the game runs. A save writes it into the store just before
// the snapshot, and a load takes it back out (docs/opensky/saves/runtime-state.md#save-and-load).

import OpenSkyActorsInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `RuntimeStateRunningStateSave` reads from the session.
@MainActor
public protocol RuntimeStateRunningStateHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var dialogue: any DialoguePort { get }
    var idleWorld: any IdleWorldPort { get }
    var nodeControllers: any NodeControllerPort { get }
    var player: any PlayerPort { get }
    var scripts: any ScriptPort { get }
    var storyManager: any StoryManagerPort { get }
    var storyWorld: any StoryWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

@MainActor
public enum RuntimeStateRunningStateSave {
    /// Replaces the saved components with what the coordinators hold now.
    public static func store(from game: any RuntimeStateRunningStateHost) {
        let store = game.worldState
        replace(with: game.idleWorld.idles.savedIdlePlays(), in: store)
        var graphs = game.actorGraphWorld.graphs.savedGraphs()
        graphs[.player] = game.player.savedGraphs()
        replace(with: graphs, in: store)
        replace(with: game.scripts.bridge?.savedTranslations() ?? [:], in: store)
        replace(with: game.nodeControllers.savedSequences(), in: store)
        let social = game.storyManager.social.state.saved(now: game.storyWorld.sceneSeconds)
        replace(with: social, in: store)
        markSceneClock(game.storyWorld.sceneSeconds, in: store)
    }

    /// Notes the scene clock on each playing scene, whose start times count on it.
    static func markSceneClock(_ now: Double, in store: any WorldStateStorePort) {
        for (key, scene) in scenes(in: store) {
            var scene = scene
            scene.savedAt = now
            store.set(scene, for: key)
        }
    }

    /// A save is always from after the start-game pass, so one that keeps no mark gets it.
    static func markStartGamePass(in store: any WorldStateStorePort) {
        guard store.component(StoryManagerState.self, for: .player) == nil else { return }
        var state = StoryManagerState()
        state.isNewGamePassDone = true
        store.set(state, for: .player)
    }

    /// Moves each loaded scene's times to the clock of this session.
    static func rebaseScenes(to now: Double, in store: any WorldStateStorePort) {
        for (key, scene) in scenes(in: store) {
            store.set(scene.rebased(to: now), for: key)
        }
    }

    /// Hands the saved components to the coordinators and clears them from the store,
    /// where they would only go stale.
    public static func restore(into game: any RuntimeStateRunningStateHost) {
        let store = game.worldState
        game.actorGraphWorld.graphs.saveLoaded()
        game.player.saveLoaded()
        // Before the idles, whose events follow the state of the graph.
        var graphs = take(SavedActorGraphs.self, from: store)
        game.player.restoreGraphs(graphs.removeValue(forKey: .player))
        game.actorGraphWorld.graphs.restoreGraphs(graphs)
        game.idleWorld.idles.restoreIdlePlays(take(SavedIdlePlay.self, from: store))
        game.scripts.bridge?.restoreTranslations(take(SavedTranslation.self, from: store))
        game.nodeControllers.restoreSequences(take(SavedObjectSequence.self, from: store))
        let social = take(SavedSocialState.self, from: store)
        game.storyManager.social.restore(SocialState(
            saved: social, now: game.storyWorld.sceneSeconds
        ))
        rebaseScenes(to: game.storyWorld.sceneSeconds, in: store)
        game.dialogue.endCommentWait()
        clearCriticalStages(in: store)
    }

    /// A living actor loses its critical stage on a load; a dead one keeps it
    /// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
    static func clearCriticalStages(in store: any WorldStateStorePort) {
        for key in store.sortedDirtyKeys() {
            guard
                let delta = store.delta(for: key),
                var state = delta.component(ScriptedReferenceState.self),
                state.value(ScriptedStateName.criticalStage) != nil,
                delta.component(ActorDeathState.self)?.isDead != true
            else { continue }
            state.setValue(ScriptedStateName.criticalStage, nil)
            if state.isEmpty {
                store.reset(ScriptedReferenceState.componentKind, for: key)
            } else {
                store.set(state, for: key)
            }
        }
    }

    private static func scenes(
        in store: any WorldStateStorePort
    ) -> [(key: ReferenceKey, state: SceneRuntimeState)] {
        store.sortedDirtyKeys().compactMap { key in
            store.component(SceneRuntimeState.self, for: key).map { (key, $0) }
        }
    }

    static func replace<Component: WorldStateComponent>(
        with values: [ReferenceKey: Component], in store: any WorldStateStorePort
    ) {
        for key in store.sortedDirtyKeys()
            where values[key] == nil && store.component(Component.self, for: key) != nil
        {
            store.reset(Component.componentKind, for: key)
        }
        for key in values.keys.sorted() {
            if let value = values[key] {
                store.set(value, for: key)
            }
        }
    }

    static func take<Component: WorldStateComponent>(
        _ type: Component.Type, from store: any WorldStateStorePort
    ) -> [ReferenceKey: Component] {
        var taken: [ReferenceKey: Component] = [:]
        for key in store.sortedDirtyKeys() {
            guard let value = store.component(type, for: key) else { continue }
            taken[key] = value
            store.reset(Component.componentKind, for: key)
        }
        return taken
    }
}
