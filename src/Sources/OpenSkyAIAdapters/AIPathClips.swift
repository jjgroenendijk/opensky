// The Path Start and Path End idles an actor may play at the ends of its path, read from its
// idle tree and sent to its graph (docs/skyrim/ai/path-animations.md).

import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
enum AIPathClips {
    static let pathStartAction = "ActionPathStart"
    static let pathEndAction = "ActionPathEnd"

    /// Every walker with a mover counts as at the highest process level: OpenSky moves only
    /// actors with 3D in the loaded cells.
    static func hooks(game: some AIPackageMovesHost & AIWorldHost) -> NPCPathClipHooks {
        NPCPathClipHooks(
            startClips: { [weak game] actor, motion in
                game.map { clips(pathStartAction, for: actor, motion: motion, game: $0) } ?? []
            },
            endClips: { [weak game] actor, motion in
                game.map { clips(pathEndAction, for: actor, motion: motion, game: $0) } ?? []
            },
            prepare: { [weak game] actor, event in
                guard
                    let graph = game?.actorGraphWorld.graphs.instance(of: actor),
                    let sets = graph.clipSets
                else { return .ready }
                return switch sets.prepareAhead(event, for: .turn, in: graph) {
                case .noSet: .missing
                case .loading: .loading
                case .ready: .ready
                }
            },
            release: { [weak game] actor in
                game?.actorGraphWorld.graphs.instance(of: actor)?.clipSets?.cancelAhead(.turn)
            },
            play: { [weak game] actor, event in
                game?.actorGraphWorld.graphs.raise(event, on: actor) ?? false
            }
        )
    }

    private static func clips(
        _ action: String, for actor: ReferenceKey, motion: ReferenceMotionFacts,
        game: some AIPackageMovesHost & AIWorldHost
    ) -> [NPCPathClip]? {
        let scale = game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
        return game.idleWorld.idles.loadedActionClips(action, for: actor, motion: motion)?
            .compactMap { clip in
                clip.travel.motion.map {
                    NPCPathClip(event: clip.event, track: ClipTrack($0, scale: scale))
                }
            }
    }
}
