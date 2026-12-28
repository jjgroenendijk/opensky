// The packages a scene's action gives an actor, loaded or not
// (docs/skyrim/dialogue/scene-package-actions.md).

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import OpenSkyWorldState

extension PackageCoordinator {
    /// Runs the packages ahead of the actor's schedule, or keeps them running.
    public func runOverride(
        _ override: PackageOverride, actor: ReferenceKey
    ) -> PackageOverrideProgress {
        guard var runtime, let world, let clock = world.packageClock else { return .notSimulated }
        guard registeredActors[actor] != nil else {
            return offscreen.runOverride(override, actor: actor, clock: clock) {
                world.packageConditionContext(clock: clock)
            }
        }
        guard !instantEntries.awaitsSession else { return .notSimulated }
        // A scene asks every frame; only a new override needs the costly context.
        if runtime.override(for: actor) != override {
            guard
                runtime.takeOverride(
                    override, actor: actor, clock: clock,
                    context: world.packageConditionContext(clock: clock)
                )
            else { return .done }
            self.runtime = runtime
        }
        syncExecution(actor)
        return executions[actor]?.isDone == true ? .done : .running
    }

    /// Hands the actor back to its schedule, when `owner` still holds it.
    public func clearOverride(owner: PackageOverrideOwner, actor: ReferenceKey) {
        guard var runtime, let world, let clock = world.packageClock else { return }
        guard registeredActors[actor] != nil else {
            offscreen.clearOverride(owner: owner, actor: actor, clock: clock, world: world)
            return
        }
        let holds = runtime.override(for: actor)?.owner == owner
        runtime.clearOverride(
            owner: owner, actor: actor, clock: clock,
            context: world.packageConditionContext(clock: clock)
        )
        self.runtime = runtime
        guard holds else { return }
        leaveExecution(of: actor)
    }

    public func isOverrideReplaced(owner: PackageOverrideOwner, actor: ReferenceKey) -> Bool {
        let holder = registeredActors[actor] != nil ? runtime : offscreen.runtime
        return holder?.actors[actor]?.replacedOwners.contains(owner) == true
    }
}

extension OffscreenSchedule {
    /// The package is on the actor at once; its steps run at the updates of the actor's
    /// level. An actor that no update has listed yet waits for its first one.
    func runOverride(
        _ override: PackageOverride, actor: ReferenceKey, clock: GameClock,
        context: () -> ConditionContext
    ) -> PackageOverrideProgress {
        guard var runtime, registered[actor] != nil else { return .notSimulated }
        if runtime.override(for: actor) != override {
            guard
                runtime.takeOverride(override, actor: actor, clock: clock, context: context())
            else { return .done }
            self.runtime = runtime
        }
        guard
            let run = runs[actor],
            run.execution.package == runtime.currentPackage(for: actor)?.package.formID
        else { return .running }
        return run.execution.isDone ? .done : .running
    }

    func clearOverride(
        owner: PackageOverrideOwner, actor: ReferenceKey, clock: GameClock,
        world: any PackageWorld
    ) {
        let holds = runtime?.override(for: actor)?.owner == owner
        if holds, let offscreenWorld = world as? any OffscreenScheduleWorld {
            dropRun(of: actor, world: offscreenWorld)
        }
        runtime?.clearOverride(
            owner: owner, actor: actor, clock: clock,
            context: world.packageConditionContext(clock: clock)
        )
    }
}
