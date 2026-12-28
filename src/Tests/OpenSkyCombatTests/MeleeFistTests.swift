// The left button without a weapon: the left punch, its power attack, the power attack of
// both fists, and the wait for both buttons after a dual press.
// See docs/skyrim/combat/attack-input.md.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct MeleeFistTests {
    private static func unarmed(_ world: FakeMeleeWorld) -> MeleeCombatRuntime {
        world.stamina = 500
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 1)
        runtime.leftWeapon = .unarmed
        runtime.finishDraw()
        return runtime
    }

    private static func starts(_ world: FakeMeleeWorld) -> [String] {
        world.raised.filter(CombatGraphNames.strikeStarts.contains)
    }

    @Test func theLeftButtonPunchesWithAnEmptyHand() {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)

        runtime.acceptFrame(MeleeIntent(deltaTime: 0.05, leftAttackHeld: true))
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.05))

        #expect(Self.starts(world) == [CombatGraphNames.attackStartUnarmedLeft])
        #expect(runtime.strikeHand == .left)
        runtime.handleGraphEvents([CombatGraphNames.attackStartUnarmedLeft])
        #expect(runtime.state.swingID == 1)
    }

    /// A press that could still become a dual press is dropped by a release before 0.05 s.
    @Test func aTapInsideTheDualWindowStartsNothing() {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)
        let release = MeleeIntent(deltaTime: 0.02)

        runtime.acceptFrame(MeleeIntent(deltaTime: 0.04, leftAttackHeld: true))
        runtime.acceptFrame(release)
        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.04))
        runtime.acceptFrame(release)
        #expect(Self.starts(world).isEmpty)

        runtime.requestAttack()
        runtime.acceptFrame(release)
        #expect(Self.starts(world) == [CombatGraphNames.attackStart])
    }

    /// A shield leaves no dual strike to wait for, so the shortest tap swings.
    @Test func aTapWithoutADualStrikeSwings() {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)
        runtime.leftWeapon = nil
        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.02))
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02))
        #expect(Self.starts(world) == [CombatGraphNames.attackStart])
    }

    /// The idle has no direction, and it wants a player who does not sneak.
    @Test(arguments: [false, true]) func aHeldLeftPunchPowersUpUnlessSneaking(sneaking: Bool) {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)
        world.attacker.isSneaking = sneaking

        runtime.acceptFrame(MeleeIntent(deltaTime: 0.4, moveRight: 1, leftAttackHeld: true))

        let starts = sneaking ? [] : [CombatGraphNames.attackPowerStartUnarmedLeft]
        #expect(Self.starts(world) == starts)
        runtime.handleGraphEvents(starts + [CombatGraphNames.hitFrame])
        #expect(world.staminaPaid == (sneaking ? [] : [42]))
    }

    /// The install has a power attack for both fists, and no plain dual punch.
    @Test func bothFistsPowerAttackTogetherButHaveNoPlainDualPunch() {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)
        let both = MeleeIntent(
            attack: true, attackHeld: true, deltaTime: 0.02, leftAttackHeld: true
        )

        runtime.acceptFrame(both)
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02))
        #expect(Self.starts(world).isEmpty)

        runtime.acceptFrame(both)
        runtime.acceptFrame(MeleeIntent(attackHeld: true, deltaTime: 0.4, leftAttackHeld: true))
        #expect(Self.starts(world) == [CombatGraphNames.attackPowerStartUnarmedDual])
    }

    /// The left button stays down after the dual press, so new right presses do nothing.
    @Test func afterADualPressInputWaitsForBothButtons() {
        let world = FakeMeleeWorld()
        let runtime = Self.unarmed(world)
        let sword = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword)
        runtime.weapon = sword
        runtime.leftWeapon = sword

        runtime.acceptFrame(MeleeIntent(
            attack: true, attackHeld: true, deltaTime: 0.02, leftAttackHeld: true
        ))
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02, leftAttackHeld: true))
        #expect(Self.starts(world) == [CombatGraphNames.attackStartDualWield])

        runtime.acceptFrame(MeleeIntent(
            attack: true, attackHeld: true, deltaTime: 0.02, leftAttackHeld: true
        ))
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02, leftAttackHeld: true))
        #expect(Self.starts(world).count == 1)

        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02))
        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.05))
        runtime.acceptFrame(MeleeIntent(deltaTime: 0.02))
        #expect(Self.starts(world).last == CombatGraphNames.attackStart)
        #expect(Self.starts(world).count == 2)
    }
}
