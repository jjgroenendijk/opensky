import Foundation
import OpenSkyFormatsESM
import simd

/// One actor in one seat.
nonisolated public struct FurnitureOccupancy: Equatable, Sendable {
    public let seat: PackageSeat
    /// The side the actor came in by: 1 front, 2 behind, 4 right, 8 left, 16 up.
    public let entry: UInt16
    /// The actor was put on the seat, with no walk and no entry clip
    /// (docs/skyrim/world/furniture-instant-entry.md).
    public let isInstant: Bool

    public init(seat: PackageSeat, entry: UInt16, isInstant: Bool = false) {
        self.seat = seat
        self.entry = entry
        self.isInstant = isInstant
    }
}

/// Why an actor could not use a piece of furniture.
nonisolated public enum FurnitureUseRefusal: String, Error, Equatable, Sendable {
    /// The launcher switch is off.
    case disabled
    case notLoaded
    case noSeats
    case noFreeSeat
    case alreadySeated
    /// The actor lacks the furniture's `KNAM` keyword. The player gets no message.
    case lacksKeyword
}
