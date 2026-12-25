// The push a swing gives the loose object it meets.
// Rules: docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct SurfacePushTests {
    private static let guardKey = ReferenceKey.generated(3)
    private static let bucket = ReferenceKey.generated(9)
    private static let contact = SIMD3<Float>(90, 0, 112)

    private let world = FakeCoordinatorWorld()
    private let bodies = FakeImpulseWorld()
    private let coordinator: CombatCoordinator

    init() {
        coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        coordinator.explosions.impulses = ImpulseRuntime(world: bodies)
        bodies.bodies = [Self.body()]
        world.calls.surfaceHit = ShapeSweepHit(
            reference: FormID(0x50), distance: 90, position: Self.contact,
            normal: SIMD3(-1, 0, 0), startsOverlapping: false, material: nil
        )
    }

    private static func body(mass: Float = 15, kind: ImpulseBodyKind = .clutter) -> ImpulseBody {
        ImpulseBody(
            key: bucket, reference: FormID(0x50), position: SIMD3(100, 0, 112),
            mass: mass, boundingRadius: 10, kind: kind
        )
    }

    private static func swing(
        weight: Float = 1, hand: MeleeStrikeHand = .right, isBash: Bool = false
    ) -> SurfaceSwing {
        SurfaceSwing(
            attacker: guardKey, origin: SIMD3(0, 500, 112), direction: SIMD3(1, 0, 0),
            weapon: MeleeWeaponProfile(
                damage: 10, reach: 1, weapon: FormID(0x800), handType: .sword, weight: weight
            ),
            isBash: isBash, hand: hand
        )
    }

    /// Notes the grips at `before`, then puts both hands at `after`.
    private func moveGrips(_ before: SIMD3<Float>, _ after: SIMD3<Float>) {
        world.nodePoints = ["Weapon": before, "Shield": before]
        coordinator.loopWorld.noteGrips(of: Self.guardKey)
        world.nodePoints = ["Weapon": after, "Shield": before + SIMD3(0, 0, 9)]
    }

    @Test func aSwingPushesTheObjectAlongThePathOfItsGrip() {
        moveGrips(SIMD3(0, 0, 100), SIMD3(0, 40, 100))
        _ = coordinator.loopWorld.strikeSurface(Self.swing())
        #expect(bodies.impulses == [BodyImpulse(
            key: Self.bucket, linear: SIMD3(0, 3000, 0), point: Self.contact, angularScale: 1
        )])
        #expect(coordinator.impulses?.events == [
            .push(Self.bucket, impulse: 3000, cause: .melee)
        ])
        _ = coordinator.loopWorld.strikeSurface(Self.swing(hand: .left))
        #expect(bodies.impulses.last?.linear == SIMD3(0, 0, 3000), "the left hand has its own")
    }

    @Test func withoutAnEarlierPlaceOrAPathNothingIsPushed() {
        world.nodePoints = ["Weapon": SIMD3(0, 40, 100)]
        _ = coordinator.loopWorld.strikeSurface(Self.swing())
        moveGrips(SIMD3(0, 40, 100), SIMD3(0, 40, 100))
        _ = coordinator.loopWorld.strikeSurface(Self.swing())
        #expect(bodies.impulses.isEmpty)
    }

    @Test func aFixedObjectTakesNoPush() {
        bodies.bodies = []
        moveGrips(SIMD3(0, 0, 100), SIMD3(0, 40, 100))
        _ = coordinator.loopWorld.strikeSurface(Self.swing())
        #expect(bodies.impulses.isEmpty)
    }

    /// A bash counts the item in the left hand; without one, its own weapon.
    @Test func aBashCountsTheShieldAndMovesTheRightHand() throws {
        var data = CombatSessionData(combat: .synthetic, archery: .synthetic)
        let shield = FormID(0x900)
        data.items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [
            ESMFixture.record("ARMO", formID: shield.rawValue, data: ESMFixture.field(
                "BOD2", ESMFixture.u32(1 << 9, 0)
            ) + ESMFixture.field(
                "DATA", InventoryFixture.valueWeightData(value: 1, weight: 1)
            ))
        ]))
        let armed = CombatCoordinator(world: world, data: data)
        armed.explosions.impulses = ImpulseRuntime(world: bodies)
        world.nodePoints = ["Weapon": SIMD3(0, 0, 100)]
        armed.loopWorld.noteGrips(of: Self.guardKey)
        world.nodePoints = ["Weapon": SIMD3(0, 40, 100)]
        let bash = Self.swing(weight: 9, isBash: true)
        _ = armed.loopWorld.strikeSurface(bash)
        world.equipped[Self.guardKey] = [(item: shield, temperLevel: 0)]
        _ = armed.loopWorld.strikeSurface(bash)
        #expect(bodies.impulses.map(\.linear) == [SIMD3(0, 3750, 0), SIMD3(0, 3000, 0)])
    }

    @Test func theAttackDataNamesTheHandOfABash() {
        var attack = RaceAttack.Properties()
        #expect(NPCLaunchNode.bashHand(of: nil) == .right)
        #expect(NPCLaunchNode.bashHand(of: attack) == .right)
        attack.flags = [.bash, .leftHand]
        #expect(NPCLaunchNode.bashHand(of: attack) == .left)
    }

    struct Strength {
        var weight: Float = 20
        var mass: Float = 15
        var kind = ImpulseBodyKind.clutter
        let push: Float
    }

    /// Weight plus 3 counts up to 5; a body below mass 15 takes its share of the push.
    @Test(arguments: [
        Strength(weight: 0, push: 2250), Strength(weight: 1, mass: 40, push: 3000),
        Strength(weight: 2, push: 3750), Strength(push: 3750), Strength(mass: 5, push: 1250),
        Strength(weight: 0, kind: .biped, push: 11250)
    ])
    func weaponAndBodyGiveTheStrength(expected: Strength) throws {
        let impulse = try #require(GameplayImpulse.swing(
            weaponWeight: expected.weight, grip: (.zero, SIMD3(3, 0, 0)), point: Self.contact,
            body: Self.body(mass: expected.mass, kind: expected.kind)
        ))
        #expect(abs(impulse.linear.x - expected.push) < 0.01)
    }
}
