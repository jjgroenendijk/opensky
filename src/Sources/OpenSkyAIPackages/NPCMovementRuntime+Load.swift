// A load replaces the world: no walk, turn, ride, or resting place of the old one stays.

public import OpenSkyFormatsESM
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
        pathEnds = [:]
        ridden = [:]
        fallen = [:]
        slides = [:]
        parked = [:]
        pathOutcomes = []
        doorOrders = []
        pendingCharacterPushes = []
    }

    /// Drops one actor without a write. It then stands where the world state puts it.
    public mutating func drop(_ actor: ReferenceKey) {
        if let mover = movers.removeValue(forKey: actor) {
            onDrive?(NPCMover.WalkReads(owner: mover).stillDrive())
        }
        moverClocks.remove(actor)
        facings[actor] = nil
        pathEnds[actor] = nil
        ridden[actor] = nil
        fallen[actor] = nil
        slides[actor] = nil
        parked[actor] = nil
    }
}
