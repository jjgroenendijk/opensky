// The parts the magic adapters hand their work to read the same host.

import Foundation
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct MagicAdapterPartsTests {
    private let host = MagicHost()

    /// The `DATA` of a missile with a speed of 1000, which makes it fly.
    private static let missileData: Data = {
        var data = Data(count: 0x50)
        data.replaceSubrange(2 ..< 4, with: [1, 0])
        // 1000 as a little-endian float.
        data.replaceSubrange(8 ..< 12, with: [0, 0, 0x7A, 0x44])
        return data
    }()

    @Test func thePartsReadTheAdaptersHost() {
        let adapter = MagicWorldAdapter(game: host)
        #expect(adapter.sessions.game === host)
        #expect(adapter.frames.game === host)
    }

    @Test func aRuneWithoutAProjectileSetsNothingOff() {
        let explosions = host.fakeCombat.explosions
        let payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: .player,
            entries: [], isHostile: true, ignoresResistance: false, projectile: nil, name: "Rune"
        )
        MagicWorldAdapter(game: host).spellDelivery.detonateRune(payload, at: .zero)
        #expect(explosions.detonateCalls.isEmpty)
    }

    /// The spell's own choice replaces the `PROJ` explosion, and a dual cast's art wins over it.
    @Test func aSpellChoosesTheExplosionItsProjectileCarries() throws {
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record(
                "PROJ", formID: 0x700, data: ESMFixture.field("DATA", Self.missileData)
            ),
            ESMFixture.record("EXPL", formID: 0x710, data: Data())
        ])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [("base.esm", file)])
        let delivery = MagicWorldAdapter(game: host).spellDelivery
        var payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: FormID(0x700), name: "Fireball"
        )
        let plain = try #require(delivery.launchProfile(of: payload))
        #expect(plain.explosionRecord == nil)
        #expect(plain.explosionRadius == nil)

        payload.explosion.source = .effect(FormID(0x710), plugin: "base.esm")
        payload.explosion.area = 10
        payload.explosion.isHostile = false
        let chosen = try #require(delivery.launchProfile(of: payload))
        #expect(chosen.explosionRecord == .plugin(name: "base.esm", objectID: 0x710))
        #expect(chosen.explosionRadius == 220)
        #expect(!chosen.isExplosionHostile)

        payload.dualCastArt = DualCastData.Art(
            projectile: nil, explosion: FormID(0x711), effectShader: nil, hitEffectArt: nil,
            impactDataSet: nil, inheritScale: []
        )
        payload.isDualCast = true
        let dual = try #require(delivery.launchProfile(of: payload))
        #expect(dual.explosion == FormID(0x711))
        #expect(dual.explosionRecord == nil)
    }

    /// The blast of a launch is the larger of its explosion and the widest spell area.
    @Test func aSpellsLaunchCarriesItsBlast() throws {
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "PROJ", formID: 0x700, data: ESMFixture.field("DATA", Self.missileData)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeCombat.projectileShooter = ProjectileShooter(
            key: .player, origin: SIMD3(1, 2, 3), aim: SIMD3(1, 0, 0), isFirstPerson: true,
            location: nil
        )
        func payload(_ projectile: FormID?) -> SpellPayload {
            SpellPayload(
                spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
                caster: .player,
                entries: [MagicItemEffect(
                    effect: FormID(0x100), magnitude: 1, area: 10, duration: 0
                )],
                isHostile: true, ignoresResistance: false, projectile: projectile,
                name: "Fireball"
            )
        }
        let adapter = MagicWorldAdapter(game: host)
        #expect(adapter.spellLaunch(of: payload(nil)) == nil)
        let launch = try #require(adapter.spellLaunch(of: payload(FormID(0x700))))
        #expect(launch.profile.speed == 1000)
        #expect(launch.origin == SIMD3(1, 2, 3))
        #expect(launch.blastRadius == 220)
        host.fakeCombat.explosions.specOfResult = ExplosionSpec(name: "Blast", radius: 330)
        #expect(adapter.spellLaunch(of: payload(FormID(0x700)))?.blastRadius == 330)
    }

    @Test func aRunesExplosionBlamesItsCaster() throws {
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "PROJ", formID: 0x700, data: ESMFixture.field("DATA", Self.missileData)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeCombat.explosions.specOfResult = ExplosionSpec(name: "Rune", radius: 330)
        host.fakeCombat.explosions.detonateResult = ExplosionReport(
            name: "Rune", cause: .spell, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        let payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: FormID(0x700), name: "Rune"
        )
        MagicWorldAdapter(game: host).spellDelivery.detonateRune(payload, at: .zero)
        let call = host.fakeCombat.explosions.detonateCalls.first
        #expect(call?.origin.shooter == .player)
        #expect(call?.spec.radius == 330)
    }
}
