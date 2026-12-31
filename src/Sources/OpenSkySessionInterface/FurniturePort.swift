public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `FurnitureCoordinator`.
public protocol FurniturePort: AnyObject {
    associatedtype FurnitureSeatLedger: FurnitureSeatLedgerPort
    func advance(by delta: Float)
    func isDisplaced(_ actor: ReferenceKey) -> Bool
    var exits: [ReferenceKey: FurnitureOccupancy] { get }
    @discardableResult func freeByGraph(_ actor: ReferenceKey) -> Bool
    @discardableResult func greet(_ actor: ReferenceKey) -> Bool
    /// Whether the actor sits in `seat`, walks to it, or keeps it after it got up.
    func holds(_ seat: PackageSeat, actor: ReferenceKey) -> Bool
    func isInUse(_ furniture: ReferenceKey, marker: Int?, ignoringReserved: Bool) -> Bool
    func isLeavingSeat(_ actor: ReferenceKey) -> Bool
    var ledger: FurnitureSeatLedger { get }
    func nearestFurniture(to actor: ReferenceKey) -> ReferenceKey?
    var occupancies: [ReferenceKey: FurnitureOccupancy] { get }
    func releaseReservations(of actor: ReferenceKey)
    func reserve(
        in furniture: ReferenceKey,
        for actor: ReferenceKey,
        animation: UInt16?
    ) -> PackageSeat?
    /// The entry the actor takes into `seat` when it arrives there.
    func planEntry(_ entry: FurnitureEntry, into seat: PackageSeat, for actor: ReferenceKey)
    func sandboxOffers(for actor: ReferenceKey, in request: SandboxSeatRequest) -> [SandboxOffer]
    func sandboxSeat(for actor: ReferenceKey, in furniture: ReferenceKey, index: Int)
        -> PackageSeat?
    func setSittingRotation(degrees: Float)
    @discardableResult func sit(_ actor: ReferenceKey, in seat: PackageSeat) -> FurnitureOccupancy?
    @discardableResult
    func sitInstantly(_ actor: ReferenceKey, in seat: PackageSeat) -> FurnitureOccupancy?
    var sittingRotation: Float { get }
    @discardableResult func stand(_ actor: ReferenceKey, exit: FurnitureExit) -> Bool
    func use(_ furniture: ReferenceKey, by actor: ReferenceKey, instantly: Bool)
        -> Result<FurnitureOccupancy, FurnitureUseRefusal>
    @discardableResult func vacate(_ actor: ReferenceKey) -> FurnitureOccupancy?
}

extension FurniturePort {
    public func use(
        _ furniture: ReferenceKey, by actor: ReferenceKey
    ) -> Result<FurnitureOccupancy, FurnitureUseRefusal> {
        use(furniture, by: actor, instantly: false)
    }

    @discardableResult public func stand(_ actor: ReferenceKey) -> Bool {
        stand(actor, exit: .normal)
    }

    /// Whether actors other than the player sit at or walk to every place of the furniture.
    public func isFull(_ furniture: ReferenceKey, seats: [FurnitureSeat]) -> Bool {
        let taken = ledger.holders(of: furniture).values.count { $0 != .player }
        return taken > 0 && taken >= seats.count(where: \.isEnabled)
    }
}
