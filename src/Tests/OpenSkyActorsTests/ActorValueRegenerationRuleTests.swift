// The order of the regeneration terms and the pauses, with the worked examples of
// docs/skyrim/progression/actor-value-store.md#regeneration.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorValueRegenerationRuleTests {
    private static let healthRateMult = ActorValueIdentity.rateMultIndex(of: .health)
    private static let combat = RegenerationSituation(isInCombat: true, isCasting: false)
    private let npc = ActorValueHolder(key: .generated(1), subject: .actor(base: FormID(0x10)))

    private func runtime(
        _ maximums: ActorValues = ActorValues(repeating: 100),
        rates: ActorValues = ActorValues(health: 0.7, magicka: 3, stamina: 5)
    ) -> ActorValueRuntime {
        ActorValueRuntime(store: WorldStateStore(), baselines: ActorValueBaselineResolver(
            fallback: ActorValueBaseline(maximums: maximums, regenPercentPerSecond: rates)
        ))
    }

    private func isClose(_ gain: Float, _ expected: Float) -> Bool {
        abs(gain - expected) < 1e-4
    }

    @Test func thePlayersHealthFollowsItsRateItsMultiplierAndCombat() {
        let runtime = runtime()
        runtime.addModifier(50, to: .temporary, at: Self.healthRateMult, on: .player)
        runtime.addModifier(
            0.7, to: .temporary, at: ActorValueIdentity.combatHealthRegenIndex, on: .player
        )
        #expect(isClose(runtime.gainPerSecond(.health, of: .player, situation: .calm), 1.05))
        #expect(isClose(
            runtime.gainPerSecond(.health, of: .player, situation: Self.combat), 0.735
        ))
    }

    @Test func anNPCRegainsMagickaButNoHealthInCombat() {
        let runtime = runtime(ActorValues(repeating: 200))
        #expect(isClose(runtime.gainPerSecond(.magicka, of: npc, situation: Self.combat), 1.98))
        #expect(runtime.gainPerSecond(.health, of: npc, situation: Self.combat) == 0)
    }

    /// The 5 points come last, so neither the perk nor the multiplier changes them.
    @Test func anEssentialNPCGainsFivePointsMoreOutOfCombat() {
        let runtime = runtime()
        var situation = RegenerationSituation.calm
        situation.isUnkillable = true
        #expect(isClose(runtime.gainPerSecond(.health, of: npc, situation: situation), 5.7))
        runtime.addModifier(-100, to: .temporary, at: Self.healthRateMult, on: npc)
        situation.healthPerks = { $0 * 2 }
        #expect(isClose(runtime.gainPerSecond(.health, of: npc, situation: situation), 5))
        situation.isInCombat = true
        #expect(runtime.gainPerSecond(.health, of: npc, situation: situation) == 0)
    }

    @Test func aRateChangedByAnEffectAddsPercentagePointsAndNeverDrains() {
        let runtime = runtime()
        let rate = ActorValueIdentity.rateIndex(of: .magicka)
        #expect(runtime.value(at: rate, on: npc) == 3)
        #expect(runtime.baseline(of: npc).basesByIndex[rate] == 3)
        runtime.addModifier(1, to: .temporary, at: rate, on: npc)
        #expect(isClose(runtime.gainPerSecond(.magicka, of: npc, situation: .calm), 4))
        runtime.addModifier(-9, to: .temporary, at: rate, on: npc)
        #expect(runtime.gainPerSecond(.magicka, of: npc, situation: .calm) == 0)
    }

    /// A temporary modifier raises the maximum an NPC regenerates from by nothing, and the
    /// player's by all but its spells.
    @Test func theTemporaryModifierCountsForThePlayerOnly() {
        let runtime = runtime()
        let magicka = ActorValueIdentity.index(of: .magicka)
        for holder in [npc, .player] {
            runtime.addModifier(100, to: .temporary, at: magicka, on: holder)
        }
        #expect(isClose(runtime.gainPerSecond(.magicka, of: npc, situation: .calm), 3))
        #expect(isClose(runtime.gainPerSecond(.magicka, of: .player, situation: .calm), 6))
        var situation = RegenerationSituation.calm
        situation.uncounted = { $0 == .magicka ? 40 : 0 }
        #expect(isClose(runtime.gainPerSecond(.magicka, of: .player, situation: situation), 4.8))
    }

    @Test func sprintingStopsStaminaAndABleedoutStopsHealth() {
        let runtime = runtime()
        var situation = RegenerationSituation.calm
        situation.isSprinting = true
        #expect(runtime.gainPerSecond(.stamina, of: npc, situation: situation) == 0)
        situation.isBleedingOut = true
        runtime.damage(.health, by: 50, on: npc)
        for _ in 0 ..< 60 {
            runtime.stepRegeneration(over: [npc]) { _ in situation }
        }
        #expect(runtime.current(of: npc).health == 50)
    }

    /// 1 / 15 of a threshold share of 0.1 on 300 health is 2 points a second.
    @Test func aBleedoutRefillsByCombatMultiplierAndEssentialBonus() {
        let runtime = runtime(ActorValues(repeating: 300))
        func refill(_ situation: RegenerationSituation, on holder: ActorValueHolder) -> Float {
            runtime.bleedoutRefill(share: 0.1 / 15, seconds: 1, on: holder, situation: situation)
        }
        #expect(isClose(refill(.calm, on: .player), 2))
        #expect(isClose(refill(Self.combat, on: .player), 1.5))
        var essential = RegenerationSituation.calm
        essential.isUnkillable = true
        #expect(isClose(refill(essential, on: npc), 7))
    }

    // MARK: - Pauses

    @Test func thePlayerWithCombatRegenerationHasNoHealthPause() {
        let runtime = runtime()
        runtime.damage(.health, by: 10, on: .player)
        #expect(runtime.regenerationPause(.health, of: .player) == 0.5)
        runtime.addModifier(
            0.7, to: .temporary, at: ActorValueIdentity.combatHealthRegenIndex, on: .player
        )
        runtime.damage(.health, by: 10, on: .player)
        #expect(runtime.regenerationPause(.health, of: .player) == 0)
    }

    @Test func theEndOfAFortifyEffectPausesTheValue() {
        let runtime = runtime()
        let magicka = ActorValueIdentity.index(of: .magicka)
        runtime.addModifier(50, to: .temporary, at: magicka, on: npc)
        #expect(runtime.regenerationPause(.magicka, of: npc) == 0)
        runtime.addModifier(-50, to: .temporary, at: magicka, on: npc)
        #expect(runtime.regenerationPause(.magicka, of: npc) == 0.5)
    }

    @Test func noPauseIsLongerThanFiveSeconds() {
        let runtime = runtime()
        runtime.pauseRegeneration(.stamina, on: npc, for: 30)
        #expect(runtime.regenerationPause(.stamina, of: npc) == 5)
    }

    @Test func aMagickaPauseWaitsWhileTheActorCasts() {
        let runtime = runtime()
        runtime.damage(.magicka, by: 10, on: .player)
        for _ in 0 ..< 60 {
            runtime.stepRegeneration(over: [.player]) { _ in
                RegenerationSituation(isInCombat: false, isCasting: true)
            }
        }
        #expect(runtime.regenerationPause(.magicka, of: .player) == 0.5)
    }
}
