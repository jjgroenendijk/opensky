// Whether the player's body fits beside its mount, and where a rider of a flying mount lands.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import simd
import Testing

struct DismountRoomTests {
    private static let saddle = SIMD3<Float>(0, 0, 100)
    private static let place = SIMD3<Float>(-113.479, 0, 65)

    private func box(
        at centre: SIMD3<Float>, halfExtents: SIMD3<Float>, layer: UInt8? = 1
    ) -> StaticCollisionShape {
        var shape = StaticCollisionShape(
            reference: FormID(0x10), transform: MatrixMath.translation(centre),
            geometry: .box(halfExtents: halfExtents),
            bounds: ModelBounds(min: centre - halfExtents, max: centre + halfExtents)
        )
        shape.layer = layer
        return shape
    }

    private func room(
        _ shapes: [StaticCollisionShape], land: Float? = nil, normal: SIMD3<Float> = [0, 0, 1]
    ) -> DismountRoom {
        DismountRoom(
            capsule: .standard,
            sampleGround: { _ in land.map { TerrainGroundSample(height: $0, normal: normal) } },
            collisionQuery: { _ in shapes }
        )
    }

    /// The docs' example: a wall 80 units to the horse's left stops the body on its way.
    @Test func aWallOnTheWayKeepsThePlayerSeated() {
        let wall = box(at: SIMD3(-85, 0, 100), halfExtents: SIMD3(5, 200, 200))
        #expect(!room([wall]).isFree(Self.place, from: Self.saddle))
        #expect(room([]).isFree(Self.place, from: Self.saddle))
    }

    @Test func onlyFixedLayersBlock() {
        let extents = SIMD3<Float>(5, 200, 200)
        func isFree(layer: UInt8?) -> Bool {
            room([box(at: SIMD3(-85, 0, 100), halfExtents: extents, layer: layer)])
                .isFree(Self.place, from: Self.saddle)
        }
        for layer: UInt8? in [nil, 1, 2, 3, 9, 13, 17, 26, 27, 28, 31] {
            #expect(!isFree(layer: layer))
        }
        for layer: UInt8 in [4, 5, 6, 8, 10, 11, 12, 14, 19, 20, 24, 30, 35] {
            #expect(isFree(layer: layer))
        }
        var body = box(at: SIMD3(-85, 0, 100), halfExtents: extents, layer: nil)
        body.isCharacterController = true
        #expect(room([body]).isFree(Self.place, from: Self.saddle))
    }

    /// A wall behind the rider that its body touches in the saddle does not hold it.
    @Test func aBodyMayMoveAwayFromAWallItTouches() {
        let behind = box(at: SIMD3(20, 0, 100), halfExtents: SIMD3(5, 200, 200))
        #expect(room([behind]).isFree(Self.place, from: Self.saddle))
    }

    @Test func aHillsideBlocksAndADropDoesNot() {
        #expect(room([], land: 0).isFree(Self.place, from: Self.saddle))
        #expect(room([], land: -5000).isFree(Self.place, from: Self.saddle))
        #expect(!room([], land: 90).isFree(Self.place, from: Self.saddle))
    }

    @Test func aRiderOfAFlyingMountIsPutAboveTheGroundInReach() {
        let feet = SIMD3<Float>(10, 20, 100)
        let floor = box(at: SIMD3(10, 20, 40), halfExtents: SIMD3(50, 50, 10))
        let water = box(at: SIMD3(10, 20, 80), halfExtents: SIMD3(50, 50, 10), layer: 11)
        #expect(abs(room([floor, water]).placeUnderFlyingMount(feet).z - 80) < 0.1)
        #expect(room([], land: 60).placeUnderFlyingMount(feet) == SIMD3(10, 20, 90))
        #expect(room([], land: -100).placeUnderFlyingMount(feet) == feet, "out of reach")
    }

    /// A wall at the mark refuses a pair, a thin one on the way does not.
    @Test func aPairNeedsRoomAtItsMark() {
        let mark = SIMD3<Float>(-120, 0, 0)
        func isFree(_ shapes: [StaticCollisionShape], land: Float? = nil) -> Bool {
            room(shapes, land: land).isFree(mark: mark, from: .zero, yaw: 0, longBody: nil)
        }
        let size = SIMD3<Float>(5, 200, 200)
        #expect(isFree([]))
        #expect(isFree([box(at: SIMD3(-60, 0, 0), halfExtents: size)]), "on the way")
        #expect(!isFree([box(at: mark, halfExtents: size)]))
        let radius = PlayerCapsule.standard.radius
        #expect(isFree([box(at: SIMD3(-120 - radius, 0, 0), halfExtents: size)]), "5 deep")
        #expect(!isFree([box(at: SIMD3(-116 - radius, 0, 0), halfExtents: size)]), "9 deep")
        #expect(!isFree([box(at: .zero, halfExtents: size)]), "stands in it")
        #expect(!isFree([], land: 40))
        #expect(isFree([], land: -5000))
    }
}
