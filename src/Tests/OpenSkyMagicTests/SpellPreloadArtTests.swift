// Which art a script loads early for a spell
// (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import Testing

/// Every fixture effect names the item 0x100, the projectile 0x200, the explosion 0x201, the
/// casting art 0x202, and the hit visuals 0x207.
struct SpellPreloadArtTests {
    private static func links(
        costs: [Float], area: UInt32 = 0, flags: MagicEffectFlags = .hostile,
        isAimed: Bool = true, isCarried: Bool = false
    ) throws -> [SpellPreloadArt.Link] {
        let file = try ESMFixture.plugin(records: costs.enumerated().map { index, cost in
            ESMFixture.record(
                "MGEF", formID: 0x800 + UInt32(index),
                data: ESMFixture.field("DATA", MagicEffectFixture.data(
                    baseCost: cost, flags: flags
                ))
            )
        })
        let effects = MagicEffectStore(plugins: [("base.esm", file)]).resolvedEffects(
            costs.indices.map {
                MagicItemEffect(
                    effect: FormID(0x800 + UInt32($0)), magnitude: 10, area: area, duration: 0
                )
            },
            fromPlugin: "base.esm", castingType: .fireAndForget
        )
        return SpellPreloadArt(of: effects, isAimed: isAimed, isCarried: isCarried).links
    }

    private static func ids(_ links: [SpellPreloadArt.Link]) -> [UInt32] {
        links.map(\.id.rawValue)
    }

    @Test func onlyTheCostliestEffectCounts() throws {
        let links = try Self.links(costs: [1, 50])
        #expect(Self.ids(links) == [0x207, 0x202, 0x200])
        #expect(links.map(\.kind) == [.effect, .effect, .projectile])
        #expect(links.allSatisfy { $0.plugin == "base.esm" })
    }

    @Test func theProjectileNeedsAnAimedSpellAndTheExplosionAnArea() throws {
        #expect(try Self.ids(Self.links(costs: [1], isAimed: false)) == [0x207, 0x202])
        #expect(try Self.ids(Self.links(costs: [1], area: 15)) == [0x207, 0x202, 0x200, 0x201])
    }

    @Test func aCarriedSpellLoadsOnlyItsHitArt() throws {
        let links = try Self.links(costs: [1], area: 15, flags: .singleInstance, isCarried: true)
        #expect(Self.ids(links) == [0x207])
    }

    @Test func everyBoundWeaponCounts() throws {
        let links = try Self.links(costs: [1, 2], flags: .singleInstance, isAimed: false)
        #expect(Self.ids(links) == [0x207, 0x202, 0x100, 0x100])
        #expect(links.last?.kind == .item)
    }

    @Test func aSpellWithoutEffectsHasNoArt() throws {
        #expect(try Self.links(costs: []).isEmpty)
    }
}
