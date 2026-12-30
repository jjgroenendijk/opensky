// What a fighter reads from the session's world: weapons it could pick up, shots that come at
// it, whom a touch reaches, and whom it would see from another place.

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
private struct FixedPickups: CombatPickupPort {
    var places: [CombatWeaponPlace] = []
    var staffs: [FormID: NPCMagicSource] = [:]

    func weapons(
        near feet: SIMD3<Float>, within reach: Float, for _: ReferenceKey
    ) -> [CombatWeaponPlace] {
        places.filter { simd_distance($0.point, feet) <= reach }
    }

    func staff(_ item: FormID, of _: ReferenceKey) -> NPCMagicSource? {
        staffs[item]
    }

    func mayPickUp(_: ReferenceKey) -> Bool {
        true
    }

    func walkLength(of _: ReferenceKey, _: CombatWalk) -> Float? {
        nil
    }

    func isThere(_: CombatPickupGoal) -> Bool {
        true
    }

    func play(_: CombatPickupGoal, by _: ReferenceKey) -> CombatPickupClip {
        .none
    }

    func take(
        _: CombatPickupGoal, by _: ReferenceKey, asTeammate _: Bool
    ) -> CombatPickupTake {
        .taken
    }
}

@MainActor
struct CombatWorldSensesTests {
    private static let foe = ReferenceKey.generated(7)
    private static let other = ReferenceKey.generated(8)
    private static let sword = FormID(0x800)
    private static let staff = FormID(0x801)
    private static let playersOnly = FormID(0x802)
    private static let playerOnlyFlag: UInt32 = 0x01

    private let world = FakeCoordinatorWorld()
    private let coordinator: CombatCoordinator

    private static func weapon(_ item: FormID, animation: UInt8, flags: UInt32 = 0) -> Data {
        let name = ESMFixture.zstring("Weapon\(item.rawValue)")
        let data = InventoryFixture.weaponData(value: 50, weight: 7, damage: 7)
        let behaviour = InventoryFixture.weaponDNAM(
            animation: animation, speed: 1, reach: 1, flags: 0, moreFlags: flags
        )
        return ESMFixture.record(
            "WEAP", formID: item.rawValue,
            data: ESMFixture.field("EDID", name) + ESMFixture.field("DATA", data)
                + ESMFixture.field("DNAM", behaviour)
        )
    }

    init() throws {
        let records = [
            Self.weapon(Self.sword, animation: 1), Self.weapon(Self.staff, animation: 8),
            Self.weapon(Self.playersOnly, animation: 1, flags: Self.playerOnlyFlag)
        ]
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: records))
        coordinator = CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero)]
    }

    // MARK: - Weapons to pick up

    private func place(_ item: FormID) -> CombatWeaponPlace {
        CombatWeaponPlace(
            reference: .generated(UInt64(item.rawValue)), item: item, point: SIMD3(100, 0, 0),
            isOnGround: true
        )
    }

    @Test func aWeaponOnTheGroundIsRatedAsItsFinderWouldUseIt() throws {
        let bonus = try #require(ActorValueIdentity.index(named: "Melee Damage"))
        world.values[Self.foe] = [bonus: 3]
        let source = try MagicSourceFixture.spell()
        world.pickups = FixedPickups(
            places: [Self.sword, Self.staff, Self.playersOnly].map(place),
            staffs: [Self.staff: source]
        )
        let part = coordinator.loopWorld
        let found = part.combatPickups.found(
            by: world.actors[0], within: 200, against: .player
        )
        #expect(found.map(\.place.item) == [Self.sword, Self.staff])
        guard case let .weapon(sword)? = found.first?.gear else {
            Issue.record("the sword is no weapon")
            return
        }
        #expect(sword.damageBonus == 3)
        #expect(!sword.isEquipped)
        guard case let .staff(item)? = found.last?.gear else {
            Issue.record("the staff is no staff")
            return
        }
        #expect(item.spell == source.key)
        #expect(part.combatPickups.found(by: world.actors[0], within: 50, against: .player)
            .isEmpty)
    }

    @Test func anActorWithoutConfidencePicksUpNothing() throws {
        let confidence = try #require(ActorValueIdentity.index(named: "Confidence"))
        world.pickups = FixedPickups()
        let pickups = coordinator.loopWorld.combatPickups
        #expect(!pickups.mayPickUp(Self.foe))
        world.values[Self.foe] = [confidence: 2]
        #expect(pickups.mayPickUp(Self.foe))
    }

    // MARK: - Shots

    /// A spell shot 500 units ahead of the fighter that flies at its body.
    private func shot(
        damage: Float = 8, _ change: (inout ProjectileProfile) -> Void = { _ in }
    ) -> LiveProjectile {
        var payload = SpellPayload(
            spell: .generated(0x42), sourcePlugin: "Base.esm", caster: .player, entries: [],
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Bolt"
        )
        payload.destructionDamage = ObjectHealthDamage(own: damage)
        var profile = ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000)
        profile.kind = .missile
        change(&profile)
        let start = SIMD3<Float>(500, 0, 64)
        return LiveProjectile(
            id: 1, shooter: .player, profile: profile, payload: .spell(payload),
            launchPosition: start, launchDirection: SIMD3(-1, 0, 0), location: nil,
            state: ProjectileFlightState(position: start, velocity: SIMD3(-1000, 0, 0))
        )
    }

    private func isThreatened(by shot: LiveProjectile) throws -> Bool {
        let projectiles = try #require(coordinator.archery?.projectiles)
        projectiles.live = [shot]
        return CombatLoopWorldPart.ShotThreats(owner: coordinator.loopWorld)
            .isShotComing(at: Self.foe)
    }

    @Test func aShotThatDoesDamageThreatens() throws {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero, heading: .pi / 2)]
        #expect(try isThreatened(by: shot()))
        #expect(try !isThreatened(by: shot(damage: 0)))
        #expect(try isThreatened(by: shot { $0.isCone = true }))
        world.actors = []
        #expect(try !isThreatened(by: shot()), "an actor that left has no body")
    }

    @Test func aShotFromTheSideGoesUnnoticed() throws {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero, heading: 0)]
        #expect(try !isThreatened(by: shot()))
    }

    @Test func beamsRaysAndRunesAreNoShots() throws {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero, heading: .pi / 2)]
        #expect(try !isThreatened(by: shot { $0.kind = .beam }))
        #expect(try !isThreatened(by: shot { $0.isHitscan = true }))
        var rune = shot()
        rune.isPlaced = true
        #expect(try !isThreatened(by: rune))
    }

    @Test func aThrownBombCountsOnceItHasFlownHalfASecond() throws {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero, heading: .pi / 2)]
        var bomb = shot { $0.explosionTimer = 3 }
        #expect(try !isThreatened(by: bomb))
        bomb.state.age = 0.5
        #expect(try isThreatened(by: bomb))
    }

    // MARK: - Touch

    @Test func aTouchNeedsAnUnarmedReach() {
        let melee = coordinator.meleeWorld
        world.actors = [
            CombatActorObservation(
                key: Self.foe, feet: SIMD3(60, 0, 0),
                heading: CombatActorObservation.heading(fromYaw: .pi)
            ),
            CombatActorObservation(key: Self.other, feet: SIMD3(80, 0, 0))
        ]
        #expect(melee.touchOrder(of: .player).isEmpty)
        #expect(melee.touchOrder(of: Self.foe).isEmpty)
        world.playerAttacker = MeleeAttacker(
            key: .player, feet: .zero, facing: 0, unarmedReach: 96
        )
        #expect(Set(melee.touchOrder(of: .player)) == [Self.foe, Self.other])
        world.playerMount = Self.foe
        #expect(melee.touchOrder(of: .player) == [Self.other])
        world.actors[0].unarmedReach = 96
        #expect(melee.touchOrder(of: Self.foe) == [.player], "the other one is behind it")
    }

    // MARK: - Sight from another place

    @Test func aLineOfSightRunsFromEyeToEye() throws {
        let part = coordinator.loopWorld
        let spot = SIMD3<Float>(300, 0, 0)
        #expect(part.combatSees(.player, from: Self.foe, standingAt: spot))
        let line = try #require(world.sweeps.last)
        #expect(line.maximumDistance > 299)
        world.sweepHit = ShapeSweepHit(
            reference: FormID(1), distance: 10, position: .zero, normal: SIMD3(1, 0, 0),
            startsOverlapping: false
        )
        #expect(!part.combatSees(.player, from: Self.foe, standingAt: spot))
        #expect(!part.combatSees(Self.other, from: Self.foe, standingAt: spot), "it is gone")
        world.sweepHit = nil
        world.actors.append(CombatActorObservation(key: Self.other, feet: SIMD3(0, 90, 0)))
        #expect(part.combatSees(Self.other, from: Self.foe, standingAt: spot))
        #expect(!part.combatSees(.player, from: .generated(99), standingAt: spot))
        #expect(part.combatLineIsOpen(from: spot, to: spot))
    }
}
