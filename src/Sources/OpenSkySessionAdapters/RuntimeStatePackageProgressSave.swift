// Where each loaded actor is in its package, in a save
// (docs/skyrim/world/dragon-package-flight.md#the-cruise-start).

import OpenSkyFormatsESM
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `RuntimeStatePackageProgressSave` reads from the session.
@MainActor
public protocol RuntimeStatePackageProgressHost: AnyObject, SendableMetatype {
    var dragonFlight: any DragonFlightPort { get }
    var packages: any PackagePort { get }
    var worldState: any WorldStateStorePort { get }
}

@MainActor
enum RuntimeStatePackageProgressSave {
    /// Runs just before the snapshot. An actor that left its package since the last save loses
    /// the place that save gave it.
    static func store(from game: any RuntimeStatePackageProgressHost) {
        let runs = game.packages.savedRuns()
        let flights = game.dragonFlight.savedFlights()
        _ = take(from: game.worldState)
        for actor in Set(runs.keys).union(flights.keys).sorted() {
            game.worldState.set(
                PackageProgressState(run: runs[actor], flies: flights[actor]), for: actor
            )
        }
    }

    /// Runs after the packages of the replaced session ended.
    static func restore(into game: any RuntimeStatePackageProgressHost) {
        let saved = take(from: game.worldState)
        game.packages.resumeRuns(saved.compactMapValues(\.run))
        game.dragonFlight.resumeFlights(saved.compactMapValues(\.flies))
    }

    /// Takes the places out of the store, where they would only go stale.
    private static func take(
        from store: any WorldStateStorePort
    ) -> [ReferenceKey: PackageProgressState] {
        var saved: [ReferenceKey: PackageProgressState] = [:]
        for actor in store.sortedDirtyKeys() {
            guard let state = store.component(PackageProgressState.self, for: actor) else {
                continue
            }
            saved[actor] = state
            store.reset(.packageProgress, for: actor)
        }
        return saved
    }
}
