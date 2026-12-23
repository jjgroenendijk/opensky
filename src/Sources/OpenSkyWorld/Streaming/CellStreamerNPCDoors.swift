// The doors in the way of the walkers: which one stands in a walker's box, how far it is open,
// and the use a walker ordered. See docs/skyrim/ai/navigation.md#doors-on-the-path.

import OpenSkyAIPackages
import OpenSkyCells
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface

struct NPCDoorFrame {
    let streamer: CellStreamer

    /// Nil until the session can use doors: a walker then finds none.
    var hooks: NPCDoorHooks? {
        guard streamer.npcMovementState.useDoor != nil else { return nil }
        return NPCDoorHooks(
            doorIn: { [weak streamer] box in
                streamer.flatMap { NPCDoorFrame(streamer: $0).door(in: box) }
            },
            phase: { [weak streamer] door in
                streamer?.events.doorOpenState?(door).flatMap(NPCDoorPhase.init(rawValue:))
                    ?? .closed
            },
            mayUse: { [weak streamer] actor, door, isCombat in
                let rules = streamer?.npcMovementState.doorRules?(actor, [door], isCombat)
                return rules?.refused.contains(door) != true
            }
        )
    }

    /// The first door by FormID with a part in `box`, where its leaf is now.
    private func door(in box: OrientedCube) -> FormID? {
        streamer.collision.staticCollisionCandidates(overlapping: box.bounds)
            .filter { isPlainDoor($0.reference) && box.touches($0) }
            .map(\.reference)
            .min { $0.rawValue < $1.rawValue }
    }

    /// A door that leads nowhere else: neither a load door nor a random one.
    private func isPlainDoor(_ reference: FormID) -> Bool {
        streamer.residents.residentInteraction(reference: reference)?.action == .open
            && CellStreamer.Activation(streamer: streamer).activeDoor(reference: reference) == nil
    }

    /// Uses each door a walker ordered in the last frame, before that walker's next update.
    func useOrdered() {
        for order in streamer.actors.npcMovement.takeDoorOrders() {
            streamer.npcMovementState.useDoor?(order.actor, order.door)
        }
    }
}

extension CellStreamer.ActorSteps {
    /// Uses a door for an actor that found it in its way, without the activate action.
    public var npcUseDoor: ((ReferenceKey, FormID) -> Void)? {
        get { streamer.npcMovementState.useDoor }
        nonmutating set { streamer.npcMovementState.useDoor = newValue }
    }
}
