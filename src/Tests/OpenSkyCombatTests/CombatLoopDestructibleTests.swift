// An NPC's blow that reaches no actor strikes what is in front of its eyes.
// Rules: docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatLoopDestructibleTests {
    private typealias Fixture = CombatLoopFixture
    private static let barrel = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x730)

    /// The opponent stands at +x and swings toward the player at the origin.
    private static func fight(_ setUp: (FakeCombatWorld) -> Void) -> FakeCombatWorld {
        let (runtime, world) = Fixture.session()
        world.struckObject = barrel
        setUp(world)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: Fixture.cycleSeconds * 2)
        return world
    }

    @Test func aBlowThatReachesTheFoeStrikesNoObject() {
        let world = Self.fight { _ in }
        #expect(world.surfaceSwings.isEmpty)
        #expect(world.objectDamage.isEmpty)
    }

    @Test func aBlowAtAGhostAlsoStrikesTheObjectBehindIt() throws {
        let world = Self.fight { $0.ghosts = [$0.player.key] }
        #expect((world.objectDamage[Self.barrel] ?? 0) > 0)
        let swing = try #require(world.surfaceSwings.first)
        #expect(swing.attacker == Fixture.opponent)
        #expect(swing.origin == Fixture.closeFeet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight))
        #expect(swing.direction.z == 0)
        #expect(abs(simd_length(swing.direction) - 1) < 0.0001)
        #expect(!swing.isBash)
    }
}
