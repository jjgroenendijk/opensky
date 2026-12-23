// What the fallback of a failed path asks the session: who talks, what the camera shows, and
// where the count is kept. See docs/skyrim/ai/failed-paths.md.

import OpenSkyAIPackages
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

enum AIPathFallbackHooks {
    /// The states of a save, handed on once after each load.
    private final class LoadedStates {
        private var restoreCount: Int?

        func take(from store: any WorldStateStorePort) -> [ReferenceKey: PathFailureState]? {
            guard restoreCount != store.restoreCount else { return nil }
            restoreCount = store.restoreCount
            let saved = store.sortedDirtyKeys().compactMap { key in
                store.component(PathFailureState.self, for: key).map { (key, $0) }
            }
            return Dictionary(uniqueKeysWithValues: saved)
        }
    }

    /// `renderer` is nil in a session without a picture.
    static func hooks(
        game: some AIWorldHosts, renderer: @escaping () -> Renderer?
    ) -> NPCPathFallbackHooks {
        let worldState = game.worldState
        let loaded = LoadedStates()
        return NPCPathFallbackHooks(
            isLoading: { [weak game] in game?.loadingScreens.isCovering ?? false },
            talker: { [weak game] in game?.dialogue.conversationSpeaker },
            holdsStill: { [weak game] actor in
                guard let game else { return false }
                return AIFrameSteps(hosts: game).guards.isDown(actor)
                    || game.idleWorld.idles.pairedAnimation(of: actor) != nil
            },
            leaveSeat: { [weak game] actor in
                game.map { AIFrameSteps(hosts: $0).seating.poses.leaveAtOnce(actor) }
            },
            isDrawn: { [weak game] actor in
                guard
                    let renderer = renderer(),
                    let entry = game?.streamer.referenceEntry(key: actor)
                else { return true }
                return renderer.shows(actor: entry.formID.rawValue)
            },
            camera: {
                renderer().map {
                    NPCFallbackCamera(
                        eye: $0.viewCamera.position, forward: $0.viewCamera.forward,
                        up: $0.viewCamera.up, frustum: $0.viewFrustum
                    )
                }
            },
            failures: { worldState.component(PathFailureState.self, for: $0) },
            setFailures: { actor, state, cell in
                if let state {
                    worldState.set(state, for: actor, in: cell)
                } else {
                    worldState.reset(.pathFailures, for: actor)
                }
            },
            takeLoaded: { loaded.take(from: worldState) }
        )
    }
}
