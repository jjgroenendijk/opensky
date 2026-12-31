// The furniture seats every actor shares. A package or the player reserves a
// marker, sits in it, and stands up from it; the world places the actor, plays its
// idles, and tells the scripts. See docs/skyrim/world/furniture.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// What the furniture coordinator reads from the world and asks of it. The app answers it.
@MainActor
public protocol FurnitureWorld: AnyObject {
    /// The seats of a loaded furniture reference, in marker order; nil when it is not loaded.
    func furnitureSeats(of furniture: ReferenceKey) -> [FurnitureSeat]?
    func furnitureActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>?
    /// Whether the actor's base has the keyword (`KWDA`).
    func furnitureActorHasKeyword(_ actor: ReferenceKey, _ keyword: FormID) -> Bool
    func furnitureActorTraits(_ actor: ReferenceKey) -> FurnitureActorTraits
    /// A crafting station or other furniture a sandbox uses only with Allow Special Furniture.
    func furnitureIsSpecial(_ furniture: ReferenceKey) -> Bool
    /// False when someone other than the actor or its faction owns the furniture.
    func furnitureOwnerAllows(_ actor: ReferenceKey, _ furniture: ReferenceKey) -> Bool
    /// Sets the actor on the seat, starts its entry idle, and tells the scripts.
    func placeSeated(_ actor: ReferenceKey, in occupancy: FurnitureOccupancy)
    /// Tells the scripts, and starts the idle of `exit`. With nil the actor's graph
    /// already left its furniture state.
    func placeStanding(
        _ actor: ReferenceKey, from occupancy: FurnitureOccupancy, exit: FurnitureExit?
    )
    /// Starts the quick exit idle once more, for an actor hit while it gets off.
    func repeatExit(of actor: ReferenceKey)
    /// Whether the actor's exit idle still loads; it stays on the seat until it plays.
    func furnitureExitIsLoading(_ actor: ReferenceKey) -> Bool
    /// The root motion of the entry or exit clip the actor plays now, if it has one.
    func furnitureMotion(of actor: ReferenceKey) -> FurnitureMotionSample?
    /// Whether the actor gets on or off its furniture now, as `readyToSit` or `readyToStand`.
    func furnitureChange(of actor: ReferenceKey) -> FurnitureUse.SitState?
    /// Takes the actor off its furniture with no exit clip.
    func takeOffFurniture(_ actor: ReferenceKey)
    /// Sets the actor's root on its way into, on, or out of a seat.
    func moveFurnitureActor(_ actor: ReferenceKey, to pose: FurniturePose)
    /// The exit is over: the actor stands at `pose` and walks again.
    func finishStanding(_ actor: ReferenceKey, at pose: FurniturePose)
    /// The loaded furniture references.
    func residentFurniture() -> [ReferenceKey]
    /// Turns the seated player's first-person view to `yaw` radians.
    func turnSeatedPlayerView(toYaw yaw: Float)
}

@MainActor
public final class FurnitureCoordinator {
    public internal(set) var ledger = FurnitureSeatLedger()
    public private(set) var occupancies: [ReferenceKey: FurnitureOccupancy] = [:]
    /// Actors whose exit clip still carries them out of the seat they left.
    public private(set) var exits: [ReferenceKey: FurnitureOccupancy] = [:]
    /// Seated actors that an entry clip still moves.
    private var entering: Set<ReferenceKey> = []
    /// Where a seated actor's root is after an idle played over the seat moved it.
    public private(set) var displaced: [ReferenceKey: FurniturePose] = [:]
    /// The launcher switch. Off, no actor sits down; an actor already seated may still stand.
    public var isEnabled = true
    /// `Game.SetSittingRotation`, in degrees. It lasts until the player stands up.
    public private(set) var sittingRotation: Float = 0
    /// The seat each NPC got up from, while it keeps it.
    var keptSeats: [ReferenceKey: KeptFurnitureSeat] = [:]
    /// The entry chosen when an actor's walk to its seat started.
    private var plannedEntries: [ReferenceKey: (seat: PackageSeat, entry: UInt16)] = [:]
    /// How long each actor has been getting on or off.
    var changes: [ReferenceKey: FurnitureChangeTime] = [:]
    weak let world: (any FurnitureWorld)?

    public init(world: any FurnitureWorld) {
        self.world = world
    }

    /// Reserves a free seat of `animation` first, nearest to the actor first.
    public func reserve(
        in furniture: ReferenceKey, for actor: ReferenceKey, animation: UInt16?
    ) -> PackageSeat? {
        guard let world, let seats = world.furnitureSeats(of: furniture) else { return nil }
        // An actor already seated in this furniture keeps its seat, as the ledger would
        // give it a seat of another type when none of `animation` is free.
        if let current = occupancies[actor]?.seat, current.furniture == furniture {
            return current
        }
        let seat = ledger.reserve(
            in: furniture, seats: seats, actor: actor, animation: animation,
            near: world.furnitureActorPosition(actor), traits: world.furnitureActorTraits(actor)
        ) { world.furnitureActorHasKeyword(actor, $0) }
        if let seat {
            holdsWithoutLimit(seat, actor: actor)
        }
        return seat
    }

    /// The player's activation, or a debug command: the nearest free seat, then sit. An
    /// `instantly` seated actor skips the walk and the entry clip.
    public func use(
        _ furniture: ReferenceKey, by actor: ReferenceKey, instantly: Bool = false
    ) -> Result<FurnitureOccupancy, FurnitureUseRefusal> {
        guard isEnabled else { return .failure(.disabled) }
        guard occupancies[actor] == nil else { return .failure(.alreadySeated) }
        guard let seats = world?.furnitureSeats(of: furniture) else { return .failure(.notLoaded) }
        guard seats.contains(where: \.isEnabled) else { return .failure(.noSeats) }
        if
            let keyword = seats.first?.rules.useKeyword,
            world?.furnitureActorHasKeyword(actor, keyword) != true
        {
            return .failure(.lacksKeyword)
        }
        guard
            let seat = reserve(in: furniture, for: actor, animation: nil),
            let occupancy = sit(actor, in: seat, instantly: instantly)
        else { return .failure(.noFreeSeat) }
        return .success(occupancy)
    }

    /// Sits the actor in a seat it reserved. Nil, and the seat freed, while the switch is off.
    @discardableResult
    public func sit(_ actor: ReferenceKey, in seat: PackageSeat) -> FurnitureOccupancy? {
        sit(actor, in: seat, instantly: false)
    }

    /// The instant entry: the actor is in the seat at once, with no entry clip. Furniture
    /// without an instant idle starts its normal entry
    /// (docs/skyrim/world/furniture-instant-entry.md#which-furniture).
    @discardableResult
    public func sitInstantly(
        _ actor: ReferenceKey, in seat: PackageSeat
    ) -> FurnitureOccupancy? {
        if let occupancy = sit(actor, in: seat, instantly: true) {
            return occupancy
        }
        ledger.hold(seat, by: actor)
        return sit(actor, in: seat, instantly: false)
    }

    private func sit(
        _ actor: ReferenceKey, in seat: PackageSeat, instantly: Bool
    ) -> FurnitureOccupancy? {
        guard isEnabled else {
            ledger.release(seat, by: actor)
            return nil
        }
        if let current = occupancies[actor] {
            guard current.seat != seat else { return current }
            stand(actor)
            ledger.hold(seat, by: actor)
        }
        holdsWithoutLimit(seat, actor: actor)
        let approach = world?.furnitureActorPosition(actor) ?? seat.seat.position
        let planned = plannedEntries.removeValue(forKey: actor)
        let entry = planned?.seat == seat ? planned?.entry : nil
        let occupancy = FurnitureOccupancy(
            seat: seat, entry: entry ?? seat.seat.entry(from: approach), isInstant: instantly
        )
        occupancies[actor] = occupancy
        displaced[actor] = nil
        exits[actor] = nil
        world?.placeSeated(actor, in: occupancy)
        // The world frees the seat again when an instant entry finds no idle.
        guard occupancies[actor] == occupancy else { return nil }
        if actor == .player {
            turnPlayerView(occupancy)
        }
        return occupancy
    }

    /// Frees every seat the actor holds or reserved and starts its exit. `advance` carries
    /// it out of the seat.
    @discardableResult
    public func stand(_ actor: ReferenceKey, exit: FurnitureExit = .normal) -> Bool {
        let moved = displaced[actor]
        // A hit on an actor that already gets off picks its exit again.
        if exit == .quick, occupancies[actor] == nil, exits[actor] != nil {
            world?.repeatExit(of: actor)
            return true
        }
        guard let occupancy = vacate(actor) else { return false }
        keep(occupancy.seat, for: actor)
        world?.placeStanding(actor, from: occupancy, exit: exit)
        // Getting up places nothing: the actor stays where the idle's root motion left it.
        if let moved {
            world?.finishStanding(actor, at: moved)
            return true
        }
        exits[actor] = occupancy
        advance()
        return true
    }

    /// The actor's graph sent a get-up event while nobody had stood it up, as a script
    /// idle over a seat does. Getting up places nothing: the actor stays where the idle's
    /// root motion left it. False when the actor holds no seat.
    @discardableResult
    public func freeByGraph(_ actor: ReferenceKey) -> Bool {
        let moved = displaced[actor]
        guard let occupancy = vacate(actor) else { return false }
        keep(occupancy.seat, for: actor)
        world?.placeStanding(actor, from: occupancy, exit: nil)
        world?.finishStanding(actor, at: moved ?? occupancy.seat.seat.seatedPose)
        return true
    }

    /// Moves each actor along the root motion of its entry or exit clip, and ends each
    /// exit whose clip is done. The player is placed every frame.
    public func advance(by delta: Float = 0) {
        guard let world else { return }
        runOutKeptSeats(by: delta)
        endStuckChanges(by: delta)
        for (actor, occupancy) in exits {
            let seat = occupancy.seat.seat
            guard let sample = world.furnitureMotion(of: actor) else {
                if world.furnitureExitIsLoading(actor), !givesControlsBack(actor) {
                    world.moveFurnitureActor(actor, to: seat.seatedPose)
                    continue
                }
                exits[actor] = nil
                world.finishStanding(actor, at: seat.standingPose(entry: occupancy.entry))
                continue
            }
            if sample.isFinished || givesControlsBack(actor) {
                exits[actor] = nil
                world.finishStanding(actor, at: seat.leavingPose(sample))
            } else {
                world.moveFurnitureActor(actor, to: seat.leavingPose(sample))
            }
        }
        for (actor, occupancy) in occupancies {
            let seat = occupancy.seat.seat
            let sample = world.furnitureMotion(of: actor)
            if let pose = displacedPose(of: actor, on: seat, sample: sample) {
                world.moveFurnitureActor(actor, to: pose)
                continue
            }
            // The last entry frame goes back on the seat itself.
            guard sample != nil || entering.contains(actor) || actor == .player else { continue }
            world.moveFurnitureActor(actor, to: sample.map(seat.enteringPose) ?? seat.seatedPose)
            if sample == nil {
                entering.remove(actor)
            } else {
                entering.insert(actor)
            }
        }
    }

    /// An idle played over the seat moves the root in the seat's heading frame, height
    /// included, with no ground test; the actor keeps that place until it gets up.
    private func displacedPose(
        of actor: ReferenceKey, on seat: FurnitureSeat, sample: FurnitureMotionSample?
    ) -> FurniturePose? {
        if let sample, !sample.isSeatClip {
            let pose = seat.seatedPose.moved(by: sample.offset, turning: sample.yaw)
            displaced[actor] = pose
            return pose
        }
        return displaced[actor]
    }

    /// The player greets `actor`. A seat whose furniture is Must Exit To Talk lets it up
    /// (Creation Kit wiki "Furniture").
    @discardableResult
    public func greet(_ actor: ReferenceKey) -> Bool {
        guard actor != .player, occupancies[actor]?.seat.seat.rules.mustExitToTalk == true else {
            return false
        }
        return stand(actor)
    }

    /// Whether an exit clip still carries the actor, so nothing else should move it.
    public func isLeavingSeat(_ actor: ReferenceKey) -> Bool {
        exits[actor] != nil
    }

    /// Whether an idle played over the seat moved the actor's root off it.
    public func isDisplaced(_ actor: ReferenceKey) -> Bool {
        displaced[actor] != nil
    }

    /// Forgets the actor's seat and reservations without standing it up, for an actor
    /// that something else moved away, such as a teleport.
    @discardableResult
    public func vacate(_ actor: ReferenceKey) -> FurnitureOccupancy? {
        ledger.releaseAll(heldBy: actor)
        keptSeats[actor] = nil
        exits[actor] = nil
        entering.remove(actor)
        displaced[actor] = nil
        changes[actor] = nil
        if actor == .player {
            sittingRotation = 0
        }
        return occupancies.removeValue(forKey: actor)
    }

    public func planEntry(_ entry: UInt16, into seat: PackageSeat, for actor: ReferenceKey) {
        plannedEntries[actor] = (seat, entry)
    }

    /// Frees the seats the actor reserved but does not sit in.
    public func releaseReservations(of actor: ReferenceKey) {
        plannedEntries[actor] = nil
        ledger.releaseAll(heldBy: actor)
        if let kept = occupancies[actor]?.seat {
            ledger.hold(kept, by: actor)
        }
        if let kept = keptSeats[actor]?.seat {
            ledger.hold(kept, by: actor)
        }
    }

    /// Whether an actor holds `marker`, or any marker when nil. A reserved marker whose
    /// actor has not sat down yet counts only without `ignoringReserved`.
    public func isInUse(_ furniture: ReferenceKey, marker: Int?, ignoringReserved: Bool) -> Bool {
        let holders = ledger.holders(of: furniture)
        let markers = marker.map { [$0] } ?? Array(holders.keys)
        return markers.contains { index in
            guard let actor = holders[index] else { return false }
            guard ignoringReserved else { return true }
            let seat = occupancies[actor]?.seat
            return seat?.furniture == furniture && seat?.index == index
        }
    }

    public func setSittingRotation(degrees: Float) {
        sittingRotation = degrees
        if let occupancy = occupancies[.player] {
            turnPlayerView(occupancy)
        }
    }

    /// The loaded furniture with a free seat for the actor, nearest seat first.
    public func nearestFurniture(to actor: ReferenceKey) -> ReferenceKey? {
        guard let world, let position = world.furnitureActorPosition(actor) else { return nil }
        let candidates = world.residentFurniture().compactMap { furniture -> (
            ReferenceKey,
            Float
        )? in
            guard let seats = world.furnitureSeats(of: furniture) else { return nil }
            let holders = ledger.holders(of: furniture)
            let free = seats.indices.filter {
                seats[$0].isEnabled && (holders[$0] == nil || holders[$0] == actor)
            }
            guard let nearest = free.map({ simd_distance(seats[$0].position, position) }).min()
            else { return nil }
            return (furniture, nearest)
        }
        return candidates.min { $0.1 < $1.1 }?.0
    }

    /// Negative degrees look left, which is a larger counter-clockwise yaw.
    private func turnPlayerView(_ occupancy: FurnitureOccupancy) {
        let offset = Self.sittingOffset(degrees: sittingRotation)
        world?.turnSeatedPlayerView(toYaw: occupancy.seat.seat.facingYaw - offset)
    }

    /// The game keeps the sitting view within a quarter turn of the seat's facing.
    public static func sittingOffset(degrees: Float) -> Float {
        min(max(degrees, -90), 90) * .pi / 180
    }
}
