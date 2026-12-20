// What the package flags change on the actor at each update: its sneak stance, and the
// owned cell rule (docs/skyrim/formats/packages.md#flags).

import OpenSkyAIPackages
import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AIPackageActsAdapter {
    public func setPackageActorSneaking(_ actor: ReferenceKey, sneaks: Bool) {
        game.actorGraphWorld.graphs.setSneaking(sneaks, for: actor)
    }

    /// The cell's owner is the actor's own base, or a faction in which the actor has at
    /// least the cell's needed rank.
    public func packageActorStandsInOwnedCell(_ actor: ReferenceKey) -> Bool {
        guard
            let location = game.streamer.cellLocation(of: actor),
            let ownership = game.streamer.residentScene(at: location)?.owner
        else { return false }
        if ownership.owner == game.streamer.referenceEntry(key: actor)?.placedActor?.base {
            return true
        }
        guard
            let bridge = game.scripts.bridge,
            let faction = bridge.referenceKey(forFormID: ownership.owner),
            case let rank?? = bridge.factionRank(of: actor, in: faction)
        else { return false }
        return Int32(rank) >= (ownership.requiredRank ?? 0)
    }
}
