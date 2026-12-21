// The random choices of a random door: the order it tries its destinations in,
// the door it picks, and where the player lands. See docs/skyrim/world/random-doors.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldState
import simd

nonisolated public enum RandomDoorRules {
    /// The landing distance in front of an ordinary door with no teleport marker.
    public static let landingDistance: Float = 150
    /// How far outside its own activate distance an automatic door puts the player.
    static let automaticDoorMargin: Float = 100

    /// An automatic door's landing is outside the distance at which it opens, so it does
    /// not send the player back. Nil for an ordinary door.
    public static func landingDistance(autoActivateDistance: Float?) -> Float {
        max(landingDistance, (autoActivateDistance ?? 0) + automaticDoorMargin)
    }

    /// `destinations` in a random order, each once.
    public static func tryOrder<Element>(
        _ destinations: [Element],
        using random: inout SplitMix64
    ) -> [Element] {
        var order = destinations
        guard order.count > 1 else { return order }
        for index in stride(from: order.count - 1, to: 0, by: -1) {
            let other = Int(random.next(upperBound: UInt64(index + 1)))
            order.swapAt(index, other)
        }
        return order
    }

    /// One of `candidates` at random; nil when there is none.
    public static func pick<Element>(
        _ candidates: [Element],
        using random: inout SplitMix64
    ) -> Element? {
        guard !candidates.isEmpty else { return nil }
        return candidates[Int(random.next(upperBound: UInt64(candidates.count)))]
    }

    /// Where one door use may lead.
    public struct Query: Sendable {
        let destinations: [FormID]
        /// The cell the used door stands in, which is never a destination.
        let location: FormID
        /// The destination the base used last.
        let lastIndex: Int?
    }

    /// Tries each destination once, in a random order. A door behind the destination used
    /// last is thrown away, also when it is the only one. `tried` is the index tried last.
    public static func search<Door>(
        _ query: Query, using random: inout SplitMix64, doors: (FormID) -> [Door]
    ) -> (door: Door?, tried: Int?) {
        var tried: Int?
        for choice in tryOrder(Array(query.destinations.indices), using: &random)
            where query.destinations[choice] != query.location
        {
            tried = choice
            if
                let door = pick(doors(query.destinations[choice]), using: &random),
                choice != query.lastIndex
            {
                return (door, tried)
            }
        }
        return (nil, tried)
    }

    /// The two links a new random door pair stores, one each way.
    public static func links(
        _ source: ReferenceKey, _ door: ReferenceKey
    ) -> [(key: ReferenceKey, link: ReferenceDoorLink)] {
        [(source, ReferenceDoorLink(door: door)), (door, ReferenceDoorLink(door: source))]
    }

    /// In front of `door`, facing away from it. The front of a door is its own -Y side,
    /// and a record heading turns clockwise from +Y.
    public static func landing(
        before door: PlacedReference.Placement, distance: Float = landingDistance
    ) -> PlacedReference.Placement {
        let heading = (door.rotation.z + .pi).truncatingRemainder(dividingBy: 2 * .pi)
        let front = SIMD3<Float>(sinf(heading), cosf(heading), 0)
        return PlacedReference.Placement(
            position: door.position + front * distance,
            rotation: SIMD3(0, 0, heading)
        )
    }

    /// The seed of one door use: the door and the world-state sequence, so a
    /// replay of the same game picks the same door.
    public static func seed(door: FormID, sequence: UInt64) -> UInt64 {
        UInt64(door.rawValue) &* SplitMix64.increment ^ sequence
    }
}
