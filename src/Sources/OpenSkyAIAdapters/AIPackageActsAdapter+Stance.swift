// What the package flags change on the actor at each update: its sneak stance
// (docs/skyrim/formats/packages.md#flags).

import OpenSkyAIPackages
public import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AIPackageActsAdapter {
    public func setPackageActorSneaking(_ actor: ReferenceKey, sneaks: Bool) {
        game.actorGraphWorld.graphs.setSneaking(sneaks, for: actor)
    }
}
