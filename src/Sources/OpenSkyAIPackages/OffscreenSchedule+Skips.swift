// The updates of the unloaded actors while time passes at once
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

/// One update of whole process levels after a skip. `clock` is the time after it.
struct OffscreenSkipPass {
    let skip: PackageTimeSkip
    let levels: [AIProcessLevel]
    let clock: GameClock
    let residents: Set<ReferenceKey>
    let context: ConditionContext
}

extension OffscreenSchedule {
    /// Each actor drops its path, and every level updates at once.
    func endRest() {
        for actor in runs.keys {
            runs[actor]?.walk = nil
        }
        lastUpdates = [:]
    }

    /// Updates every actor of the pass once, with no time budget. The paths they ask for are
    /// there at their next update.
    func run(_ pass: OffscreenSkipPass, world: any OffscreenScheduleWorld) {
        guard runtime != nil else { return }
        turn = AIProcessTurn()
        turnActors = [:]
        let actors = list(
            pass.levels, world: world, now: pass.clock.totalGameSeconds,
            residents: pass.residents, keepsLevels: true
        )
        let isLong = pass.skip.walkSeconds > PackageTimeSkip.longSeconds
        for listed in actors {
            var actor = listed
            if isLong, levels[actor.key] != .middleLow {
                startAtSkippedPackage(&actor, pass: pass, world: world)
            }
            guard choosePackage(for: actor, clock: pass.clock, context: pass.context)
            else { continue }
            runProcedures(
                of: actor, world: world, clock: pass.clock, context: pass.context,
                skip: pass.skip
            )
        }
        findPaths(world: world, budget: .infinity, spent: { 0 })
    }

    /// Puts the actor at the exact place of the last "Must Complete" package that started in
    /// the skipped time.
    private func startAtSkippedPackage(
        _ actor: inout OffscreenActor, pass: OffscreenSkipPass,
        world: any OffscreenScheduleWorld
    ) {
        guard register(actor) else { return }
        let packages = runtime?.startedPackages(
            for: actor.key, during: pass.skip.gameSeconds, clock: pass.clock,
            context: pass.context
        ) ?? []
        let places = packages.compactMap { package in
            var asking = actor
            asking.aliasQuest = aliasStacks[actor.key]?.owner(of: package.package.formID)
            return firstPlace(of: package, actor: asking, world: world)
        }
        guard var place = places.last else { return }
        place.heading = place.heading ?? actor.place.heading
        world.placeOffscreenActor(actor.key, at: place)
        actor.place = place
        runs[actor.key]?.walk = nil
        runs[actor.key]?.actor.place = place
    }
}
