// The Path Start idles a walker may play instead of a turn in place, read from its idle
// tree and sent to its graph (docs/skyrim/ai/static-pathing-patrols.md#start-moving-animation).

import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

@MainActor
enum AIStartMoves {
    static let pathStartAction = "ActionPathStart"

    /// Every walker with a mover counts as at the highest process level: OpenSky moves only
    /// actors with 3D in the loaded cells.
    static func hooks(game: some AIPackageMovesHost & AIWorldHost) -> NPCStartMoveHooks {
        NPCStartMoveHooks(
            clips: { [weak game] actor, motion in
                guard let game else { return [] }
                let scale = game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
                return game.idleWorld.idles.loadedActionClips(
                    pathStartAction, for: actor, motion: motion
                )?
                    .map { clip in
                        NPCStartMoveClip(
                            event: clip.event,
                            travel: SIMD2(clip.travel.travel.x, clip.travel.travel.y) * scale,
                            turn: clip.travel.turn, endSpeed: clip.travel.endSpeed * scale,
                            seconds: clip.travel.seconds
                        )
                    }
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
}
