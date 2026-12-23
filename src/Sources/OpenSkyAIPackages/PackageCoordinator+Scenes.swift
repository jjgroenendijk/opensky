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
            return .notSimulated
        }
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
        let holds = runtime.override(for: actor)?.owner == owner
        runtime.clearOverride(
            owner: owner, actor: actor, clock: clock,
            context: world.packageConditionContext(clock: clock)
        )
        self.runtime = runtime
        guard holds else { return }
        leaveExecution(of: actor)
        updateMount(actor, rides: false)
    }

    public func isOverrideReplaced(owner: PackageOverrideOwner, actor: ReferenceKey) -> Bool {
        runtime?.actors[actor]?.replacedOwners.contains(owner) == true
    }
}
