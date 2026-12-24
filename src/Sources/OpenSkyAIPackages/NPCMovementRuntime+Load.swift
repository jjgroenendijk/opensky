// A load replaces the world: no walk, turn, ride, or resting place of the old one stays.

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension NPCMovementRuntime {
    /// Drops every actor without a write, because the place of the save is already the one to
    /// keep. Each actor then stands where the world state puts it.
    public mutating func dropAll() {
        for mover in movers.values {
            onDrive?(NPCMover.WalkReads(owner: mover).stillDrive())
        }
        movers = [:]
        moverClocks = NPCMoverClocks()
        facings = [:]
        ridden = [:]
        slides = [:]
        parked = [:]
        pathOutcomes = []
        doorOrders = []
        pendingCharacterPushes = []
    }
}
