// The seam other features report crimes and read bounty through. `CrimeReporter` in
// OpenSkyCrime conforms, and the composition root hands it over as this protocol.

public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface

/// Judges ownership, reports crimes, and reads and writes the player's bounty.
@MainActor
public protocol CrimeReporting: AnyObject {
    /// The session the reporter asks about owners, cells, and actors.
    var world: (any CrimeWorld)? { get }

    /// Whether `actor` taking `reference` would be theft, and from whom. `item` is the
    /// thing taken, when known: a friend's faction lets the player take a cheap one.
    func verdict(
        on reference: ReferenceKey, item: FormID?, by actor: ReferenceKey
    ) -> OwnershipVerdict

    /// Whether `actor` taking a copy worth `value` that `owner` owns would be theft. The
    /// same answer makes a copy in the player's inventory read as stolen.
    func copyVerdict(
        ownedBy owner: ItemOwner, value: Int32, by actor: ReferenceKey
    ) -> OwnershipVerdict

    /// The owner on the reference itself, which stays on the item in an inventory.
    func ownOwner(of reference: ReferenceKey) -> ItemOwner?

    /// `owner` as the mark an item copy holds. Nil when no loaded plugin has the record.
    func ownerMark(for owner: ReferenceOwner) -> ItemOwner?

    /// The actor a story event names for `owner`
    /// (docs/skyrim/quests/story-manager.md#items-the-player-gets-and-drops).
    func storyActor(of owner: ReferenceOwner) -> ReferenceKey?

    /// The actor a story event names for the actor `actor`: one with the same base.
    func storyActor(sharingBaseOf actor: ReferenceKey) -> ReferenceKey?

    /// Whether `actor` stands in an owned cell that it may not use.
    func isTrespassing(_ actor: ReferenceKey) -> Bool

    /// Reports a theft, run past the witnesses.
    @discardableResult
    func reportTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome

    /// Reports everything taken from one container as one theft, run past the witnesses.
    @discardableResult
    func reportContainerTheft(
        of stacks: [StolenStack],
        from container: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome

    /// Reports the theft of a placed item an actor picked up. Only this kind of theft asks
    /// the player's highest detection.
    @discardableResult
    func reportPickUpTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome

    /// Reports a pickpocket the victim caught. The victim is the witness.
    @discardableResult
    func reportPickpocket(of victim: ReferenceKey, by actor: ReferenceKey) -> CrimeOutcome

    /// The first actor that detects `actor` calls the werewolf crime. Nil when nobody does.
    @discardableResult
    func reportWerewolfTransformation(by actor: ReferenceKey) -> CrimeOutcome?

    /// Reports `event` as it stands, with no witness check.
    @discardableResult
    func report(_ event: CrimeEvent) -> CrimeOutcome

    /// The player's bounty with `faction`.
    func crimeGold(of faction: ReferenceKey) -> Int32

    /// The player's violent or non-violent bounty with `faction`.
    func crimeGold(of faction: ReferenceKey, violent: Bool) -> Int32

    /// Adds `delta` to the player's bounty with `faction`, and returns the new value.
    @discardableResult
    func modifyCrimeGold(by delta: Int32, violent: Bool, of faction: ReferenceKey) -> Int32

    /// Sets the player's bounty with `faction`, and returns the new value.
    @discardableResult
    func setCrimeGold(_ gold: Int32, violent: Bool, of faction: ReferenceKey) -> Int32
}

extension CrimeReporting {
    /// Whether the player taking `reference` would be theft.
    public func verdict(on reference: ReferenceKey) -> OwnershipVerdict {
        verdict(on: reference, item: nil, by: .player)
    }

    /// Whether the player taking `item` out of `reference` would be theft.
    public func verdict(on reference: ReferenceKey, item: FormID) -> OwnershipVerdict {
        verdict(on: reference, item: item, by: .player)
    }

    /// Whether `actor` taking `reference` would be theft.
    public func verdict(on reference: ReferenceKey, by actor: ReferenceKey) -> OwnershipVerdict {
        verdict(on: reference, item: nil, by: actor)
    }

    /// Reports a theft, by the player unless `actor` names someone else.
    @discardableResult
    public func reportTheft(
        of item: FormID,
        count: Int32,
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        reportTheft(of: (item, count), from: reference, owner: owner, by: actor)
    }
}
