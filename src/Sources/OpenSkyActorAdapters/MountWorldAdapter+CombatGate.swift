// A ridden mount's start-combat gate (race flags 2 `0x10`) and the enemies a ridden
// dragon may fight on its own. See docs/skyrim/ai/aggro-radius.md.

import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface

extension MountWorldAdapter {
    /// The gate's facts for `key` while something rides it, else nil.
    public func riddenMountGate(of key: ReferenceKey) -> RiddenMountCombatGate? {
        let ridesPlayer = mounts.isActive && mounts.drive?.mount == key
        let rider = game.vehicleWorld.vehicles.core.mounts.first { $0.value == key }?.key
        guard ridesPlayer || rider != nil else { return nil }
        let holder = game.magicWorld.actorValueHolder(for: key)
        let race = MountDismountReads(game: game, candidateHost: candidateHost).race(of: key)
        var gate = RiddenMountCombatGate(
            hasHorseKeyword: holder.map {
                game.magicWorld.actorHasKeyword(ActorTypeKeyword.horse, on: $0)
            } ?? false,
            raceFlags: race.map { $0.details.properties?.behaviourFlags ?? [] },
            riderIsPlayer: ridesPlayer
        )
        gate.npcRider = rider == .player ? nil : rider
        if case .dismounting = mounts.phase, ridesPlayer {
            gate.riderGettingOff = true
        }
        gate.onFastTravelFlight = ridesPlayer && mounts.dragonOrders.isFlightMarked
        return gate
    }

    public func riddenMountMayStartCombat() -> Bool {
        mounts.drive.flatMap { riddenMountGate(of: $0.mount) }?.mayStartCombat ?? false
    }

    public func enemyCandidates() -> [ReferenceKey] {
        dragonRiding.enemyCandidates()
    }
}
