// When a walk to furniture counts as arrived, and the turn to the seat's heading before
// the entry clip. See docs/skyrim/world/furniture.md#arriving-at-the-seat.

import Foundation
public import OpenSkyGameData
import OpenSkyWorldInterface
import simd

nonisolated public struct FurnitureArrivalSettings: Equatable, Sendable {
    /// `fAIFurnitureDestinationRadius`: an actor this close to its seat has arrived.
    public var destinationRadius: Float = 150
    /// `fFurnitureMarkerAngleTolerance`, in degrees: the facing error the entry clip allows.
    public var markerAngleTolerance: Float = 10

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fAIFurnitureDestinationRadius", into: &settings, \.destinationRadius)
        store.read("fFurnitureMarkerAngleTolerance", into: &settings, \.markerAngleTolerance)
        return settings
    }

    var angleToleranceRadians: Float {
        max(0, markerAngleTolerance) * .pi / 180
    }
}

nonisolated enum FurnitureArrival {
    /// The smallest height difference at which a walk still counts as arrived.
    static let heightLimit: Float = 100

    /// An actor this close to its entry point on the ground has arrived.
    static let entryRadius: Float = 50

    static func hasArrived(feet: SIMD3<Float>, at entry: FurnitureEntry) -> Bool {
        let offset = feet - entry.pose.root
        return simd_length(SIMD2(offset.x, offset.y)) <= entryRadius
            && abs(offset.z) <= heightLimit
    }

    /// The larger of the furniture radius and the radius the walk asks for. The height limit
    /// grows with the asked radius too.
    static func hasArrived(
        feet: SIMD3<Float>, seat: FurnitureSeat, askedRadius: Float,
        settings: FurnitureArrivalSettings
    ) -> Bool {
        let offset = feet - seat.root
        let flat = simd_length(SIMD2(offset.x, offset.y))
        return flat <= max(settings.destinationRadius, askedRadius)
            && abs(offset.z) <= max(heightLimit, askedRadius)
    }

    /// Whether the entry clip may start: the turn left is inside the furniture angle, or
    /// the actor cannot turn at all.
    static func mayEnter(remainingTurn: Float?, settings: FurnitureArrivalSettings) -> Bool {
        guard let remainingTurn else { return true }
        return abs(remainingTurn) <= settings.angleToleranceRadians
    }
}
