// How a CSTY scales the combat machine: neutral at the default style, clamped
// at the extremes, and a seeded fight that changes with the style.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

@MainActor
struct CombatStyleTuningTests {
    private static func tuning(
        offense: Float = 0.5,
        defense: Float = 0.5,
        melee: Float = 1,
        magic: Float = 1
    )
        -> CombatStyleTuning
    {
        CombatStyleTuning(
            offensiveMultiplier: offense, defensiveMultiplier: defense,
            meleeScoreMultiplier: melee, magicScoreMultiplier: magic
        )
    }

    @Test func neutralStyleKeepsTheBaseSettings() {
        let base = CombatBehaviorSettings.standard
        let tuned = base.tuned(by: .neutral)
        #expect(tuned.attackIntervalSeconds == base.attackIntervalSeconds)
        #expect(tuned.blockSeconds == base.blockSeconds)
        #expect(tuned.blockChance == base.blockChance)
        #expect(tuned.castChance == base.castChance)
        #expect(tuned.rangedCastChance == base.rangedCastChance)
        #expect(base.tuned(by: nil) == base)
    }

    @Test func offenseShortensTheGapWithinItsRange() {
        #expect(Self.tuning(offense: 1).attackIntervalScale() == 0.5)
        #expect(Self.tuning(offense: 0.25).attackIntervalScale() == 2)
        #expect(Self.tuning(offense: 10).attackIntervalScale() == 0.5)
        #expect(Self.tuning(offense: 0.01).attackIntervalScale() == 2)
        #expect(Self.tuning(offense: .nan).attackIntervalScale() == 1)
    }

    @Test func defenseAndMagicScaleTheirChances() {
        #expect(Self.tuning(defense: 1).blockChance(base: 0.3) == 0.6)
        #expect(Self.tuning(defense: 5).blockChance(base: 0.3) == 0.9)
        #expect(Self.tuning(defense: 0).blockChance(base: 0.3) == 0.3)
        #expect(Self.tuning(melee: 0, magic: 1).castChance(base: 0.4) == 0.8)
        #expect(Self.tuning(melee: 1, magic: 0).castChance(base: 0.4) == 0)
        #expect(Self.tuning(melee: 0, magic: 0).castChance(base: 0.4) == 0.4)
    }

    @Test func aMeleeStyleCastsLessFromRange() {
        #expect(Self.tuning(melee: 1, magic: 0).rangedCastChance() == 0)
        #expect(abs(Self.tuning(melee: 1, magic: 0.5).rangedCastChance() - 2.0 / 3) < 0.0001)
        #expect(Self.tuning(melee: 1, magic: 1).rangedCastChance() == 1)
        #expect(Self.tuning(melee: 0, magic: 1).rangedCastChance() == 1)
        #expect(Self.tuning(melee: 0, magic: 0).rangedCastChance() == 1)
    }

    /// Two bandits with the same fireball, out of weapon reach for five seconds:
    /// the one on a melee style walks in, the one on a magic style casts.
    @Test func twoBanditsWithDifferentStylesFightDifferently() {
        func fight(_ style: CombatStyleTuning) -> CombatBehaviorMachine {
            var machine = CombatBehaviorFixture.machine(
                settings: CombatBehaviorSettings.standard.tuned(by: style)
            )
            let inputs = CombatBehaviorFixture.inputs(
                distance: 1200,
                casting: CombatBehaviorFixture.casting(
                    magicka: 100, [CombatBehaviorFixture.fireball]
                )
            )
            CombatBehaviorFixture.run(&machine, seconds: 5, inputs: inputs)
            return machine
        }
        let warrior = fight(Self.tuning(melee: 1, magic: 0))
        let mage = fight(Self.tuning(melee: 0.2, magic: 1))
        #expect(warrior.castCount == 0)
        #expect(warrior.phase == .approaching)
        #expect(mage.castCount > 0)
    }

    @Test func machineUsesTheActorsStyle() {
        let (runtime, world) = CombatLoopFixture.session()
        world.styles[CombatLoopFixture.opponent] = Self.tuning(offense: 1)
        #expect(runtime.styleTuning(of: CombatLoopFixture.opponent)?.offensiveMultiplier == 1)
        let machine = runtime.makeMachine(for: CombatLoopFixture.opponent)
        #expect(machine.settings.attackIntervalSeconds == runtime.behaviorSettings
            .attackIntervalSeconds * 0.5)
    }

    @Test func aNewStyleActsInARunningFight() {
        let (runtime, world) = CombatLoopFixture.session()
        CombatLoopFixture.engage(runtime, world)
        world.styles[CombatLoopFixture.opponent] = Self.tuning(offense: 1)
        CombatLoopFixture.run(runtime, seconds: 0.3)
        let interval = runtime.behaviors[CombatLoopFixture.opponent]?.settings
            .attackIntervalSeconds
        #expect(interval == runtime.behaviorSettings.attackIntervalSeconds * 0.5)
    }

    @Test func anActorWithoutAShieldBlocksLessOften() {
        let (runtime, world) = CombatLoopFixture.session()
        let shielded = runtime.makeMachine(for: CombatLoopFixture.opponent).settings.blockChance
        world.shieldless = [CombatLoopFixture.opponent]
        let unshielded = runtime.makeMachine(for: CombatLoopFixture.opponent).settings.blockChance
        #expect(abs(unshielded - shielded * runtime.combatAI.blockChanceWeaponMult) < 0.0001)
    }

    @Test func aggressiveStyleLandsMoreBlowsInTheSameFight() {
        func damageTaken(_ style: CombatStyleTuning?) -> Float {
            let (runtime, world) = CombatLoopFixture.session()
            world.styles[CombatLoopFixture.opponent] = style
            CombatLoopFixture.engage(runtime, world)
            CombatLoopFixture.run(runtime, seconds: 12)
            return world.damage[.player] ?? 0
        }
        let neutral = damageTaken(nil)
        let aggressive = damageTaken(Self.tuning(offense: 1))
        #expect(neutral > 0)
        #expect(aggressive > neutral)
    }

    @Test func theStylesBashValuesComeFromItsMeleeBlock() throws {
        let style = try CombatStyle(record: ESMFixture.record("CSTY", fields: [
            ("CSGD", ESMFixture.f32(0.5, 0.5)), ("CSME", ESMFixture.f32(1, 1, 1, 2, 3, 4, 5))
        ]))
        let bash = CombatStyleTuning(style: style).bash
        #expect(bash.bash == 2 && bash.recoil == 3 && bash.attack == 4 && bash.powerAttack == 5)
    }
}
