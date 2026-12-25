// The packages of the actors no loaded cell holds, in a save
// (docs/skyrim/actors/unloaded-actors.md#new-game-enabling-and-saves).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

extension OffscreenSchedule {
    /// Where each actor is in its package and on its way.
    func savedRuns() -> [ReferenceKey: SavedPackageRun] {
        runs.compactMapValues { run in
            var saved = run.execution.runner.progress(of: run.execution.package)
            saved?.unloaded = SavedUnloadedRun(
                start: SavedPackagePlace(run.start), walk: run.walk.map(SavedPackageWalk.init),
                updatedAt: run.updatedAt, runs: run.runs
            )
            return saved
        }
    }

    /// The run a save left the actor in, or nil when the actor now has another package. An
    /// actor that has left the loaded cells since the load is further than the save.
    func resumed(
        _ package: ResolvedPackage, session: inout OffscreenTreeSession,
        world: any OffscreenScheduleWorld
    ) -> OffscreenRun? {
        let actor = session.actor
        guard
            let saved = waitingRuns.removeValue(forKey: actor.key),
            saved.package == package.package.formID,
            saved.unloaded != nil || runs[actor.key]?.execution.package != saved.package
        else { return nil }
        var run = OffscreenRun(
            execution: PackageOverrideExecution(
                package: package, fromSchedule: runtime?.hold(for: actor.key) == nil
            ),
            actor: actor, start: actor.place
        )
        if let unloaded = saved.unloaded {
            run.start = OffscreenPlace(unloaded.start)
            run.walk = unloaded.walk.map(OffscreenWalk.init)
            run.updatedAt = unloaded.updatedAt
            run.runs = unloaded.runs
        }
        session.start = run.start
        guard run.execution.runner.resume(saved, host: &session) else { return nil }
        if
            case let .points(points)? = run.walk?.path,
            !world.offscreenPathConnects(points, of: actor)
        {
            run.walk?.path = .wanted
        }
        // A search that had not run at the save is done now, so the walk goes on at once.
        if let walk = run.walk, walk.path == .wanted {
            run.walk?.path = world.offscreenPath(of: actor, to: walk.goal)
                .map { .points($0) } ?? .noRoute
        }
        _ = run.execution.runner.goOn(host: &session)
        noteCompleting(package, actor: actor.key)
        return run
    }
}

nonisolated extension SavedPackagePlace {
    fileprivate init(_ place: OffscreenPlace) {
        self.init(location: place.location, worldspace: place.worldspace, point: place.point)
        radius = place.radius
        heading = place.heading
        reference = place.reference.map {
            Reference(key: $0.key, kind: $0.kind.rawValue, endHeading: $0.endHeading)
        }
    }
}

nonisolated extension OffscreenPlace {
    /// A reference of a kind this build does not know counts as a plain one.
    fileprivate init(_ saved: SavedPackagePlace) {
        self.init(
            location: saved.location, worldspace: saved.worldspace, point: saved.point,
            radius: saved.radius
        )
        heading = saved.heading
        reference = saved.reference.map {
            PackagePlaceReference(
                key: $0.key, kind: PackagePlaceReference.Kind(rawValue: $0.kind) ?? .other,
                endHeading: $0.endHeading
            )
        }
    }
}

nonisolated extension SavedPackageWalk {
    fileprivate init(_ walk: OffscreenWalk) {
        var points: [Point] = []
        if case let .points(left) = walk.path {
            points = left.map {
                Point(place: SavedPackagePlace($0.place), isArrival: $0.isArrival)
            }
        }
        self.init(goal: SavedPackagePlace(walk.goal), radius: walk.radius, points: points)
    }
}

nonisolated extension OffscreenWalk {
    fileprivate init(_ saved: SavedPackageWalk) {
        self.init(to: OffscreenPlace(saved.goal), within: saved.radius)
        guard !saved.points.isEmpty else { return }
        path = .points(saved.points.map {
            OffscreenPathPoint(place: OffscreenPlace($0.place), isArrival: $0.isArrival)
        })
    }
}
