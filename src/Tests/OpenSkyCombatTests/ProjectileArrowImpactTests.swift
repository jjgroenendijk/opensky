// An arrow plays its bow's impact data set, with that impact's hazard and the arrow's
// flight direction (docs/skyrim/formats/footstep.md).

import OpenSkyActorsInterface
@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd
import Testing

@MainActor
struct ProjectileArrowImpactTests {
    @Test func anArrowPlaysItsBowsImpactAndHazard() throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [
            ("SNAM", ESMFixture.u32(0x501)),
            ("NAM2", ESMFixture.u32(0x500))
        ])
        _ = runtime.fire(ProjectileShot.arrow(
            profile: ProjectileProfile(
                speed: 1000,
                gravityFactor: 0,
                range: 4000,
                collisionRadius: 2
            ),
            damage: ArcheryDamage.resolve(bowDamage: 15, arrowDamage: 0),
            weapon: FormID(0x0001_397E),
            ammunition: FormID(0x0001_397D),
            impactDataSet: FormID(0x400)
        ))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        #expect(world.impactHazards == [FormID(0x500)])
        #expect(world.impactHazardNormals.first??.x == -1)
        let played = try #require(world.impacts.first)
        #expect(played.sound == FormID(0x501))
        #expect(played.attacker == .player)
        #expect(simd_normalize(played.direction ?? .zero).x > 0.99)
        #expect(world.sounds.map(\.shooter) == [.player])
    }

    /// An arrow without an impact set on a wall is silent, and on an actor it plays the blood
    /// of the shooter's race when no weapon fired it.
    @Test func anArrowOnAnActorPlaysTheBloodOfTheHit() throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [
            ("SNAM", ESMFixture.u32(0x501))
        ])
        let profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
        )
        let damage = ArcheryDamage.resolve(bowDamage: 15, arrowDamage: 0)
        func shoot() {
            _ = runtime.fire(ProjectileShot.arrow(profile: profile, damage: damage))
            for _ in 0 ..< 60 {
                _ = runtime.advance(by: 1.0 / 60)
            }
        }
        shoot()
        #expect(world.impacts.isEmpty)
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(100, 0, -60))]
        world.unarmedSet = FormID(0x400)
        shoot()
        let played = try #require(world.impacts.first)
        #expect(played.isWeaponShot)
        #expect(played.target == .generated(1))
        #expect(world.sounds.isEmpty)
    }

    /// A blocked arrow strikes the shield: its material picks the impact, which is no blood,
    /// and the blow teaches no armour skill.
    @Test func aBlockedArrowStrikesTheShieldsMaterial() throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [
            ("SNAM", ESMFixture.u32(0x501))
        ])
        let target = ReferenceKey.generated(1)
        world.targets = [MeleeTarget(key: target, feet: SIMD3(100, 0, -60))]
        world.blockMaterial = FormID(1)
        world.bodyStrike = ActorBodyStrike(
            position: SIMD3(80, 0, 0), normal: SIMD3(-1, 0, 0), shield: ShieldStrike()
        )
        world.blockedFraction = 0.5
        _ = runtime.fire(ProjectileShot.arrow(
            profile: ProjectileProfile(
                speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
            ),
            damage: ArcheryDamage.resolve(bowDamage: 20, arrowDamage: 0),
            impactDataSet: FormID(0x400)
        ))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        let played = try #require(world.impacts.first)
        #expect(played.sound == FormID(0x501))
        #expect(!played.isWeaponShot)
        #expect(played.target == target)
        let event = try #require(world.scriptHits.first)
        #expect(event.isBlocked)
        #expect(event.damage == 10)
        #expect(world.skillUses.map(\.action) == [.weaponHit(.bow)])
        #expect(runtime.trace.first?.appliedDamage == 10)
        #expect(runtime.trace.first?.blow?.damage.wasBlocked == true)
    }

    /// An impact without a sound to play still makes its event. A material that the set does
    /// not name makes none, though the set's usual impact plays there.
    @Test(arguments: [(UInt32(1), 1), (UInt32(2), 0)])
    func onlyANamedMaterialMakesAnEvent(material: UInt32, events: Int) throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [])
        world.wall = FakeProjectileWorld.Wall(
            x: 300, reference: FormID(0x20), material: FormID(material)
        )
        _ = runtime.fire(ProjectileShot.arrow(
            profile: ProjectileProfile(
                speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
            ),
            damage: ArcheryDamage.resolve(bowDamage: 15, arrowDamage: 0),
            impactDataSet: FormID(0x400)
        ))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        #expect(world.impacts.isEmpty)
        #expect(world.sounds.count == events)
    }
}

@MainActor
struct MeleeImpactSecondSoundTests {
    @Test func thePlayersHitPlaysTheSecondSoundAndKeepsTheRest() throws {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: [
            ("SNAM", ESMFixture.u32(0x501)), ("NAM1", ESMFixture.u32(0x502))
        ]))
        var resolved = ResolvedMeleeImpact(sound: FormID(0x501), impact: impact)
        resolved.direction = SIMD3(1, 0, 0)
        resolved.surfaceNormal = SIMD3(0, 0, 1)
        let played = resolved.playedByThePlayer()
        #expect(played.sound == FormID(0x502))
        #expect(played.direction == SIMD3(1, 0, 0))
        #expect(played.surfaceNormal == SIMD3(0, 0, 1))
        let plain = ResolvedMeleeImpact(sound: FormID(0x501))
        #expect(plain.playedByThePlayer() == plain)
    }
}
