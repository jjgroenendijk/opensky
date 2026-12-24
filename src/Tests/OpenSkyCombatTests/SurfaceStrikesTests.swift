// What a melee swing strikes behind the actors, and which impact it plays there.
// Rules: docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct SurfaceStrikesTests {
    private static let guardKey = ReferenceKey.generated(3)
    private static let barrel = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let sword = FormID(0x800)
    private static let shield = FormID(0x900)
    private static let plainShield = FormID(0x901)
    private static let stone = FormID(0x40)
    private static let contact = SIMD3<Float>(90, 0, 112)

    /// Each set gives the impact 0x100 above it on stone.
    private enum Sets {
        static let sword = FormID(0x200)
        static let swordBash = FormID(0x201)
        static let shieldBash = FormID(0x202)
        static let unarmed = FormID(0x203)
    }

    private let world = FakeCoordinatorWorld()
    private let coordinator: CombatCoordinator

    init() throws {
        var data = try CombatSessionData(
            combat: .synthetic, archery: .synthetic, items: Self.items()
        )
        data.impacts = try Self.impacts()
        coordinator = CombatCoordinator(world: world, data: data)
        world.calls.surfaceHit = ShapeSweepHit(
            reference: FormID(0x50), distance: 90, position: Self.contact,
            normal: SIMD3(-1, 0, 0), startsOverlapping: false, material: Self.stone
        )
        world.calls.objectKeys = [FormID(0x50): Self.barrel]
    }

    private static func items() throws -> ItemDefinitionStore {
        let fists = ESMFixture.field("EDID", ESMFixture.zstring("Unarmed"))
            + ESMFixture.field(
                "DATA", InventoryFixture.weaponData(value: 0, weight: 0, damage: 4)
            )
            + ESMFixture.field("INAM", ESMFixture.u32(Sets.unarmed.rawValue))
        let shields = [(shield, true), (plainShield, false)].map { id, hasBashSet in
            ESMFixture.record(
                "ARMO", formID: id.rawValue,
                data: ESMFixture.field("BOD2", ESMFixture.u32(1 << 9, 0))
                    + (hasBashSet ? ESMFixture.field(
                        "BIDS", ESMFixture.u32(Sets.shieldBash.rawValue)
                    ) : Data())
            )
        }
        return try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: [
            ESMFixture.record("WEAP", formID: 0x1F4, data: fists)
        ] + shields))
    }

    private static func impacts() throws -> MeleeImpactResolver {
        let sets = [Sets.sword, Sets.swordBash, Sets.shieldBash, Sets.unarmed]
        return try MeleeImpactResolver(footsteps: FootstepStore(
            sets: [], footsteps: [],
            impactDataSets: sets.map { set in
                ImpactDataSet(formID: set, editorID: nil, entries: [
                    ImpactDataSet.Entry(material: stone, impact: FormID(set.rawValue + 0x100))
                ])
            },
            impacts: sets.map {
                try Impact(record: ESMFixture.record(
                    "IPCT", formID: $0.rawValue + 0x100, fields: []
                ))
            }
        ))
    }

    /// The player stands at the origin, so the guard swings from a place beside him.
    private static func swing(
        _ hand: CombatHandType? = .sword, isBash: Bool = false, by attacker: ReferenceKey = guardKey
    ) -> SurfaceSwing {
        var weapon = MeleeWeaponProfile(
            damage: 10, reach: 1, weapon: hand.map { _ in sword },
            impactDataSet: Sets.sword, handType: hand ?? .handToHand
        )
        weapon.bashImpactDataSet = Sets.swordBash
        return SurfaceSwing(
            attacker: attacker, origin: SIMD3(0, attacker == .player ? 0 : 500, 112),
            direction: SIMD3(1, 0, 0),
            weapon: weapon, isBash: isBash
        )
    }

    /// The impact records the last strike asked for, with the Unarmed mark.
    private var played: [(impact: UInt32, usesUnarmed: Bool)] {
        coordinator.shared.pendingCommands.compactMap {
            guard case let .strikeSurface(strike, at: _) = $0 else { return nil }
            return (strike.impact.formID.rawValue, strike.usesUnarmedSet)
        }
    }

    @Test func theStruckObjectGetsItsEventAndTheImpactOfItsMaterial() {
        #expect(coordinator.loopWorld.strikeSurface(Self.swing()) == Self.barrel)
        #expect(world.calls.objectHits == [
            ScriptHitEvent(target: Self.barrel, aggressor: Self.guardKey, source: Self.sword)
        ])
        #expect(played.map(\.impact) == [0x300])
        #expect(played.map(\.usesUnarmed) == [false])
        world.calls.objectKeys = [:]
        #expect(coordinator.loopWorld.strikeSurface(Self.swing()) == nil, "a wall is no object")
        #expect(played.count == 2)
        world.calls.surfaceHit = nil
        #expect(coordinator.loopWorld.strikeSurface(Self.swing()) == nil)
        #expect(played.count == 2, "a swing that touches nothing plays nothing")
    }

    @Test(arguments: [
        (nil, 64), (.greatsword, 112), (.battleaxe, 112), (.sword, 150), (.dagger, 150)
    ] as [(CombatHandType?, Float)])
    func theWeaponGivesTheLength(hand: CombatHandType?, length: Float) {
        _ = coordinator.meleeWorld.strikeSurface(Self.swing(hand))
        #expect(world.calls.surfaceQueries.map(\.maximumDistance) == [length])
        #expect(world.calls.surfaceQueries.map(\.radius) == [12])
        _ = coordinator.meleeWorld.strikeSurface(Self.swing(hand, isBash: true))
        #expect(world.calls.surfaceQueries.last?.maximumDistance == (hand == nil ? 150 : length))
    }

    @Test func bareHandsUseTheUnarmedWeapon() {
        _ = coordinator.loopWorld.strikeSurface(Self.swing(nil))
        #expect(world.calls.objectHits.map(\.source) == [FormID(0x1F4)])
        #expect(played.map(\.impact) == [0x303])
        #expect(played.map(\.usesUnarmed) == [true])
    }

    @Test func aBashPlaysTheSetOfTheItemThatBashes() {
        let bash = Self.swing(.greatsword, isBash: true)
        _ = coordinator.loopWorld.strikeSurface(bash)
        world.equipped[Self.guardKey] = [(item: Self.shield, temperLevel: 0)]
        _ = coordinator.loopWorld.strikeSurface(bash)
        world.equipped[Self.guardKey] = [(item: Self.plainShield, temperLevel: 0)]
        _ = coordinator.loopWorld.strikeSurface(bash)
        #expect(played.map(\.impact) == [0x301, 0x302, 0x303])
        #expect(played.map(\.usesUnarmed) == [false, false, true])
        #expect(world.calls.objectHits.map(\.source) == [
            Self.sword, Self.shield, Self.plainShield
        ])
        #expect(world.calls.objectHits.allSatisfy { !$0.isBashAttack })
        #expect(world.calls.surfaceQueries.map(\.maximumDistance) == [112, 150, 150])
    }

    @Test func aMaterialWithoutAnEntryPlaysNothing() {
        world.calls.surfaceHit?.material = FormID(0x41)
        #expect(coordinator.loopWorld.strikeSurface(Self.swing()) == Self.barrel)
        #expect(played.isEmpty)
    }

    @Test func anActorBeforeTheWallTakesTheSwing() {
        world.actors = [CombatActorObservation(key: .generated(4), feet: SIMD3(60, 0, 0))]
        #expect(coordinator.meleeWorld.strikeSurface(Self.swing(by: .player)) == nil)
        #expect(played.isEmpty)
        #expect(world.calls.objectHits.isEmpty)
        world.actors = [CombatActorObservation(key: .generated(4), feet: SIMD3(400, 0, 0))]
        #expect(coordinator.meleeWorld.strikeSurface(Self.swing(by: .player)) == Self.barrel)
    }

    @Test func thePlayerLooksFromTheCameraOrFromTheEyesInThirdPerson() {
        let melee = coordinator.meleeWorld
        #expect(melee.meleeView == nil)
        for isFirstPerson in [true, false] {
            world.playerShooter = ProjectileShooter(
                key: .player, origin: SIMD3(0, -300, 200), aim: SIMD3(0, 1, 0),
                isFirstPerson: isFirstPerson, location: nil
            )
            #expect(melee.meleeView?.direction == SIMD3(0, 1, 0))
            #expect(melee.meleeView?.origin == (isFirstPerson
                    ? SIMD3(0, -300, 200) : SIMD3(0, 0, PlayerCapsule.standard.eyeHeight)))
        }
    }

    @Test func theWorldKnowsItsGhostsAndTheSolidLayers() {
        world.calls.ghosts = [Self.guardKey]
        #expect(coordinator.loopWorld.isGhost(Self.guardKey))
        #expect(!coordinator.loopWorld.isGhost(.player))
        #expect([nil, 1, 4, 13].allSatisfy(SurfaceSwing.meets))
        #expect(![7, 11, 12, 19, 27].contains(where: SurfaceSwing.meets))
    }
}
