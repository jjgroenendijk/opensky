// The seats a sandboxing actor may choose from: free, inside the sandbox's area, of a kind
// its package allows, and owned by no one else. See docs/skyrim/ai/sandbox.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

extension FurnitureCoordinator {
    /// One offer for each free seat; a bed or special furniture gives one offer in all.
    public func sandboxOffers(
        for actor: ReferenceKey, in request: SandboxSeatRequest
    ) -> [SandboxOffer] {
        guard isEnabled, let world else { return [] }
        let traits = world.furnitureActorTraits(actor)
        return world.residentFurniture().flatMap { furniture -> [SandboxOffer] in
            guard let seats = world.furnitureSeats(of: furniture) else { return [] }
            let isSpecial = world.furnitureIsSpecial(furniture)
            let admitted = seats.contains { $0.isEnabled && request.admits($0, isSpecial: isSpecial)
            }
            guard admitted, world.furnitureOwnerAllows(actor, furniture) else { return [] }
            let open = ledger.openSeats(in: furniture, seats: seats, actor: actor) { seat in
                request.admits(seat, isSpecial: isSpecial)
                    && FurnitureSeatLedger.admits(seat, traits: traits) {
                        world.furnitureActorHasKeyword(actor, $0)
                    }
            }
            let offers = open.map { index in
                SandboxOffer.seat(
                    furniture: furniture, index: index, animation: seats[index].animationType,
                    isSpecial: isSpecial
                )
            }
            let isBed = open.first.map {
                seats[$0].animationType == FurnitureSeat.sleepAnimation
            } ?? false
            return isSpecial || isBed ? Array(offers.prefix(1)) : offers
        }
    }

    /// Reserves the seat the actor picked. Nil when it is gone or taken by now.
    public func sandboxSeat(
        for actor: ReferenceKey, in furniture: ReferenceKey, index: Int
    ) -> PackageSeat? {
        guard
            isEnabled, let world, var seats = world.furnitureSeats(of: furniture),
            seats.indices.contains(index)
        else { return nil }
        for other in seats.indices where other != index {
            seats[other].isEnabled = false
        }
        let seat = ledger.reserve(
            in: furniture, seats: seats, actor: actor, traits: world.furnitureActorTraits(actor)
        ) { world.furnitureActorHasKeyword(actor, $0) }
        if let seat {
            holdsWithoutLimit(seat, actor: actor)
        }
        return seat
    }
}
