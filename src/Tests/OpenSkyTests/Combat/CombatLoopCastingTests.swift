// A fighting caster end to end: decision, readied hand, spent magicka,
// delivered spell, and health lost, through `SpellbookRuntime`,
// `CasterRuntime`, and `ActiveEffectRuntime`. The decision is in
// `CombatLoopMagicTests`.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import Testing

@MainActor
struct CombatLoopCastingTests {
    private typealias Chain = CombatCastingChain

    /// A hostile target-actor spell: no charge, 1500-unit range, one hostile
    /// fire entry. The whole pipeline in the fewest seconds.
    private static let spark = SpellbookFixture.Spell.sparkAtTarget
    /// A hostile aimed spell, which leaves as a projectile instead.
    private static let firebolt = SpellbookFixture.Spell.firebolt

    private static func casts(_ chain: Chain) -> Bool {
        SpellHand.allCases.contains { chain.caster.phase(of: $0, on: Chain.caster).isCasting }
    }

    /// Runs the fight to the first charge of a spell.
    private static func advanceToACast(_ chain: Chain) {
        for _ in 0 ..< 600 where !casts(chain) {
            chain.advance(seconds: CombatLoopRuntime.fixedStepSeconds)
        }
        #expect(casts(chain))
    }

    // MARK: - The acceptance picture

    @Test func aCasterNPCDamagesThePlayerThroughTheWholePipeline() throws {
        let chain = try Chain()
        chain.teach(Self.spark)
        chain.casterFeet = SIMD3(900, 0, 0)
        let magickaBefore = chain.casterMagicka

        chain.advance(seconds: 6)

        #expect(chain.combat.phase(of: Chain.caster)?.isEngaged == true)
        #expect(chain.castsBegun > 0)
        #expect(!chain.spellHits.isEmpty)
        #expect(chain.playerHealth < 100)
        #expect(chain.casterMagicka < magickaBefore)
    }

    @Test func theSpellThatLandedIsTheOneTheCasterKnows() throws {
        let chain = try Chain()
        chain.teach(Self.spark)
        chain.casterFeet = SIMD3(900, 0, 0)

        chain.advance(seconds: 6)

        let hit = try #require(chain.spellHits.first)
        #expect(hit.payload.spell == SpellbookFixture.key(Self.spark))
        #expect(hit.payload.caster == Chain.caster)
        #expect(hit.payload.isHostile)
    }

    @Test func anAimedSpellLeavesTheCasterAsAProjectile() throws {
        let chain = try Chain()
        chain.teach(Self.firebolt)
        chain.casterFeet = SIMD3(900, 0, 0)

        chain.advance(seconds: 6)

        let payload = try #require(chain.firedProjectiles.first)
        #expect(payload.caster == Chain.caster)
        // The MGEF's own PROJ travels with the payload, and what it carries is
        // what lands (the flight itself is `ProjectileSpellTests`).
        #expect(payload.projectile != nil)
        #expect(chain.playerHealth < 100)
    }

    // MARK: - Falling back

    @Test func aCasterWithNoMagickaFightsWithItsHandsInstead() throws {
        let chain = try Chain()
        chain.teach(Self.spark)
        chain.values.set(.magicka, to: 0, on: chain.casterHolder)
        chain.casterFeet = SIMD3(60, 0, 0)

        chain.advance(seconds: 6)

        let machine = try #require(chain.combat.behaviors[Chain.caster])
        #expect(chain.castsBegun == 0)
        #expect(machine.attackCount > 0)
        #expect(chain.playerHealth < 100)
    }

    @Test func aCasterThatKnowsNothingCastableIsUnchangedByThisItem() throws {
        let chain = try Chain()
        chain.teach(SpellbookFixture.Spell.fastHealing)
        chain.casterFeet = SIMD3(60, 0, 0)

        chain.advance(seconds: 6)

        let machine = try #require(chain.combat.behaviors[Chain.caster])
        #expect(chain.castsBegun == 0)
        #expect(machine.attackCount > 0)
        #expect(chain.spellHits.isEmpty)
    }

    // MARK: - Interruptions reach the cast loop

    @Test func aStaggerMidChargeLeavesNoCastRunning() throws {
        let chain = try Chain()
        chain.teach(Self.firebolt)
        chain.casterFeet = SIMD3(900, 0, 0)
        Self.advanceToACast(chain)

        chain.combat.noteStagger(of: Chain.caster)

        #expect(!Self.casts(chain))
        #expect(chain.firedProjectiles.isEmpty)
    }

    @Test func stoppingTheFightMidChargeLeavesNoCastRunning() throws {
        let chain = try Chain()
        chain.teach(Self.firebolt)
        chain.casterFeet = SIMD3(900, 0, 0)
        Self.advanceToACast(chain)

        chain.combat.stopCombat(Chain.caster)

        #expect(!Self.casts(chain))
    }

    @Test func aCasterThatDiesMidChargeStopsCasting() throws {
        let chain = try Chain()
        chain.teach(Self.firebolt)
        chain.casterFeet = SIMD3(900, 0, 0)
        Self.advanceToACast(chain)

        chain.casterIsDead = true
        chain.advance(seconds: 0.2)

        #expect(!Self.casts(chain))
        #expect(chain.firedProjectiles.isEmpty)
    }

    // MARK: - Determinism

    @Test func twoRunsOfTheSameFightSpendTheSameMagicka() throws {
        let first = try Chain()
        let second = try Chain()
        for chain in [first, second] {
            chain.teach(Self.spark)
            chain.casterFeet = SIMD3(900, 0, 0)
            chain.advance(seconds: 6)
        }
        #expect(first.casterMagicka == second.casterMagicka)
        #expect(first.playerHealth == second.playerHealth)
        #expect(first.spellHits.count == second.spellHits.count)
    }
}
