// The seat an NPC got up from stays its own for a few seconds, so a sandbox can send it back
// (docs/skyrim/ai/sandbox.md#a-centre-that-moves).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated struct KeptFurnitureSeat: Equatable, Sendable {
    let seat: PackageSeat
    var secondsLeft = Self.seconds

    /// Real seconds of unpaused play, from the end of the exit clip.
    static let seconds: Float = 5
}

extension FurnitureCoordinator {
    func keep(_ seat: PackageSeat, for actor: ReferenceKey) {
        guard actor != .player else { return }
        ledger.hold(seat, by: actor)
        keptSeats[actor] = KeptFurnitureSeat(seat: seat)
    }

    /// A seat the actor walks to or sits in again is held without a limit.
    func holdsWithoutLimit(_ seat: PackageSeat, actor: ReferenceKey) {
        if keptSeats[actor]?.seat == seat {
            keptSeats[actor] = nil
        }
    }

    /// Whether the actor sits in `seat`, walks to it, or still keeps it.
    public func holds(_ seat: PackageSeat, actor: ReferenceKey) -> Bool {
        ledger.holder(of: seat.furniture, index: seat.index) == actor
    }

    func runOutKeptSeats(by delta: Float) {
        for (actor, kept) in keptSeats where exits[actor] == nil {
            if kept.secondsLeft - delta <= 0 {
                keptSeats[actor] = nil
                ledger.release(kept.seat, by: actor)
            } else {
                keptSeats[actor]?.secondsLeft -= delta
            }
        }
    }
}
