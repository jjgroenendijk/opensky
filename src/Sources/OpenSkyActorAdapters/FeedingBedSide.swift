// The entry point of a bed or bedroll that the player feeds from. Pure
// (docs/skyrim/scripting/condition-functions-states.md#feeding).

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated struct FeedingBedSide: Equatable {
    /// A player farther than this from the entry point is put back on it.
    static let leeway: Float = 40
    private static let entryBits = (0 ..< UInt16.bitWidth).map { UInt16(1) << $0 }

    let furniture: ReferenceKey
    let seat: FurnitureSeat
    let entry: UInt16

    var feet: SIMD3<Float> {
        seat.standPoint(entry: entry)
    }

    var use: FurnitureUse {
        FurnitureUse(
            sitState: .notSitting, animationType: UInt32(seat.animationType),
            entry: UInt32(entry) << 16, furniture: furniture
        )
    }

    func isLeft(by player: SIMD3<Float>) -> Bool {
        simd_distance(player, feet) > Self.leeway
    }

    /// The side the sleeper got in by. A sleeper that was put into the bed has none, and then
    /// it is the one nearest to `player`, also when somebody uses it.
    static func pick(
        sleeper: FurnitureOccupancy, seats: [FurnitureSeat], player: SIMD3<Float>
    ) -> Self? {
        let furniture = sleeper.seat.furniture
        if !sleeper.isInstant, sleeper.entry != 0 {
            return Self(furniture: furniture, seat: sleeper.seat.seat, entry: sleeper.entry)
        }
        let sides = seats.filter { $0.isEnabled && $0.keyword == nil }.flatMap { seat in
            entryBits.filter { seat.entryPoints & $0 != 0 }
                .map { Self(furniture: furniture, seat: seat, entry: $0) }
        }
        return sides.min {
            simd_distance_squared($0.feet, player) < simd_distance_squared($1.feet, player)
        }
    }
}
