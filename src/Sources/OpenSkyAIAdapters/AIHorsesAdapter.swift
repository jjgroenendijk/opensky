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

    func mountPackageActor(
        _ rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> ReferenceKey? {
        guard
            let horse = horse(for: rider, claimed: claimed), navigation.seat(rider, on: horse)
        else { return nil }
        return horse
    }

    func seatPackageActor(_ rider: ReferenceKey, onSaved mount: ReferenceKey) -> Bool {
        guard
            navigation.game.scripts.bridge?.placement(of: mount) != nil,
            state.packageActorActivity(mount) != .dead
        else { return false }
        return navigation.seat(rider, on: mount)
    }

    /// Nil also when the rider is not loaded, because then no clip can play.
    func packageMountPlace(
        for rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> PackageMountPlace? {
        guard
            isLoaded(rider), let horse = horse(for: rider, claimed: claimed),
            let place = navigation.game.vehicleWorld.boardingPlace(on: horse)
        else { return nil }
        return PackageMountPlace(mount: horse, point: place.position, zones: zones(along: horse))
    }

    private func zones(along horse: ReferenceKey) -> [NavigationAvoidZone] {
        guard
            let pose = navigation.game.vehicleWorld.vehiclePose(of: horse),
            let half = navigation.game.streamer.npcBodyHalfExtents?(horse)
        else { return [] }
        let size = (half + half) * pose.scale
        return PackageMountPlace.zones(
            at: pose.position, heading: pose.rotation.z, boxSize: SIMD2(size.x, size.y)
        )
    }

    /// The linked horse, or without a link the first loaded horse the rider owns, when that one
    /// passes the test.
    private func horse(for rider: ReferenceKey, claimed: Set<ReferenceKey>) -> ReferenceKey? {
        guard navigation.game.vehicleWorld.vehicles.core.links[rider] == nil else { return nil }
        let horse = navigation.horseLink(of: rider) == nil
            ? ownHorse(of: rider, claimed: claimed) : navigation.linkedHorse(of: rider)
        guard
            let horse, !claimed.contains(horse),
            case .mount = MountRules.decide(candidate(horse, rider), isRiding: false)
        else { return nil }
        return horse
    }

    private func isLoaded(_ actor: ReferenceKey) -> Bool {
        navigation.game.streamer.npcTransform(for: actor) != nil
    }

    private func ownHorse(of rider: ReferenceKey, claimed: Set<ReferenceKey>) -> ReferenceKey? {
        guard isLoaded(rider) else { return nil }
        let loaded = navigation.game.streamer.residentActorEntries()
        return ownHorse(of: rider, among: loaded.map(\.key), claimed: claimed)
    }

    func ownHorse(
        of rider: ReferenceKey, among loaded: [ReferenceKey], claimed: Set<ReferenceKey>
    ) -> ReferenceKey? {
        let game = navigation.game
        return loaded.first { horse in
            guard
                horse != rider, !claimed.contains(horse), game.crime.owns(rider, horse),
                let candidate = candidate(horse, rider)
            else { return false }
            return candidate.hasHorseKeyword && !candidate.isRidden
                && candidate.distance <= MountRules.maximumMountDistance
        }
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
