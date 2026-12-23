// A friend or an ally takes the allowed number of the player's blows before it attacks.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct FriendlyFireTests {
    private let guardKey = ReferenceKey.generated(1)

    @Test func aFriendInCombatAttacksOnTheFifthBlow() {
        var fire = CombatLoopRuntime.FriendlyFire()
        let turns = (0 ..< 5).map {
            fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: Double($0))
        }
        #expect(turns == [false, false, false, false, true])
        #expect(fire.recentHits(on: guardKey, now: 5).count == 5)
    }

    @Test func aFriendOutOfCombatAndANeutralAttackAtOnce() {
        var fire = CombatLoopRuntime.FriendlyFire()
        let friend = fire.noteHit(on: guardKey, reaction: .friend, inCombat: false, now: 0)
        let neutral = fire.noteHit(on: guardKey, reaction: .neutral, inCombat: true, now: 0)
        let unknown = fire.noteHit(on: guardKey, reaction: nil, inCombat: true, now: 0)
        #expect(friend && neutral && unknown)
    }

    @Test func quickBlowsCountOnceAndOldBlowsAreForgotten() {
        var fire = CombatLoopRuntime.FriendlyFire()
        _ = fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: 0)
        _ = fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: 0.2)
        #expect(fire.recentHits(on: guardKey, now: 0.2).count == 1)
        _ = fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: 8)
        #expect(fire.recentHits(on: guardKey, now: 9).count == 2)
        // The first blow is 10 seconds old, and the second one still counts.
        #expect(fire.recentHits(on: guardKey, now: 10) == [8])
    }

    @Test func anAllyInCombatNeverAttacksAndCountsOne() {
        var fire = CombatLoopRuntime.FriendlyFire()
        let inCombat = (0 ..< 10).map {
            fire.noteHit(on: guardKey, reaction: .ally, inCombat: true, now: Double($0))
        }
        #expect(!inCombat.contains(true))
        #expect(fire.recentHits(on: guardKey, now: 9).count == 1)
        let outside = (0 ..< 4).map {
            fire.noteHit(on: guardKey, reaction: .ally, inCombat: false, now: 20 + Double($0))
        }
        #expect(outside == [false, false, false, true])
    }

    @Test func anActorThatIgnoresFriendlyHitsNeverAttacks() {
        var fire = CombatLoopRuntime.FriendlyFire()
        let turns = (0 ..< 5).map {
            fire.noteHit(
                on: guardKey, reaction: .friend, inCombat: false,
                ignoresFriendlyHits: true, now: Double($0)
            )
        }
        #expect(!turns.contains(true))
        #expect(fire.recentHits(on: guardKey, now: 4).count == 1)
    }

    @Test func aRestoredBlowKeepsItsAge() {
        var fire = CombatLoopRuntime.FriendlyFire()
        _ = fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: 100)
        _ = fire.noteHit(on: guardKey, reaction: .friend, inCombat: true, now: 103)
        let ages = fire.ages(now: 104)
        #expect(ages == [guardKey: [4, 1]])
        #expect(fire.ages(now: 200) == [guardKey: []])
        var restored = CombatLoopRuntime.FriendlyFire()
        restored.restore(ages, now: 10)
        #expect(restored.recentHits(on: guardKey, now: 15).count == 2)
        #expect(restored.recentHits(on: guardKey, now: 17).count == 1)
    }

    @Test func theInstallSettingsReplaceTheDefaults() throws {
        let store = try GameSettingFixture.store(["iFriendHitCombatAllowed": .integer(1)])
        let settings = FriendlyFireSettings.resolve(store: store)
        #expect(settings.friendCombatAllowed == 1)
        #expect(settings.allyNonCombatAllowed == FriendlyFireSettings.vanilla.allyNonCombatAllowed)
    }
}
