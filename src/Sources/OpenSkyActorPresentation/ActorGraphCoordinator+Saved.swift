// What a save keeps of each actor's graph. A load starts every graph again, and one whose
// project still matches goes on from its saved state.

import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension ActorGraphCoordinator {
    /// The state of every running graph, and the states a save kept for actors that are not
    /// loaded yet.
    public func savedGraphs() -> [ReferenceKey: SavedActorGraphs] {
        var saved = waitingGraphs
        for (actor, entry) in running {
            saved[actor] = entry.instance.savedState.map {
                SavedActorGraphs(
                    project: entry.project.asset.projectPath, graphs: [$0],
                    motion: entry.shown.saved.union(entry.footing.saved)
                )
            }
        }
        return saved
    }

    /// Ends the graphs of the old session. Each actor takes its part when its graph starts.
    public func restoreGraphs(_ saved: [ReferenceKey: SavedActorGraphs]) {
        for (actor, entry) in running.sorted(by: { $0.key < $1.key }) where !entry.isLent {
            stop(actor)
        }
        lastVariables = [:]
        waitingGraphs = saved
    }

    /// Puts the saved part of `actor` in its new graph. A part that does not fit is dropped.
    func putSavedGraph(in entry: Running, of actor: ReferenceKey) {
        guard
            let saved = waitingGraphs.removeValue(forKey: actor),
            let graph = saved.graphs(for: entry.project.asset.projectPath, count: 1)?.first
        else { return }
        entry.instance.restore(graph)
        entry.shown = ActorGraphMotion(saved.motion)
        entry.footing = ActorFooting(saved.motion)
    }
}
