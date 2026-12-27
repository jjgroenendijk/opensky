// Whom a caster's magic hurts, over fake fights, factions, and packages.

import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagicAdapters
import OpenSkySessionTesting
import Testing

@MainActor
struct SpellFoesTests {
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let soldier = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)

    private let host = MagicHost()

    private var foes: SpellFoes {
        SpellFoes(combat: host.fakeCombat, factions: host.fakeFactions, packages: host.fakePackages)
    }

    private func fight(_ targets: Set<ReferenceKey>) {
        let loop = FakeCombatLoopRuntimePort()
        loop.combatTargetsResult = targets
        host.fakeCombat.loop = loop
    }

    /// At Helgen neither the dragon nor the player has the other as a target.
    @Test func aBystanderIsNoFoeOfTheDragon() {
        #expect(!foes.isHostile(.player, to: Self.dragon))
        fight([Self.soldier])
        #expect(!foes.isHostile(.player, to: Self.dragon))
        host.fakeFactions.isHostileResult = true
        #expect(foes.isHostile(.player, to: Self.dragon))
    }

    @Test func anActorThatFightsTheCasterIsItsFoe() {
        fight([Self.dragon])
        host.fakeFactions.reactionResult = .friend
        #expect(foes.isHostile(.player, to: Self.dragon))
    }

    /// A target of the caster is its foe, but not a friend, and not while the caster ignores
    /// combat. A Frenzied caster has no friends.
    @Test func aTargetOfTheCasterIsItsFoeUnlessTheyAreFriends() {
        fight([.player])
        host.fakeFactions.reactionResult = .neutral
        #expect(foes.isHostile(.player, to: Self.dragon))
        host.fakePackages.ignoresCombatResult = true
        #expect(!foes.isHostile(.player, to: Self.dragon))
        host.fakePackages.ignoresCombatResult = false
        host.fakeFactions.reactionResult = .friend
        #expect(!foes.isHostile(.player, to: Self.dragon))
        host.fakeFactions.profileResult = ActorSocialProfile(
            key: Self.dragon, aiData: ActorAIData(
                aggression: .frenzied, confidence: .average, energy: 50, morality: .anyCrime,
                mood: 0, assistance: .helpsNobody, usesAggroRadiusBehavior: false, unknown: 0,
                warnDistance: nil, warnOrAttackDistance: nil, attackDistance: nil
            )
        )
        #expect(foes.isHostile(.player, to: Self.dragon))
    }

    @Test func aFightingCasterHarmsOnlyItsTargets() {
        let adapter = MagicWorldAdapter(game: host)
        #expect(adapter.caster(Self.dragon, mayHarm: .player), "it does not fight")
        fight([Self.soldier])
        #expect(!adapter.caster(Self.dragon, mayHarm: .player))
        #expect(adapter.caster(Self.dragon, mayHarm: Self.soldier))
        #expect(adapter.caster(.player, mayHarm: Self.dragon))
        host.fakePackages.ignoresCombatResult = true
        #expect(adapter.caster(Self.dragon, mayHarm: .player))
    }

    @Test func theVictimDecidesTheDifficultyFactor() {
        host.fakeCombat.difficultyFactorResult = 3
        #expect(MagicWorldAdapter(game: host).healthLossFactor(of: .player) == 3)
        #expect(host.fakeCombat.difficultyFactorCalls == [.player])
        #expect(!MagicWorldAdapter(game: host).refusesMagic(.player))
    }
}
