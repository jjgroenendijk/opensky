// The player's drop line, its free-space search and its fan, and a drop by another holder.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DropPlacementRulesTests {
    private static let eye = SIMD3<Float>(0, 0, 112)

    private static func drop(
        along direction: SIMD3<Float> = SIMD3(0, 1, 0), radius: Float = 20
    ) -> PlayerDrop {
        var drop = PlayerDrop(eye: eye, direction: direction, feet: .zero)
        drop.bodyRadius = 18
        drop.radius = radius
        return drop
    }

    private static func isNear(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Bool {
        simd_distance(lhs, rhs) < 0.01
    }

    /// The first drop goes straight ahead. The step to the next is both half widths, and it
    /// goes to the right.
    @Test func dropsInARowFanOutToTheRight() {
        let small = DropFan.halfWidth(radius: 20, distance: 100)
        let large = DropFan.halfWidth(radius: 50, distance: 100)
        #expect(abs(large - .pi / 6) < 1e-5)
        #expect(DropFan.turn(after: nil, halfWidth: small) == 0)
        let kept = DropFan.kept(turn: 0, halfWidth: small)
        #expect(abs(DropFan.turn(after: kept, halfWidth: large) - (small + large)) < 1e-5)
        #expect(abs(DropFan.turn(after: 6, halfWidth: 0.5) - (6.5 - 2 * .pi)) < 1e-5)
        #expect(DropFan.halfWidth(radius: 0, distance: 100) == 0)
        #expect(abs(DropFan.halfWidth(radius: 300, distance: 100) - .pi / 2) < 1e-5)
        let right = DropFan.turned(SIMD3(0, 1, 0.5), by: .pi / 2)
        #expect(Self.isNear(right, SIMD3(1, 0, 0.5)))
    }

    @Test func aFreeLinePutsTheMiddleOneRadiusPastTheDistance() {
        var reaches: [Float] = []
        let space = DropSpace(
            hit: { _, reach in
                reaches.append(reach)
                return nil
            },
            isClear: { _ in true }
        )
        var drop = Self.drop(along: SIMD3(0, 0.8, -0.6))
        #expect(Self.isNear(
            PlayerDropRule.position(of: drop, in: space), SIMD3(0, 96, 112 - 72)
        ))
        #expect(reaches == [140])
        drop.centre = SIMD3(0, 0, 5)
        #expect(Self.isNear(
            PlayerDropRule.position(of: drop, in: space), SIMD3(0, 96, 112 - 77)
        ))
    }

    @Test func aWallStopsTheItemOneRadiusShort() {
        let space = DropSpace(hit: { _, _ in 90 }, isClear: { _ in true })
        #expect(Self.isNear(
            PlayerDropRule.position(of: Self.drop(), in: space), SIMD3(0, 70, 112)
        ))
    }

    /// The wall ahead is too near for the player's body, so the first level direction to the
    /// right takes the item, at eye height.
    @Test func aBlockedLookTriesTheLevelDirections() {
        let ahead = simd_normalize(SIMD3<Float>(0, 1, -0.2))
        let space = DropSpace(
            hit: { direction, _ in direction.x > 0.1 ? nil : 50 }, isClear: { _ in true }
        )
        let position = PlayerDropRule.position(of: Self.drop(along: ahead), in: space)
        let turn = 2 * Float.pi / 10
        #expect(Self.isNear(position, SIMD3(120 * sin(turn), 120 * cos(turn), 112)))
    }

    /// A look at the ground is blocked, and the first level direction is straight ahead.
    @Test func aLookAtTheGroundDropsLevelStraightAhead() {
        let down = simd_normalize(SIMD3<Float>(0, 1, -1))
        let space = DropSpace(
            hit: { direction, _ in direction.z < 0 ? 30 : nil }, isClear: { _ in true }
        )
        let position = PlayerDropRule.position(of: Self.drop(along: down), in: space)
        #expect(Self.isNear(position, SIMD3(0, 120, 112)))
    }

    /// With no free place, the item goes to the feet, raised by its radius up to 64.
    @Test func withoutAFreePlaceTheItemGoesToTheFeet() {
        var tested = 0
        let space = DropSpace(
            hit: { _, _ in nil },
            isClear: { _ in
                tested += 1
                return false
            }
        )
        #expect(PlayerDropRule.position(of: Self.drop(), in: space) == SIMD3(0, 0, 20))
        #expect(tested == 11)
        #expect(PlayerDropRule.position(of: Self.drop(radius: 90), in: space) == SIMD3(0, 0, 64))
        tested = 0
        let up = Self.drop(along: SIMD3(0, 0, 1))
        #expect(PlayerDropRule.position(of: up, in: space) == SIMD3(0, 0, 20))
        #expect(tested == 1)
    }

    /// 50 forward and 30 up along the holder's own axes: turned a quarter right, forward is
    /// east.
    @Test func anotherHolderDropsAlongItsOwnAxes() {
        let cell = CellSceneLocation.exterior(CellCoordinate(x: 1, y: 2))
        let rotation = SIMD3<Float>(0, 0, .pi / 2)
        let placement = HolderDropRule.placement(
            from: PlacedReference.Placement(position: SIMD3(10, 20, 30), rotation: rotation),
            in: cell, worldspace: "Tamriel"
        )
        #expect(placement.worldspace == "Tamriel")
        #expect(Self.isNear(placement.position, SIMD3(60, 20, 60)))
        #expect(placement.rotation == rotation)
        #expect(placement.location == cell)
        #expect(placement.keptTurn == nil)
    }
}
