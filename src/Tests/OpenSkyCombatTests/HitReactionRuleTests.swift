// The game's hit reaction rule: the stagger magnitude, the roll, the large recoil of
// a bash, and the block hit (docs/skyrim/combat/hit-reactions.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct HitReactionRuleTests {
    private let settings = StaggerSettings.vanilla

    private func strength(_ hit: HitReactionHit) -> Float {
        HitReactionRule.magnitude(hit, settings: settings)
    }

    private func hit(stagger: Float, block: Float = 0, mass: Float = 1) -> HitReactionHit {
        var hit = HitReactionHit()
        hit.facts.attackStagger = stagger
        hit.facts.attackerBlock = block
        hit.facts.targetMass = mass
        return hit
    }

    /// The page's example: 40 Block, a shield bash, a running target of mass 1.
    @Test func theMagnitudeFollowsTheDocumentedExample() {
        var bash = hit(stagger: 1, block: 40)
        bash.isBash = true
        bash.bashesWithShield = true
        bash.facts.targetRuns = true
        #expect(abs(strength(bash) - 1.35) < 0.0001)
    }

    @Test func theWeaponFactorDependsOnTheWeapon() {
        var sword = hit(stagger: 1)
        sword.handType = .sword
        #expect(HitReactionRule.weaponFactor(sword) == 0.2)
        sword.handType = .greatsword
        #expect(HitReactionRule.weaponFactor(sword) == 0.5)
        sword.handType = .bow
        #expect(HitReactionRule.weaponFactor(sword) == 0.5)
        #expect(HitReactionRule.weaponFactor(hit(stagger: 1)) == 1)
    }

    @Test func aBashOnAHeavyOrRecoilingTarget() {
        var bash = hit(stagger: 1, mass: 2)
        bash.isBash = true
        #expect(strength(bash) == 0.25)
        bash.facts.targetMass = 1
        bash.facts.targetRecoils = true
        #expect(strength(bash) == 0.75)
        bash.facts.targetBlocks = true
        #expect(strength(bash) == 0)
        bash.facts.targetBlocks = false
        bash.facts.attackStagger = .nan
        #expect(strength(bash) == 0)
    }

    /// Weapon stagger x attack stagger / mass, less 0.15 for each point above 2.1.
    @Test func aNormalHitDividesTheTwoStaggersByTheMass() {
        var blow = hit(stagger: 1)
        blow.facts.weaponStagger = 0.5
        #expect(strength(blow) == 0.5)
        blow.facts.targetMass = 0
        #expect(strength(blow) == 0.5, "a mass of 0 divides nothing")
        #expect(abs(strength(hit(stagger: 1, mass: 4)) - 0) < 0.0001)
        #expect(abs(strength(hit(stagger: 2, mass: 4)) - 0.215) < 0.0001)
        var onPlayer = hit(stagger: 1)
        onPlayer.isPlayerTarget = true
        #expect(abs(strength(onPlayer) - 0.34) < 0.0001)
    }

    @Test func aBowAddsTheStaggerBonus() {
        var shot = hit(stagger: 0)
        shot.facts.bowStaggerBonus = 0.4
        #expect(strength(shot) == 0)
        shot.handType = .crossbow
        #expect(strength(shot) == 0.4)
    }

    /// The page's example: a shield of 20 and Block 40 take 0.231 off, and the hit staggers
    /// without a roll.
    @Test func aBlockedHitKeepsMostOfItsStrength() {
        var blocked = hit(stagger: 1)
        blocked.facts.targetBlocks = true
        blocked.facts.guardArmor = 20
        blocked.facts.targetBlock = 40
        #expect(abs(strength(blocked) - 0.769) < 0.0001)
        #expect(HitReactionRule.reaction(blocked, roll: 99, settings: settings)
            .staggerMagnitude != nil)
        blocked.facts.attackStagger = 0.1
        #expect(strength(blocked) == 0)
        // From behind, the guard takes nothing off and forces nothing.
        blocked.facts.direction = 0.5
        #expect(!blocked.facts.isGuardedFromFront)
        #expect(strength(blocked) == 0.1)
        #expect(HitReactionRule.reaction(blocked, roll: 99, settings: settings)
            .staggerMagnitude == nil)
        blocked.facts.direction = 0.9
        #expect(blocked.facts.isGuardedFromFront)
    }

    @Test func aWeaponThatBlocksCountsAsAFixedArmour() {
        #expect(HitReactionRule.guardArmor(of: .dagger) == 5)
        #expect(HitReactionRule.guardArmor(of: .mace) == 10)
        #expect(HitReactionRule.guardArmor(of: .battleaxe) == 15)
        #expect(HitReactionRule.guardArmor(of: .crossbow) == 5)
        #expect(HitReactionRule.guardArmor(of: .handToHand) == 0)
    }

    /// A hit of 0 damage, and a target that cannot react, give no stagger and no recoil.
    @Test func aHitThatCannotReactOnlyPlaysItsBlock() {
        var bash = hit(stagger: 1)
        bash.isBash = true
        bash.wasBlocked = true
        bash.facts.targetAttacks = true
        bash.dealsDamage = false
        let harmless = HitReactionRule.reaction(bash, roll: 0, settings: settings)
        #expect(!harmless.largeRecoil && harmless.blockHit)
        var blow = hit(stagger: 1)
        blow.facts.targetReacts = false
        #expect(HitReactionRule.reaction(blow, roll: 0, settings: settings) == HitReaction())
    }

    @Test func theStaggerSettingsComeFromTheGameSettings() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fStaggerPlayerMassMult": .float(3), "fStaggerMassOffsetBase": .float(4),
            "fStaggerBlockAttackShieldMult": .float(5),
            "fStaggerBlockAttackShieldBase": .float(6), "fStaggerBlockMult": .float(7),
            "fStaggerBlockBase": .float(8), "fStaggerMin": .float(9),
            "fStaggerBlockingMult": .float(10)
        ])
        let read = StaggerSettings.resolve(store: GameSettingStore(plugins: [("P.esp", file)]))
        #expect(read.playerMassMult == 3 && read.massOffsetBase == 4)
        #expect(read.blockShieldMult == 5 && read.blockShieldBase == 6)
        #expect(read.blockSkillMult == 7 && read.blockSkillBase == 8)
        #expect(read.minimum == 9 && read.blockingMult == 10)
    }

    @Test func aHitStaggersOnTheRollAndIsCutToOne() {
        let strong = hit(stagger: 4)
        #expect(HitReactionRule.reaction(strong, roll: 49, settings: settings)
            .staggerMagnitude == 1)
        #expect(HitReactionRule.reaction(strong, roll: 50, settings: settings)
            .staggerMagnitude == nil)
        let none = hit(stagger: 0)
        #expect(HitReactionRule.reaction(none, roll: 0, settings: settings).staggerMagnitude == nil)
    }

    @Test func thePlayerAndARangedWeaponStaggerWithNoRoll() {
        var onPlayer = hit(stagger: 1)
        onPlayer.isPlayerTarget = true
        #expect(HitReactionRule.reaction(onPlayer, roll: 99, settings: settings)
            .staggerMagnitude != nil)
        var calm = settings
        calm.playerAlwaysStaggered = false
        #expect(HitReactionRule.reaction(onPlayer, roll: 99, settings: calm)
            .staggerMagnitude == nil)
        var arrow = hit(stagger: 1)
        arrow.handType = .bow
        #expect(HitReactionRule.reaction(arrow, roll: 99, settings: settings)
            .staggerMagnitude != nil)
    }

    @Test func aBashStaggersWithNoRollUnlessTheTargetStartsAnAttack() {
        var bash = hit(stagger: 1)
        bash.isBash = true
        let plain = HitReactionRule.reaction(bash, roll: 99, settings: settings)
        #expect(!plain.largeRecoil)
        #expect(plain.staggerMagnitude != nil)

        bash.facts.targetAttacks = true
        let interrupting = HitReactionRule.reaction(bash, roll: 0, settings: settings)
        #expect(interrupting.largeRecoil)
        #expect(interrupting.staggerMagnitude == nil)

        bash.facts.targetAttacks = false
        bash.wasBlocked = true
        let blocked = HitReactionRule.reaction(bash, roll: 0, settings: settings)
        #expect(blocked.blockHit && !blocked.attackerRecoils)
    }

    @Test func aBlockedMeleeHitRecoilsItsAttacker() {
        var blocked = hit(stagger: 1)
        blocked.wasBlocked = true
        let reaction = HitReactionRule.reaction(blocked, roll: 0, settings: settings)
        #expect(reaction.blockHit)
        #expect(reaction.attackerRecoils)
        blocked.isMelee = false
        #expect(!HitReactionRule.reaction(blocked, roll: 0, settings: settings).attackerRecoils)
    }

    @Test func theDirectionIsAPartOfAFullTurn() {
        #expect(HitReactionFacts.direction(targetFacing: 0, target: .zero, attacker: nil) == 0)
        let ahead = HitReactionFacts.direction(
            targetFacing: 0, target: .zero, attacker: SIMD3(100, 0, 0)
        )
        #expect(ahead == 0)
        let right = HitReactionFacts.direction(
            targetFacing: 0, target: .zero, attacker: SIMD3(0, -100, 0)
        )
        #expect(abs(right - 0.25) < 0.0001)
    }
}
