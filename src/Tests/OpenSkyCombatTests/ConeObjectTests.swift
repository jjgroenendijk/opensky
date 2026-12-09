// A cone pushes the loose bodies it overlaps along the line from its launch point, and
// finds the point where its sphere touches a body or a box.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

struct ConeObjectTests {
    private static func pot(mass: Float, kind: ImpulseBodyKind = .clutter) -> ImpulseBody {
        ImpulseBody(
            key: .generated(3), reference: FormID(0x30), position: SIMD3(300, 0, 0),
            mass: mass, boundingRadius: 10, kind: kind
        )
    }

    /// 0.5 x 50 x 1 x (2 / 5) x 150 = 1,500, along the launch-to-contact line.
    @Test func theFirstWordPushesAClayPotByTheDocumentedForce() throws {
        let push = try #require(GameplayImpulse.cone(
            force: (50, .zero), line: (SIMD3(0, 0, 0), SIMD3(290, 0, 0)),
            body: Self.pot(mass: 2), settings: ImpulseSettings()
        ))
        #expect(abs(push.linear.x - 1500) < 0.01)
        #expect(push.linear.y == 0 && push.linear.z == 0)
        #expect(push.angular == .zero)
    }

    @Test func aBipedBodyTakesTheBipedFactor() throws {
        let push = try #require(GameplayImpulse.cone(
            force: (50, .zero), line: (SIMD3(0, 0, 0), SIMD3(0, 100, 0)),
            body: Self.pot(mass: 80, kind: .biped), settings: ImpulseSettings()
        ))
        // 0.5 x 50 x 0.04 x 150 = 150.
        #expect(abs(push.linear.y - 150) < 0.01)
    }

    @Test func noForceGivesNoPush() {
        #expect(GameplayImpulse.cone(
            force: (0, .zero), line: (SIMD3(0, 0, 0), SIMD3(1, 0, 0)),
            body: Self.pot(mass: 2), settings: ImpulseSettings()
        ) == nil)
    }

    @Test func theSphereTouchesABodyOnItsNearSide() throws {
        let sphere = ConeSphere(from: SIMD3(0, 0, 0), to: SIMD3(100, 0, 0), radius: 50)
        let contact = try #require(sphere.contact(withSphere: SIMD3(100, 80, 0), radius: 40))
        #expect(simd_distance(contact, SIMD3(100, 40, 0)) < 0.01)
        #expect(sphere.contact(withSphere: SIMD3(100, 200, 0), radius: 40) == nil)
    }

    @Test func theSphereTouchesABoxAtItsNearestPoint() throws {
        let sphere = ConeSphere(from: SIMD3(0, 0, 0), to: SIMD3(100, 0, 0), radius: 50)
        let box = ModelBounds(min: SIMD3(40, 30, -10), max: SIMD3(60, 90, 10))
        let contact = try #require(sphere.contact(withBox: box))
        #expect(simd_distance(contact, SIMD3(40, 30, 0)) < 40)
        #expect(contact.y == 30)
        let away = ModelBounds(min: SIMD3(40, 60, -10), max: SIMD3(60, 90, 10))
        #expect(sphere.contact(withBox: away) == nil)
    }

    @Test func theObjectLineIgnoresOnlyTheObjectItself() {
        let line = ConeObjectLine(from: SIMD3(0, 0, 0), to: SIMD3(100, 0, 0))
        let wall: (ShapeSweepQuery) -> ShapeSweepHit? = { _ in
            ShapeSweepHit(
                reference: FormID(0x40), distance: 50, position: SIMD3(50, 0, 0),
                normal: SIMD3(-1, 0, 0), startsOverlapping: false
            )
        }
        #expect(!line.isClear(sweep: wall, ignoring: nil))
        #expect(line.isClear(sweep: wall, ignoring: FormID(0x40)))
        #expect(line.isClear(sweep: { _ in nil }, ignoring: nil))
    }
}
