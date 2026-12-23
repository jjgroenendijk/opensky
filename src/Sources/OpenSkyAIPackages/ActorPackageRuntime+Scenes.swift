// The package a scene's action puts on an actor, and its way between the loaded and the
// unloaded actors (docs/skyrim/dialogue/scene-package-actions.md).

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated extension ActorPackageRuntime {
    /// Puts the first package of `override` that can run on the actor. When none can, the
    /// answer is false and the actor keeps what it has.
    mutating func takeOverride(
        _ override: PackageOverride, actor: ReferenceKey, clock: GameClock,
        context: ConditionContext
    ) -> Bool {
        var next = self
        next.setOverride(override, actor: actor, clock: clock, context: context)
        guard next.currentPackage(for: actor) != nil else { return false }
        self = next
        return true
    }
}
