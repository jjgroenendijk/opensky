// The test before an NPC gets on its horse (docs/skyrim/world/npc-riding.md#the-test).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Where an actor stands, loaded or not.
struct ActorWhereabouts: Equatable {
    let point: SIMD3<Float>
    let space: SceneSpace

    /// Nil when the two are not in the same space.
    func distance(
        to other: ActorWhereabouts, sharesLand: (String, String) -> Bool
    ) -> Float? {
        switch (space, other.space) {
        case let (.worldspace(own), .worldspace(their)) where sharesLand(own, their): break
        case let (.interior(own), .interior(their)) where own == their: break
        default: return nil
        }
        return simd_distance(point, other.point)
    }
}

struct AIHorsesAdapter {
    let navigation: AINavigationAdapter
    let moves: AIPackageMovesAdapter
    let state: AIPackageStateAdapter

    func mountPackageActor(_ rider: ReferenceKey) -> ReferenceKey? {
        guard
            let horse = navigation.linkedHorse(of: rider), let candidate = candidate(horse, rider),
            case .mount = MountRules.decide(
                candidate,
                isRiding: navigation.game.vehicleWorld.vehicles.core.links[rider] != nil
            ),
            navigation.seat(rider, on: horse)
        else { return nil }
        return horse
    }

    /// Nil when the two are not in the same space.
    private func candidate(_ horse: ReferenceKey, _ rider: ReferenceKey) -> MountCandidate? {
        let game = navigation.game
        guard
            let distance = whereabouts(of: rider).flatMap({ own in
                whereabouts(of: horse).flatMap { their in
                    own.distance(to: their) {
                        game.streamer.placedRecords?.sharesLand($0, $1) ?? ($0 == $1)
                    }
                }
            })
        else { return nil }
        var candidate = MountCandidate()
        candidate.distance = distance
        candidate.isDead = state.packageActorActivity(horse) == .dead
        candidate.isRidden = game.vehicleWorld.vehicles.core.mounts.values.contains(horse)
        candidate.saddleBone = AINavigationAdapter.saddleBone
        // The race of an actor that is not loaded is not known here, and `XHOR` names a horse.
        candidate.hasHorseKeyword = game.magicWorld.actorValueHolder(for: horse).map {
            game.magicWorld.actorHasKeyword(ActorTypeKeyword.horse, on: $0)
        } ?? true
        return candidate
    }

    /// The horse can stand in a cell that is not loaded yet.
    private func whereabouts(of actor: ReferenceKey) -> ActorWhereabouts? {
        if
            let point = moves.packageActorPosition(actor),
            let space = moves.packageActorSpace(actor)
        {
            return ActorWhereabouts(point: point, space: space)
        }
        guard
            let now = navigation.game.scripts.bridge?.placement(of: actor),
            let space = SceneSpace(location: now.location, worldspace: now.worldspace)
        else { return nil }
        return ActorWhereabouts(point: now.state.transform.position, space: space)
    }
}
