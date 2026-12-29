// What an NPC archer's shot does to its quiver, through the combat loop's world.

import Foundation
@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatNPCArcherShotTests {
    private static let foe = ReferenceKey.generated(7)

    /// Only a teammate of the player uses up its arrows.
    @Test func theArrowsOfAnyOtherArcherDoNotRunOut() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try CombatCoordinator(
            world: world, data: CombatSessionData(
                combat: .synthetic, archery: .synthetic, items: Self.archerItems()
            )
        )
        world.equipped[Self.foe] = [
            (item: FormID(0x800), temperLevel: 0), (item: FormID(0x810), temperLevel: 0)
        ]
        world.emptyQuivers = [Self.foe]
        let part = coordinator.loopWorld
        let shot = CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0)),
            targetVelocity: .zero, bow: part.combatWeapon(of: Self.foe)
        )
        #expect(part.fireCombatArrow(shot))
        #expect(world.spentAmmunition.isEmpty)
        world.teammates = [Self.foe]
        #expect(!part.fireCombatArrow(shot))
    }

    /// A teammate with a bow and arrows fires one; the aim draws from the session's random.
    @Test func anNPCArcherFiresAnArrowFromItsQuiver() throws {
        let world = FakeCoordinatorWorld()
        world.teammates = [Self.foe]
        let items = try Self.archerItems()
        let coordinator = CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
        world.equipped[Self.foe] = [
            (item: FormID(0x800), temperLevel: 0), (item: FormID(0x810), temperLevel: 0)
        ]
        let archery = try #require(ActorValueIdentity.index(named: "Archery"))
        world.values[Self.foe] = [archery: 40]
        let part = coordinator.loopWorld
        let before = coordinator.shared.archeryRandom
        _ = part.fireCombatArrow(CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0)),
            targetVelocity: SIMD3(0, 100, 0), bow: part.combatWeapon(of: Self.foe)
        ))
        #expect(coordinator.shared.archeryRandom != before)
        // (7 + 8) at Archery 40, where an NPC's factor is 1.8.
        let arrow = coordinator.shared.archery?.projectiles.live.first?.payload.arrow
        #expect(abs((arrow?.damage.applied ?? 0) - 27) < 0.001)
        #expect(world.spentAmmunition.map(\.item) == [FormID(0x810)])
        #expect(world.spentAmmunition.map(\.key) == [Self.foe])
        // The aim leads a moving target along its velocity.
        let shooter = CombatActorObservation(key: Self.foe, feet: .zero)
        let aim = try #require(part.combatAimPoint(
            of: shooter, at: SIMD3(1000, 0, 0), velocity: SIMD3(0, 100, 0)
        ))
        #expect(aim.y > 0)
        world.equipped[Self.foe] = [(item: FormID(0x800), temperLevel: 0)]
        #expect(part.combatAimPoint(of: shooter, at: SIMD3(1000, 0, 0), velocity: .zero) == nil)
        #expect(!part.fireCombatArrow(CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0)),
            targetVelocity: .zero, bow: part.combatWeapon(of: Self.foe)
        )))
        // With the arrow equipped again but the quiver empty, no shot is taken.
        world.equipped[Self.foe] = [
            (item: FormID(0x800), temperLevel: 0), (item: FormID(0x810), temperLevel: 0)
        ]
        world.emptyQuivers = [Self.foe]
        #expect(!part.fireCombatArrow(CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0)),
            targetVelocity: .zero, bow: part.combatWeapon(of: Self.foe)
        )))
        #expect(world.spentAmmunition.count == 1)
    }

    /// The archer aims at the body point the world names, and at the middle of the capsule
    /// of an actor without body points.
    @Test func theArrowIsAimedAtTheBodyPointOfTheTarget() {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        let shots = CombatLoopWorldPart.ArcheryShots(owner: coordinator.loopWorld)
        let feet = SIMD3<Float>(1000, 0, 0)
        var shot = CombatArrowShot(
            shooter: CombatActorObservation(key: Self.foe, feet: .zero),
            target: MeleeTarget(key: .player, feet: feet), targetVelocity: .zero, bow: .unarmed
        )
        #expect(shots.aimedPoint(of: shot, aimsLow: false)
            == SIMD3(1000, 0, shot.target.capsule.centreHeight))
        world.aimPoints[.player] = SIMD3(1000, 0, 19)
        #expect(shots.aimedPoint(of: shot, aimsLow: false) == SIMD3(1000, 0, 19))
        #expect(shots.aimedPoint(of: shot, aimsLow: true) == feet)
        shot.aim = SIMD3(1, 2, 3)
        #expect(shots.aimedPoint(of: shot, aimsLow: false) == SIMD3(1, 2, 3))
    }

    /// A hunting bow, an iron arrow, and the arrow's flyable projectile.
    static func archerItems() throws -> ItemDefinitionStore {
        var bowFields = ESMFixture.field("EDID", ESMFixture.zstring("HuntingBow"))
        bowFields += ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 50, weight: 7, damage: 7)
        )
        bowFields += ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: 7, speed: 1, reach: 1, flags: 0
        ))
        var projectile = Data()
        projectile.appendUInt16(0)
        projectile.appendUInt16(0x01)
        projectile.appendUInt32(Float(1).bitPattern)
        projectile.appendUInt32(Float(3000).bitPattern)
        projectile.appendUInt32(Float(8000).bitPattern)
        let records = [
            ESMFixture.record("WEAP", formID: 0x800, data: bowFields),
            ESMFixture.record(
                "AMMO", formID: 0x810,
                data: ESMFixture.field("EDID", ESMFixture.zstring("IronArrow"))
                    + ESMFixture.field("DATA", InventoryFixture.ammoData(
                        projectile: 0x820, flags: 0x04, damage: 8, value: 1, weight: 0
                    ))
            ),
            ESMFixture.record(
                "PROJ", formID: 0x820,
                data: ESMFixture.field("EDID", ESMFixture.zstring("ArrowProjectile"))
                    + ESMFixture.field("DATA", projectile)
            )
        ]
        return try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: records))
    }
}
