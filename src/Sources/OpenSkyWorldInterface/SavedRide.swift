// What an actor rides when the game saves
// (docs/skyrim/world/riding.md#saving-and-loading).

public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated public struct SavedRide: WorldStateComponent, Sendable {
    public enum Seat: Equatable, Sendable {
        /// Tied to the saddle bone of a mount.
        case saddle
        /// On a vehicle that `SetVehicle` gave the actor.
        case vehicle
    }

    /// What the player asked of the dragon it rides.
    public struct Dragon: Equatable, Sendable {
        public var flies: Bool
        /// The order that waits for the travel point.
        public var waitingOrder: RiddenDragonOrder?
        public var isFlightMarked: Bool
        /// The seconds left after a cancelled landing.
        public var landTimer: Float
        /// The point it circles without an order.
        public var orbitMarker: SIMD3<Float>?

        public init(
            flies: Bool, waitingOrder: RiddenDragonOrder? = nil, isFlightMarked: Bool = false,
            landTimer: Float = 0, orbitMarker: SIMD3<Float>? = nil
        ) {
            self.flies = flies
            self.waitingOrder = waitingOrder
            self.isFlightMarked = isFlightMarked
            self.landTimer = landTimer
            self.orbitMarker = orbitMarker
        }
    }

    /// Nil for a player on foot who rode before.
    public var carrier: ReferenceKey?
    public var seat: Seat
    /// The player's last ridden horse; nil for any other actor.
    public var lastMount: ReferenceKey?
    public var dragon: Dragon?

    public static var componentKind: WorldStateComponentKind {
        .savedRide
    }

    public init(
        carrier: ReferenceKey?, seat: Seat = .saddle, lastMount: ReferenceKey? = nil,
        dragon: Dragon? = nil
    ) {
        self.carrier = carrier
        self.seat = seat
        self.lastMount = lastMount
        self.dragon = dragon
    }
}

nonisolated extension WorldStateComponentKind {
    /// Keyed by the rider.
    public static let savedRide = Self(
        rawValue: "savedRide", order: 72, affectsCellBuild: false
    )
}
