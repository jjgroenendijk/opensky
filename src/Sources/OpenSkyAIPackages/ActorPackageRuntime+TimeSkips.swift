// The packages that put a Low actor at their place after a long skip
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated extension ActorPackageRuntime {
    /// Every actor picks its package now, as after a rest.
    mutating func pickAgain(clock: GameClock, context: () -> ConditionContext) {
        for actor in actors.keys.sorted() where !isSuspended(actor) {
            reevaluate(actor: actor, clock: clock, context: context())
        }
    }

    /// The "Must Complete" packages that started in the skipped time, in the order of their
    /// starts, without the present package. Their conditions pass now.
    func startedPackages(
        for actor: ReferenceKey, during seconds: Double, clock: GameClock,
        context: ConditionContext
    ) -> [ResolvedPackage] {
        guard let state = actors[actor], !state.holdsScenePackage else { return [] }
        var context = context
        context.subject = actor
        context.clock = clock
        let present = state.current?.package.formID
        var started: [(start: Double, package: ResolvedPackage)] = []
        for id in state.allPackages where id != present {
            guard
                let package = attempt({ try store.resolve(id) }), mustComplete(package),
                let start = package.package.schedule.lastStart(before: clock, within: seconds),
                passesConditions(package, context: &context)
            else { continue }
            started.append((start, package))
        }
        return started.enumerated().sorted { left, right in
            (left.element.start, left.offset) < (right.element.start, right.offset)
        }.map(\.element.package)
    }
}
