// A loaded actor that a script disables and enables again before its cell is rebuilt. Its AI
// starts anew: it picks its package again, and it starts at the package's place
// (docs/skyrim/world/furniture-instant-entry.md#an-exterior-cell-that-attaches).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What the actors that start anew leave behind.
struct PackageRestarts {
    var ended: [(actor: ReferenceKey, package: Package)] = []
    /// The packages of each actor before the restart, because a scene keeps its hold.
    var scenes: [ReferenceKey: ActorPackageRuntime] = [:]
}

extension PackageCoordinator {
    /// At the next update the loaded actor picks its package anew and starts at its place.
    public func startAnew(_ actor: ReferenceKey) {
        guard actor != .player, registeredActors[actor] != nil else { return }
        restarts.insert(actor)
    }
}

extension PackageCoordinator.FrameSteps {
    /// Takes the restarted actors out of the runtime, so this update sees them arrive.
    func endRestarts(
        residents: [ReferenceKey: FormID], runtime: inout ActorPackageRuntime, clock: GameClock
    ) -> PackageRestarts {
        var result = PackageRestarts()
        let actors = host.restarts.sorted()
            .filter { residents[$0] != nil && host.registeredActors[$0] != nil }
        host.restarts = []
        for actor in actors {
            result.scenes[actor] = runtime
            host.dropSteps(of: actor)
            if let seat = host.keptSeats.removeValue(forKey: actor) {
                host.world?.unseatPackageActor(actor, from: seat)
            }
        }
        host.instantEntries.actors.formUnion(actors)
        result.ended = depart(actors, runtime: &runtime, clock: clock)
        return result
    }
}
