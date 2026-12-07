// The sphere the game culls a scene graph node by: the merge that holds two spheres, and
// a sphere carried through a placement.

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct BoundingSphereTests {
    private static func holds(_ outer: BoundingSphere, _ inner: BoundingSphere) -> Bool {
        simd_distance(outer.center, inner.center) + inner.radius <= outer.radius + 1e-3
    }

    @Test
    func aMergeHoldsBothSpheresAndIsNoLarger() {
        let first = BoundingSphere(center: SIMD3(0, 0, 0), radius: 10)
        let second = BoundingSphere(center: SIMD3(100, 0, 0), radius: 20)
        let merged = first.merged(with: second)

        #expect(Self.holds(merged, first) && Self.holds(merged, second))
        #expect(abs(merged.radius - 65) < 1e-3)
        #expect(simd_distance(merged.center, SIMD3(55, 0, 0)) < 1e-3)
    }

    @Test
    func aSphereInsideAnotherMergesToTheOuterOne() {
        let outer = BoundingSphere(center: .zero, radius: 50)
        let inner = BoundingSphere(center: SIMD3(10, 0, 0), radius: 5)
        #expect(outer.merged(with: inner) == outer)
        #expect(inner.merged(with: outer) == outer)
    }

    @Test
    func aPlacementMovesTheCentreAndScalesTheRadius() {
        let placement = MatrixMath.placement(
            position: SIMD3(1000, 0, 0), rotation: SIMD3(0, 0, .pi / 2), scale: 2
        )
        let moved = BoundingSphere(center: SIMD3(0, 10, 0), radius: 3).transformed(by: placement)
        let centre = placement * SIMD4(0, 10, 0, 1)

        #expect(simd_distance(moved.center, SIMD3(centre.x, centre.y, centre.z)) < 1e-3)
        #expect(abs(simd_distance(moved.center, SIMD3(1000, 0, 0)) - 20) < 1e-3)
        #expect(abs(moved.radius - 6) < 1e-4)
        #expect(moved.box == ModelBounds(
            min: moved.center - SIMD3(repeating: 6), max: moved.center + SIMD3(repeating: 6)
        ))
    }
}
