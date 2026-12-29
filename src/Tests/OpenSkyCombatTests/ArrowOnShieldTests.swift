// An arrow on a shield: it blocks only while its holder blocks and only where the arrow
// meets it, it costs stamina, and it teaches Block.
// See docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield.

import Foundation
@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct ArrowOnShieldTests {
    private static let foe = ReferenceKey.generated(7)
    private static let shield = FormID(0x900)

    /// The player wears a shield of rating 20 whose `BAMT` is 0x55, and may hold it up.
    private static func session(
        blocking: Bool = true
    ) throws -> (coordinator: CombatCoordinator, world: FakeCoordinatorWorld) {
        var fields = ESMFixture.field("BOD2", ESMFixture.u32(1 << 9, 0))
        fields += ESMFixture.field("BAMT", ESMFixture.u32(0x55))
        fields += ESMFixture.field("DNAM", ESMFixture.u32(2000))
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [
            ESMFixture.record("ARMO", formID: shield.rawValue, data: fields)
        ]))
        let world = FakeCoordinatorWorld()
        world.actors = [CombatActorObservation(key: foe, feet: SIMD3(300, 0, 0))]
        world.equipped[.player] = [(item: shield, temperLevel: 0)]
        let coordinator = CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
        if blocking {
            try #require(coordinator.melee).handleGraphEvents([CombatGraphNames.blockStart])
        }
        return (coordinator, world)
    }

    private static func arrow(on shield: ShieldStrike?, from shooter: ReferenceKey) -> ArrowBlow {
        var blow = ArrowBlow(20, to: .player, from: shooter, at: .zero)
        blow.shield = shield
        return blow
    }

    /// Block 15 gives (1 + 1.5 x 0.15) x 20 x 0.2 / 100 + 0.45 = 0.499.
    @Test func aRaisedShieldStopsItsShare() throws {
        let (coordinator, world) = try Self.session()
        let result = coordinator.projectileWorld.landArrow(
            Self.arrow(on: ShieldStrike(), from: Self.foe)
        )
        #expect(result.landed)
        #expect(abs(result.damage.blockedFraction - 0.499) < 0.0001)
        #expect(result.damage.block == .shield(baseArmorRating: 20))
        let taken = try #require(world.damage.first?.amount)
        #expect(abs(taken - result.damage.applied) < 0.0001)
        #expect(coordinator.projectileWorld.shieldBlockMaterial(of: .player) == FormID(0x55))
        let use = try #require(world.skillUses.first { $0.action == .blockedBlow })
        #expect(use.actor == .player)
        #expect(abs(use.amount - (result.damage.incoming - result.damage.applied)) < 0.0001)
        let flashes = coordinator.takeCommands().filter {
            if case .playerHit(attacker: nil, strength: _) = $0 { true } else { false }
        }
        #expect(flashes.count == 1)
    }

    @Test func aLoweredShieldAndTheBodyBehindARaisedOneStopNothing() throws {
        let lowered = try Self.session(blocking: false).coordinator.projectileWorld
        #expect(!lowered.landArrow(Self.arrow(on: ShieldStrike(), from: Self.foe))
            .damage.wasBlocked)
        let raised = try Self.session().coordinator.projectileWorld
        #expect(!raised.landArrow(Self.arrow(on: nil, from: Self.foe)).damage.wasBlocked)
    }

    /// A trap's dart is blocked too, but teaches nothing.
    @Test func onlyAnActorsArrowTeachesBlock() throws {
        let (coordinator, world) = try Self.session()
        let result = coordinator.projectileWorld.landArrow(
            Self.arrow(on: ShieldStrike(), from: .generated(99))
        )
        #expect(result.damage.wasBlocked)
        #expect(world.skillUses.isEmpty)
    }

    /// Only a struck shield deflects, and the damage lands all the same.
    @Test func aDeflectedArrowStillHurts() throws {
        let (coordinator, world) = try Self.session(blocking: false)
        world.perkAddends[.modShieldDeflectArrowChance] = 100
        let part = coordinator.projectileWorld
        #expect(!part.landArrow(Self.arrow(on: nil, from: Self.foe)).isDeflected)
        let result = part.landArrow(Self.arrow(on: ShieldStrike(), from: Self.foe))
        #expect(result.isDeflected && result.landed)
        #expect(world.damage.count == 2)
    }

    @Test func aBlockedArrowCostsStaminaAndPlaysTheBlockHit() throws {
        let (coordinator, world) = try Self.session()
        let blow = coordinator.projectileWorld.landArrow(
            Self.arrow(on: ShieldStrike(), from: Self.foe)
        )
        var trace = ProjectileTrace(
            endPosition: .zero, flightTime: 0, travelled: 0, drop: 0, outcome: .hitActor,
            target: .player, appliedDamage: blow.damage.applied, material: nil, stuck: false,
            spellHit: nil, provokes: true
        )
        trace.shooter = Self.foe
        trace.blow = blow
        let loop = try #require(coordinator.loop)
        _ = ArrowReactions(shared: coordinator.shared, loop: loop).land(trace, bow: .unarmed)
        #expect(world.staminaDamage.map(\.key) == [.player])
        #expect(world.raisedEvents.contains(CombatGraphNames.blockHitStart))
        let hit = try #require(coordinator.shared.hitReactions.last?.hit)
        #expect(hit.facts.targetBlocks && hit.wasBlocked)
    }

    /// The nearest body on the line is struck: the shield before the chest, or the chest.
    @Test func theLineMeetsTheNearestBody() throws {
        let world = FakeRagdollSessionWorld()
        world.ragdollResidents = [RagdollResident(key: Self.foe, position: .zero)]
        world.attachments = [
            ResolvedAttachment(modelPath: "quiver.nif", bone: "Bone1"),
            ResolvedAttachment(modelPath: "none.nif", bone: "Bone1", isWeapon: true),
            ResolvedAttachment(modelPath: "shield.nif", bone: "bone1", isShield: true)
        ]
        var loads: [String] = []
        // The nearest body is looked for among those that name a body part.
        let body = RagdollFixture.definition(
            boneCount: 3, joints: RagdollFixture.limb().definition.joints, parts: [1, 2, 3]
        )
        let coordinator = RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(
                loadDefinition: { _, _, _ in body },
                loadCarriedModel: { path, _ in
                    loads.append(path)
                    return path == "shield.nif" ? CarriedModelFixture.box(
                        halfExtents: SIMD3(18, 2, 18), at: SIMD3(0, 40, 0)
                    ) : nil
                }
            )
        )
        // The fixture's bodies stand at x -16 to 16, and the shield at 6 to 42.
        let middle = SIMD3<Float>(10, 0, 120)
        func strike(from offset: SIMD3<Float>) -> ActorBodyStrike? {
            coordinator.bodyStrike(on: Self.foe, along: RaySegment(
                origin: middle + offset, direction: simd_normalize(-offset), maximumDistance: 512
            ))
        }
        let front = try #require(strike(from: SIMD3(0, 256, 0)))
        #expect(front.shield != nil)
        #expect(abs(front.position.y - 42) < 0.01)
        #expect(front.normal.y > 0.99)
        let back = try #require(strike(from: SIMD3(0, -256, 0)))
        #expect(back.shield == nil)
        #expect(loads == ["none.nif", "shield.nif"], "each model is read once")
        let beside = try #require(coordinator.bodyStrike(on: Self.foe, along: RaySegment(
            origin: SIMD3(-4000, 5000, 120), direction: SIMD3(1, 0, 0), maximumDistance: 8000
        )))
        #expect(beside.shield == nil)
        #expect(beside.normal == SIMD3(-1, 0, 0), "a line that meets no body strikes the nearest")
        #expect(coordinator.bodyStrike(on: .generated(99), along: RaySegment(
            origin: .zero, direction: SIMD3(1, 0, 0), maximumDistance: 1
        )) == nil)
    }
}
