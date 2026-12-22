// Where a dropped item goes: along the player's look, or beside any other holder.
// See docs/skyrim/items/dropped-items.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyWorldState
import simd

/// One drop by the player, before the search for a free place.
nonisolated public struct PlayerDrop: Equatable, Sendable {
    /// The line starts here and follows `direction`, a unit vector with its height.
    public var eye: SIMD3<Float>
    public var direction: SIMD3<Float>
    public var feet: SIMD3<Float>
    /// The radius of the player's collision body.
    public var bodyRadius: Float
    /// `fPlayerDropDistance` times the player's scale.
    public var distance: Float
    /// The item's 3D radius, and its middle from its own origin.
    public var radius: Float
    public var centre: SIMD3<Float>

    public init(eye: SIMD3<Float>, direction: SIMD3<Float>, feet: SIMD3<Float>) {
        self.eye = eye
        self.direction = direction
        self.feet = feet
        bodyRadius = 0
        distance = 100
        radius = 0
        centre = .zero
    }
}

/// What the search for a free place asks of the world.
public struct DropSpace {
    /// How far a ray from the eye along a direction goes, up to a reach. Nil when it is free.
    public let hit: (_ direction: SIMD3<Float>, _ reach: Float) -> Float?
    /// Whether a sphere of the item's radius touches nothing at a point.
    public let isClear: (SIMD3<Float>) -> Bool

    public init(
        hit: @escaping (_ direction: SIMD3<Float>, _ reach: Float) -> Float?,
        isClear: @escaping (SIMD3<Float>) -> Bool
    ) {
        self.hit = hit
        self.isClear = isClear
    }
}

public enum PlayerDropRule {
    /// The other directions the game tries, all level, 36 degrees apart to the right. The
    /// first is straight ahead.
    static let otherDirections = 10
    /// The highest an item goes above the feet when no direction is free.
    static let highestAtFeet: Float = 64

    /// The item's origin after the player drops it.
    public static func position(of drop: PlayerDrop, in space: DropSpace) -> SIMD3<Float> {
        for direction in directions(of: drop) {
            if let middle = freeMiddle(of: drop, along: direction, in: space) {
                return middle - drop.centre
            }
        }
        return drop.feet + SIMD3(0, 0, min(drop.radius, highestAtFeet))
    }

    /// The look itself, then the level ones. A look straight up or down has no level ones.
    private static func directions(of drop: PlayerDrop) -> [SIMD3<Float>] {
        let flat = SIMD3(drop.direction.x, drop.direction.y, 0)
        guard simd_length(flat) > 1e-4 else { return [drop.direction] }
        let level = simd_normalize(flat)
        return [drop.direction] + (0 ..< otherDirections).map { step in
            DropFan.turned(level, by: Float(step) * 2 * .pi / Float(otherDirections))
        }
    }

    private static func freeMiddle(
        of drop: PlayerDrop, along direction: SIMD3<Float>, in space: DropSpace
    ) -> SIMD3<Float>? {
        var travel = drop.distance + drop.radius
        if let hit = space.hit(direction, drop.distance + 2 * drop.radius) {
            travel = hit - drop.radius
            let level = travel * simd_length(SIMD2(direction.x, direction.y))
            guard travel > 0, level - drop.radius > drop.bodyRadius else { return nil }
        }
        let middle = drop.eye + direction * travel
        return space.isClear(middle) ? middle : nil
    }
}

/// A drop by any holder but the player. The game tests no free space there.
nonisolated public enum HolderDropRule {
    static let forward: Float = 50
    static let upward: Float = 30

    /// In front of and above `holder`, along its own axes, with its rotation.
    public static func placement(
        from holder: PlacedReference.Placement, in location: CellSceneLocation,
        worldspace: String? = nil
    ) -> DropPlacement {
        let frame = MatrixMath.placement(
            position: holder.position, rotation: holder.rotation, scale: 1
        )
        let point = frame * SIMD4(0, forward, upward, 1)
        return DropPlacement(
            location: location, worldspace: worldspace,
            position: SIMD3(point.x, point.y, point.z),
            rotation: holder.rotation
        )
    }
}
