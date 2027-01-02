// What a save keeps of the player's two graphs. They go back once the graphs of the saved race
// run, which a load may still have to read.

import OpenSkyBehavior
public import OpenSkyWorldInterface

extension PlayerCoordinator {
    private var projectPath: String {
        graphProject ?? PlayerBehaviorGraph.characterProjectPath
    }

    private var instances: [BehaviorGraphInstance] {
        [graph?.instance, firstPersonGraph?.instance].compactMap(\.self)
    }

    public func savedGraphs() -> SavedActorGraphs? {
        if let waitingGraphs {
            return waitingGraphs
        }
        let graphs = instances.compactMap(\.savedState)
        guard !graphs.isEmpty, let bridge = world?.playerLocomotion else { return nil }
        return SavedActorGraphs(project: projectPath, graphs: graphs, motion: bridge.savedMotion)
    }

    /// Starts the graphs again. They take `saved` at the next drain point.
    public func restoreGraphs(_ saved: SavedActorGraphs?) {
        world?.playerLocomotion?.restartGraphs()
        waitingGraphs = saved
    }

    func putSavedGraphs() {
        guard
            let saved = waitingGraphs, graph != nil, wantedProject == graphProject,
            let bridge = world?.playerLocomotion else { return }
        waitingGraphs = nil
        let instances = instances
        guard let graphs = saved.graphs(for: projectPath, count: instances.count) else { return }
        for (instance, graph) in zip(instances, graphs) {
            instance.restore(graph)
        }
        bridge.restoredMotion = saved.motion
    }
}
