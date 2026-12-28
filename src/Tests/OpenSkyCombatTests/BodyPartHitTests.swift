// A hit through the body part it struck: which part it is, the limb damage of a projectile,
// and the blood sprayed on a nearby surface. Rules: docs/skyrim/formats/body-parts.md.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import simd
import Testing

@MainActor
struct BodyPartHitTests {
    private static let target = ReferenceKey.generated(1)
    private static let bloodSet = FormID(0x200)
    private static let fistSet = FormID(0x201)

    private static func coordinator() throws -> (CombatCoordinator, FakeCoordinatorWorld) {
        let world = FakeCoordinatorWorld()
        world.healths[target] = (100, 100)
        world.unarmedSet = fistSet
        var data = CombatSessionData(combat: .synthetic, archery: .synthetic)
        data.impacts = try impacts()
        return (CombatCoordinator(world: world, data: data), world)
    }

    /// The spray set, whose impact has no sound, as in the game, and the attackers' fists,
    /// whose impact has a decal.
    private static func impacts() throws -> MeleeImpactResolver {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: []))
        let dataSet = ImpactDataSet(
            formID: bloodSet, editorID: nil,
            entries: [ImpactDataSet.Entry(material: FormID(1), impact: FormID(0x300))]
        )
        let fist = try Impact(record: ESMFixture.record("IPCT", formID: 0x301, fields: [
            ("DNAM", ESMFixture.u32(0x500))
        ]))
        let fists = ImpactDataSet(
            formID: fistSet, editorID: nil,
            entries: [ImpactDataSet.Entry(material: FormID(1), impact: FormID(0x301))]
        )
        return MeleeImpactResolver(footsteps: FootstepStore(
            sets: [], footsteps: [], impactDataSets: [dataSet, fists], impacts: [impact, fist]
        ))
    }

    @Test func theFirstPartNodeOnTheWayToTheRootIsThePart() {
        let parts = [
            BodyPartPlacement(partType: 0, node: "NPC Spine", position: .zero, toHitChance: 100),
            BodyPartPlacement(partType: 1, node: "NPC Head", position: .zero, toHitChance: 0)
        ]
        let arm = ["NPC L Hand", "NPC L Forearm", "npc spine", "NPC Root"]
        #expect(BodyPartHitRules.struckPart(parts, along: arm)?.partType == 0)
        #expect(
            BodyPartHitRules.struckPart(parts, along: ["NPC Head", "NPC Spine"]) == nil,
            "a part with no to-hit chance ends the walk"
        )
        #expect(BodyPartHitRules.struckPart(parts, along: ["NPC Root"]) == nil)
        #expect(BodyPartHitRules.struckPart(parts, along: []) == nil)
    }

    @Test func theLimbTakesItsShareOfTheHit() {
        let part = StruckBodyPart(partType: 1, node: "NPC Head", healthPercent: 5, actorValue: 25)
        // docs/skyrim/formats/body-parts.md: base Health 200, health percent 5, damage 20 gives 200.
        #expect(BodyPartHitRules.limbDamage(20, part: part, baseHealth: 200) == 200)
        #expect(BodyPartHitRules.limbDamage(20, part: part, baseHealth: 0) == 20)
        var none = part
        none.healthPercent = 0
        #expect(BodyPartHitRules.limbDamage(20, part: none, baseHealth: 200) == 0)
    }

    @Test func anNPCsBlowBleedsOnTheSideOfTheAttacker() {
        let middle = SIMD3<Float>(100, 0, 64)
        #expect(BodyPartHitRules.blowPoint(target: middle, attacker: SIMD3(0, 0, 64))
            == SIMD3(68, 0, 64))
        #expect(BodyPartHitRules.blowPoint(target: middle, attacker: middle) == middle)
    }

    @Test func onlyAProjectileHurtsTheLimbAndThePerksScaleIt() throws {
        let (coordinator, world) = try Self.coordinator()
        world.values[Self.target] = [BodyPartHitTestsValues.health: 200]
        world.perkFactors[.adjustLimbDamage] = 1.5
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 1, node: "NPC Head", healthPercent: 5, actorValue: 25
        )
        let damage = coordinator.shared.damage
        damage.applyHealthDamage(
            10, to: Self.target, attacker: .player, kind: .ranged, at: SIMD3(0, 0, 120)
        )
        #expect(world.damage.last?.amount == 10)
        #expect(world.limbDamage.map(\.key) == [Self.target])
        #expect(world.limbDamage.map(\.index) == [25])
        #expect(world.limbDamage.first?.amount == 150)
        damage.applyHealthDamage(10, to: Self.target, attacker: nil, kind: .ranged, at: .zero)
        #expect(world.limbDamage.last?.amount == 100, "a trap has no perks")
        damage.applyHealthDamage(10, to: Self.target, attacker: .player, kind: .melee)
        damage.applyHealthDamage(10, to: Self.target, attacker: nil)
        #expect(world.limbDamage.count == 2)
    }

    @Test func aBlowLooksForThePartFromTheWeaponThatStruck() throws {
        let (coordinator, world) = try Self.coordinator()
        let damage = coordinator.shared.damage
        damage.applyHealthDamage(1, to: Self.target, attacker: .player, kind: .melee)
        #expect(world.struckAims.last?.z == PlayerCapsule.standard.height / 2)
        world.nodePoints = ["Weapon": SIMD3(40, 0, 80), "Shield": SIMD3(-40, 0, 80)]
        damage.applyHealthDamage(
            1, to: Self.target, attacker: .player, kind: .melee, at: SIMD3(60, 0, 60)
        )
        #expect(world.struckAims.last == SIMD3(40, 0, 80))
        var blow = CombatBlow(attacker: .player, handType: .dagger, baseDamage: 1)
        blow.hand = .left
        coordinator.loopWorld.applyCombatBlow(1, to: Self.target, blow: blow)
        #expect(world.struckAims.last == SIMD3(-40, 0, 80))
        damage.applyHealthDamage(
            1, to: Self.target, attacker: .player, kind: .ranged, at: SIMD3(60, 0, 60)
        )
        #expect(world.struckAims.last == SIMD3(60, 0, 60), "an arrow strikes where it touches")
    }

    @Test func anNPCsBloodStartsBesideTheMiddleOfItsTarget() throws {
        let (coordinator, world) = try Self.coordinator()
        let attacker = ReferenceKey.generated(2)
        world.actors = [
            CombatActorObservation(key: Self.target, feet: SIMD3(100, 0, 0)),
            CombatActorObservation(key: attacker, feet: .zero)
        ]
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 0, node: "NPC Spine", bloodImpactDataSet: Self.bloodSet
        )
        for _ in 0 ..< 8 {
            coordinator.shared.damage.applyHealthDamage(
                1, to: Self.target, attacker: attacker, kind: .melee
            )
        }
        #expect(!world.sweeps.isEmpty)
        #expect(world.sweeps.allSatisfy { abs($0.first.x - 68) < 0.01 })
        #expect(world.sweeps.allSatisfy { $0.direction.x > 0 })
    }

    @Test func aSwingAndAnArrowCarryTheirContactPoint() throws {
        let (coordinator, world) = try Self.coordinator()
        world.struckParts[Self.target] = StruckBodyPart(partType: 0, node: "NPC Spine")
        #expect(coordinator.meleeWorld.applyMeleeDamage(4, to: Self.target, at: SIMD3(0, 0, 60)))
        #expect(coordinator.projectileWorld.landArrow(ArrowBlow(
            4, to: Self.target, from: .generated(7), at: SIMD3(0, 0, 60)
        )).landed)
        #expect(world.damage.count == 2)
    }

    @Test func theBloodRayRunsAwayFromTheBlowAndDown() throws {
        let ray = try #require(BodyPartHitRules.bloodRay(
            hitDirection: SIMD3(10, 0, 0), jitter: .zero
        ))
        #expect(abs(ray.x - 2 / sqrtf(5)) < 0.001)
        #expect(ray.z < 0)
        #expect(BodyPartHitRules.bloodRay(hitDirection: .zero, jitter: .zero) == nil)
    }

    @Test func aBloodSetSpraysOneDecalOnTheSurfaceTheRayMeets() throws {
        let (coordinator, world) = try Self.coordinator()
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 0, node: "NPC Spine", position: SIMD3(100, 0, 60),
            bloodImpactDataSet: Self.bloodSet
        )
        world.sweepHit = ShapeSweepHit(
            reference: FormID(9), distance: 50, position: SIMD3(140, 0, 0),
            normal: SIMD3(0, 0, 1), startsOverlapping: false, material: nil
        )
        for _ in 0 ..< 8 {
            coordinator.shared.damage.applyHealthDamage(
                1, to: Self.target, attacker: .player, kind: .melee
            )
        }
        let decals = coordinator.shared.pendingCommands.filter {
            if case .placeBloodDecal = $0 {
                return true
            }
            return false
        }
        #expect(!decals.isEmpty, "a 0.75 chance lands in eight hits")
        #expect(world.sweeps.count == decals.count, "each ray that runs meets the floor")
        #expect(world.sweeps.allSatisfy { $0.maximumDistance == 512 })
        #expect(world.sweeps.allSatisfy { $0.direction.x > 0 })
    }

    /// The ground takes blood only when the hit leaves a particle or a decal on the body.
    @Test func aHitWithoutAnImpactOfItsOwnSpraysNothing() throws {
        let (coordinator, world) = try Self.coordinator()
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 0, node: "NPC Spine", position: SIMD3(100, 0, 60),
            bloodImpactDataSet: Self.bloodSet
        )
        for set in [Self.bloodSet, nil] {
            world.unarmedSet = set
            for _ in 0 ..< 8 {
                coordinator.shared.damage.applyHealthDamage(
                    1, to: Self.target, attacker: .player, kind: .melee
                )
            }
        }
        #expect(world.sweeps.isEmpty)
    }

    @Test func aBodyThatDoesNotBleedSpraysNothing() throws {
        let (coordinator, world) = try Self.coordinator()
        world.bloodless = [Self.target]
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 0, node: "NPC Spine", position: SIMD3(100, 0, 60),
            bloodImpactDataSet: Self.bloodSet
        )
        for _ in 0 ..< 8 {
            coordinator.shared.damage.applyHealthDamage(
                1, to: Self.target, attacker: .player, kind: .melee
            )
        }
        #expect(world.sweeps.isEmpty)
    }

    /// A blocked blow draws no blood, and a bash keeps the weapon clean, so both are noted.
    @Test func aBlockedBlowSpraysNothingAndTheHitSaysHowItLanded() throws {
        let (coordinator, world) = try Self.coordinator()
        let attacker = ReferenceKey.generated(2)
        world.actors = [CombatActorObservation(key: attacker, feet: SIMD3(100, 0, 0))]
        world.struckParts[.player] = StruckBodyPart(
            partType: 0, node: "NPC Spine", bloodImpactDataSet: Self.bloodSet
        )
        let melee = try #require(coordinator.melee)
        melee.handleGraphEvents([CombatGraphNames.blockStart])
        var blow = CombatBlow(attacker: attacker, handType: .sword, baseDamage: 5)
        for _ in 0 ..< 8 {
            coordinator.loopWorld.applyCombatBlow(5, to: .player, blow: blow)
        }
        #expect(world.sweeps.isEmpty)
        melee.handleGraphEvents([CombatGraphNames.blockStop])
        blow.kind = .bash
        coordinator.loopWorld.applyCombatBlow(5, to: .player, blow: blow)
        let hits = coordinator.takeCommands().compactMap { command -> CombatHitRecord? in
            guard case let .drewBlood(hit, target: .player) = command else { return nil }
            return hit
        }
        #expect(hits.map(\.wasBlocked) == Array(repeating: true, count: 8) + [false])
        #expect(hits.map(\.isBash) == Array(repeating: false, count: 8) + [true])
        #expect(hits.allSatisfy { $0.point != nil }, "a blow from middle to middle has a point")
    }

    @Test func theNearerOfTheLandAndAPlacedSurfaceTakesTheBlood() throws {
        let (coordinator, world) = try Self.coordinator()
        world.struckParts[Self.target] = StruckBodyPart(
            partType: 0, node: "NPC Spine", position: SIMD3(100, 0, 60),
            bloodImpactDataSet: Self.bloodSet
        )
        world.sweepHit = ShapeSweepHit(
            reference: FormID(9), distance: 300, position: SIMD3(400, 0, 0),
            normal: SIMD3(1, 0, 0), startsOverlapping: false, material: nil
        )
        world.groundHitResult = TerrainRayHit(
            position: SIMD3(130, 0, 0), normal: SIMD3(0, 0, 1), distance: 40
        )
        for _ in 0 ..< 8 {
            coordinator.shared.damage.applyHealthDamage(
                1, to: Self.target, attacker: .player, kind: .melee
            )
        }
        let places = coordinator.shared.pendingCommands.compactMap { command -> SIMD3<Float>? in
            guard case let .placeBloodDecal(_, at: position, normal: _) = command
            else { return nil }
            return position
        }
        #expect(!places.isEmpty)
        #expect(places.allSatisfy { $0 == SIMD3(130, 0, 0) })
    }
}

private enum BodyPartHitTestsValues {
    static let health: Int32 = 24
}
