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

    func holdsScenePackage(_ actor: ReferenceKey) -> Bool {
        actors[actor]?.holdsScenePackage == true
    }

    /// The actor's scene package goes on here as it was in `other`.
    mutating func takeScenePackage(of actor: ReferenceKey, from other: Self?) {
        guard let state = other?.actors[actor], state.holdsScenePackage else { return }
        actors[actor]?.override = state.override
        actors[actor]?.current = state.current
        actors[actor]?.source = state.source
        actors[actor]?.replacedOwners = state.replacedOwners
    }
}
