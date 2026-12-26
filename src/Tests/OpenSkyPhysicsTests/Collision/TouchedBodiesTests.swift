// Which body decides that a character stands on stairs: the last one it touches, in the order
// they came near (docs/skyrim/ai/failed-paths.md#on-stairs-material).

import OpenSkyEngineTesting
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

struct TouchedBodiesTests {
    private static let collider = CapsuleWorldCollider(capsule: .standard)
    private static let stairs = FormID(0x10)
    private static let metal = FormID(0x20)
    private static let side = PlayerCapsule.standard.radius + 10

    private static func floor(_ id: UInt32, _ material: FormID? = stairs) -> StaticCollisionShape {
        DynamicBodyScene.box(
            center: SIMD3(0, 0, -10), half: SIMD3(100, 100, 10), reference: FormID(id),
            material: material
        )
    }

    /// A wall `gap` units from the body's side.
    private static func wall(
        _ id: UInt32, gap: Float = 0, _ material: FormID? = metal
    ) -> StaticCollisionShape {
        DynamicBodyScene.box(
            center: SIMD3(side + gap, 0, 60), half: SIMD3(10, 100, 60), reference: FormID(id),
            material: material
        )
    }

    private static func read(
        _ touched: inout TouchedBodies, _ shapes: [StaticCollisionShape],
        land: TouchedBodies.Land? = nil
    ) -> Bool {
        touched.update(
            collider, at: TouchedBodies.Place(feet: .zero, land: land, stairs: [stairs]),
            query: DynamicBodyScene.query(shapes)
        )
        return touched.isOnStairs
    }

    @Test func theNewestTouchedBodyDecides() {
        var touched = TouchedBodies()
        #expect(Self.read(&touched, [Self.floor(1)]))
        // The wall came later, wherever the query lists it.
        #expect(!Self.read(&touched, [Self.wall(2), Self.floor(1)]))
        #expect(Self.read(&touched, [Self.floor(1)]), "the wall is gone")
        #expect(Self.read(&touched, [Self.floor(1), Self.wall(3, gap: 50)]), "too far to touch")
        #expect(!Self.read(&touched, [Self.floor(1), Self.wall(4, gap: 5)]), "near is enough")
    }

    @Test func theLastBodyTakesThePlaceOfOneThatLeaves() {
        var touched = TouchedBodies()
        let (old, road, cart) = (Self.wall(1), Self.floor(2), Self.wall(3))
        #expect(!Self.read(&touched, [old]))
        #expect(Self.read(&touched, [old, road]))
        #expect(!Self.read(&touched, [old, road, cart]))
        // The cart moves into the first place, so the road is last.
        #expect(Self.read(&touched, [road, cart]))
    }

    @Test func aBodyWithoutAMaterialIsNotStairs() {
        var touched = TouchedBodies()
        #expect(!Self.read(&touched, [Self.floor(1), Self.wall(2, nil)]))
        touched = TouchedBodies()
        var character = Self.wall(3, nil)
        character.isCharacterController = true
        #expect(!Self.read(&touched, [Self.floor(1), character]))
    }

    @Test func aCeilingIsNoStairs() {
        let height = PlayerCapsule.standard.height
        let ceiling = DynamicBodyScene.box(
            center: SIMD3(0, 0, height + 10), half: SIMD3(100, 100, 10), reference: FormID(5),
            material: Self.stairs
        )
        var touched = TouchedBodies()
        #expect(!Self.read(&touched, [ceiling]))
    }

    @Test func theResultStaysInTheAirAndEndsOnLand() {
        var touched = TouchedBodies()
        #expect(Self.read(&touched, [Self.floor(1)]))
        #expect(Self.read(&touched, []), "nothing touched changes nothing")
        #expect(Self.read(&touched, [], land: .init(height: -50, material: nil)))
        #expect(!Self.read(&touched, [], land: .init(height: 0, material: Self.metal)))
    }
}
