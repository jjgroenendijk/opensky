// What a dual cast changes on a landed spell, and the MGEF flags a landing reads.
// Rules: docs/skyrim/magic/spellcasting.md#dual-casting, docs/skyrim/formats/magic-records.md.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import Testing

struct SpellPayloadDualCastTests {
    private static func payload(projectile: FormID? = FormID(0x900)) -> SpellPayload {
        SpellPayload(
            spell: .player, sourcePlugin: "Base.esm", caster: .player,
            entries: [
                MagicItemEffect(effect: FormID(0x800), magnitude: 10, area: 10, duration: 0)
            ],
            isHostile: true, ignoresResistance: false, projectile: projectile, name: "Fireball"
        )
    }

    private static func art(
        projectile: FormID? = nil, explosion: FormID? = nil, impactDataSet: FormID? = nil,
        inherits: DualCastData.InheritScale = []
    ) -> DualCastData.Art {
        DualCastData.Art(
            projectile: projectile, explosion: explosion, effectShader: FormID(0x950),
            hitEffectArt: FormID(0x951), impactDataSet: impactDataSet, inheritScale: inherits
        )
    }

    @Test func aSingleCastKeepsItsOwnSizeAndArt() {
        var payload = Self.payload()
        payload.dualCastScale = 1.5
        payload.dualCastArt = Self.art(projectile: FormID(0x901), explosion: FormID(0x902))
        #expect(payload.projectileScale == 1)
        #expect(payload.explosionScale == 1)
        #expect(payload.launchedProjectile == FormID(0x900))
        #expect(payload.explosion(projectileExplosion: FormID(0x903)) == FormID(0x903))
    }

    @Test func aDualCastGrowsByTheScale() {
        var payload = Self.payload()
        payload.dualCastScale = 1.5
        payload = payload.dualCast(payload.entries)
        #expect(payload.isDualCast)
        #expect(payload.projectileScale == 1.5)
        #expect(payload.explosionScale == 1.5)
        #expect(payload.launchedProjectile == FormID(0x900))
    }

    /// A `DUAL` projectile keeps scale 1 without its inherit flag; its explosion inherits.
    @Test func aDualArtReplacesTheLinksAndItsFlagsKeepTheScale() {
        var payload = Self.payload()
        payload.dualCastScale = 2
        payload.dualCastArt = Self.art(
            projectile: FormID(0x901), explosion: FormID(0x902), inherits: .explosion
        )
        payload = payload.dualCast(payload.entries)
        #expect(payload.launchedProjectile == FormID(0x901))
        #expect(payload.explosion(projectileExplosion: FormID(0x903)) == FormID(0x902))
        #expect(payload.projectileScale == 1)
        #expect(payload.explosionScale == 2)
    }

    @Test func aDualCastShowsTheDualImpactDataSet() {
        var payload = Self.payload()
        payload.impactDataSet = FormID(0x960)
        payload.dualCastArt = Self.art(impactDataSet: FormID(0x961))
        #expect(payload.launchedImpactDataSet == FormID(0x960))
        payload = payload.dualCast(payload.entries)
        #expect(payload.launchedImpactDataSet == FormID(0x961))
        payload.dualCastArt = Self.art()
        #expect(payload.launchedImpactDataSet == FormID(0x960))
    }

    /// An object takes the record's magnitudes, which a dual cast does not change.
    @Test func aDualCastScalesTheEntriesAndNotTheObjectDamage() {
        var payload = Self.payload()
        payload.destructionDamage = 10
        payload.keywordForms = [.player]
        payload = payload.dualCast(payload.entries.map { $0.scalingMagnitude(by: 2) })
        #expect(payload.entries.map(\.magnitude) == [20])
        #expect(payload.destructionDamage == 10)
        #expect(payload.keywordForms == [.player])
    }

    @Test func aChainExplosionSkipsTheAreaSearch() {
        var payload = Self.payload()
        let bystander = MeleeTarget(
            key: .plugin(name: "Base.esm", objectID: 0x10),
            feet: SIMD3(5, 0, 0)
        )
        let landing: (SIMD3<Float>, ReferenceKey?) = (.zero, nil)
        #expect(SpellHitTargeting.targets(
            of: payload, landing: landing, candidates: [bystander], excluding: .player
        ).count == 1)
        payload.skipsAreaSearch = true
        #expect(SpellHitTargeting.targets(
            of: payload, landing: landing, candidates: [bystander], excluding: .player
        ).isEmpty)
    }

    private static func effect(_ formID: UInt32, flags: MagicEffectFlags) -> Data {
        ESMFixture.record(
            "MGEF", formID: formID,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Effect\(formID)"))
                + ESMFixture.field("DATA", MagicEffectFixture.data(flags: flags))
        )
    }

    @Test func noHitEffectStartsNoShaderOrArt() throws {
        let file = try SpellStoreFixture.plugin(records: [
            Self.effect(0x800, flags: [.hostile, .noHitEffect]),
            Self.effect(0x801, flags: .hostile)
        ])
        let store = MagicEffectStore(plugins: [("Base.esm", file)])
        let payload = SpellPayload(
            spell: .player, sourcePlugin: "Base.esm", caster: .player,
            entries: [0x800, 0x801].map {
                MagicItemEffect(effect: FormID($0), magnitude: 1, area: 0, duration: 0)
            },
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Spark"
        )
        let links = store.hitEffectLinks(of: payload)
        #expect(links.map(\.hitShader).map { $0 == nil } == [true, false])
        #expect(links.map(\.hitEffectArt).map { $0 == nil } == [true, false])
    }

    /// The fixture `MGEF` links hit shader 0x102, hit art 0x203, `DUAL` 0x205, and `RFCT` 0x207.
    @Test func hitLinksTakeTheDualThenTheHitVisualsEvenWhenEmpty() throws {
        let file = try SpellStoreFixture.plugin(records: [
            Self.effect(0x800, flags: .hostile),
            ESMFixture.record(
                "RFCT", formID: 0x207,
                data: ESMFixture.field("DATA", ESMFixture.words([0x300, 0, 1]))
            ),
            ESMFixture.record(
                "DUAL", formID: 0x205,
                data: ESMFixture.field("DATA", ESMFixture.words([0, 0, 0x400, 0, 0x401, 0]))
            )
        ])
        let store = MagicEffectStore(plugins: [("Base.esm", file)])
        let payload = SpellPayload(
            spell: .player, sourcePlugin: "Base.esm", caster: .player,
            entries: [MagicItemEffect(effect: FormID(0x800), magnitude: 1, area: 0, duration: 0)],
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Spark"
        )
        let single = try #require(store.hitEffectLinks(of: payload).first)
        // The RFCT names no shader, so the effect's own 0x102 is not used.
        #expect(single.hitShader == nil)
        #expect(single.hitEffectArt == FormID(0x300))
        #expect(single.artFacesCaster, "RFCT flag 0x1 turns the art to the caster")
        let dual = try #require(store.hitEffectLinks(of: payload.dualCast(payload.entries)).first)
        #expect(dual.hitShader == FormID(0x400))
        #expect(dual.hitEffectArt == FormID(0x300))
        #expect(dual.hitEffects.map(\.plugin) == ["Base.esm", "Base.esm"])
    }
}
