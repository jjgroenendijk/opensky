// Which explosion a spell's projectile carries, and how wide it is.
// Rules: docs/skyrim/combat/explosions.md#a-spells-explosion.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import Testing

struct SpellExplosionTests {
    /// Every fixture effect names the explosion `0x201`.
    private static let explosion = FormID(0x201)
    private static let aimed: UInt32 = 2
    private static let selfTarget: UInt32 = 0

    private struct Entry {
        var cost: Float
        var area: UInt32 = 0
        var delivery = SpellExplosionTests.aimed
        var flags: MagicEffectFlags = .hostile
    }

    private static func explosion(
        of entries: [Entry], concentration: Bool = false
    ) throws -> SpellExplosion {
        let records = entries.enumerated().map { index, entry in
            ESMFixture.record(
                "MGEF", formID: 0x800 + UInt32(index),
                data: ESMFixture.field("DATA", MagicEffectFixture.data(
                    delivery: entry.delivery, baseCost: entry.cost, flags: entry.flags
                ))
            )
        }
        let file = try ESMFixture.plugin(records: records)
        let effects = MagicEffectStore(plugins: [("base.esm", file)]).resolvedEffects(
            entries.enumerated().map { index, entry in
                MagicItemEffect(
                    effect: FormID(0x800 + UInt32(index)), magnitude: 10, area: entry.area,
                    duration: 0
                )
            },
            fromPlugin: "base.esm", castingType: .fireAndForget
        )
        return SpellExplosion(of: effects, concentration: concentration)
    }

    @Test func anAimedEffectWithAnAreaUsesTheMainEffectsExplosion() throws {
        let fireball = try Self.explosion(of: [Entry(cost: 50, area: 15), Entry(cost: 1)])
        #expect(fireball.source == .effect(Self.explosion, plugin: "base.esm"))
        #expect(fireball.area == 15)
        #expect(fireball.isHostile)
    }

    @Test func anAimedEffectWithoutAnAreaUsesTheProjectiles() throws {
        let bolt = try Self.explosion(of: [Entry(cost: 50), Entry(cost: 1, area: 10)])
        #expect(bolt.source == .projectile)
        #expect(bolt.area == 10, "the size comes from the costliest effect that has an area")
        #expect(try Self.explosion(of: [Entry(cost: 50)]) == SpellExplosion())
    }

    @Test func aSpellWithNoAimedEffectKeepsTheProjectiles() throws {
        let cloak = try Self.explosion(of: [
            Entry(cost: 50, area: 15, delivery: Self.selfTarget)
        ])
        #expect(cloak.source == .projectile)
        #expect(cloak.area == 15)
    }

    @Test func theNoAreaFlagCountsAsNoArea() throws {
        let flagged = try Self.explosion(of: [
            Entry(cost: 50, area: 15, flags: [.hostile, .noArea])
        ])
        #expect(flagged == SpellExplosion())
    }

    @Test func aHarmlessAreaEffectMakesTheExplosionHarmless() throws {
        let calm = try Self.explosion(of: [
            Entry(cost: 50, area: 15, flags: []), Entry(cost: 1, area: 5)
        ])
        #expect(!calm.isHostile)
    }
}
