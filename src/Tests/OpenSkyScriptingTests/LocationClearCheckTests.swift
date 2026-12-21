// The boss check the bridge runs after a death or a revival, and for a quest's location fill
// (docs/skyrim/quests/cleared-locations.md#checking-a-location).

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct LocationClearCheckTests {
    private typealias Store = LocationStoreFixture
    private let bandit = Store.key(0x702)

    @MainActor
    private struct Setup {
        let bridge: PapyrusWorldStateBridge

        var location: ScriptedReferenceState {
            bridge.scriptedState(of: ReferenceKey(resolved: Store.barrow))
        }
    }

    /// Both bosses and a bandit were placed in Barrow; the player is somewhere else.
    /// `disabled` bosses are left out; `dead` ones carry the death latch.
    private func setUp(
        clearable: Bool = true,
        disabled: Set<ReferenceKey> = [], dead: [ReferenceKey] = []
    ) throws -> Setup {
        let bridge = try PapyrusNativeReferenceFixture.make().session.bridge
        let store = try Store.store(keywords: clearable ? [Store.clearable] : [])
        let places = Dictionary(
            uniqueKeysWithValues: (Store.bosses + [bandit]).map { ($0, Store.barrow) }
        )
        bridge.natives.session.conditionData = {
            ConditionDataResolution(locations: store, editorLocations: places)
        }
        bridge.natives.actor.isBossEnabled = { !disabled.contains($0) }
        for boss in dead {
            bridge.worldState.set(ActorDeathState(isDead: true), for: boss)
        }
        return Setup(bridge: bridge)
    }

    @Test func aDeathClearsWhenTheOtherBossIsDisabled() throws {
        let setup = try setUp(disabled: [Store.bosses[0]])
        setup.bridge.checkLocation(afterDeathOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == true)
        #expect(setup.location.flag(ScriptedStateName.everCleared) == true)
        #expect(setup.bridge.worldState.miscStats.value("Dungeons Cleared") == 1)
    }

    @Test func aLocationWithoutTheKeywordClearsWithoutCounting() throws {
        let setup = try setUp(clearable: false, dead: [Store.bosses[0]])
        setup.bridge.checkLocation(afterDeathOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == true)
        #expect(setup.bridge.worldState.miscStats.value("Dungeons Cleared") == 0)
    }

    /// In the reference game, a bandit's death left Embershard Mine not cleared while
    /// every counted boss was dead; a boss's death cleared it.
    @Test func anotherActorsDeathRunsNoCheck() throws {
        let setup = try setUp(dead: Store.bosses)
        setup.bridge.checkLocation(afterDeathOf: bandit)
        #expect(setup.location.flag(ScriptedStateName.cleared) != true)
    }

    /// Both bosses die at hour 10; the fill's answer is then read at `hours`.
    private func fillAnswers(at hours: [Double]) throws -> [Bool] {
        let setup = try setUp()
        var hour = 10.5
        setup.bridge.natives.session.clockSource = { GameClock(totalGameSeconds: hour * 3600) }
        for boss in Store.bosses {
            setup.bridge.recordKill(victim: boss, killer: nil)
            setup.bridge.worldState.set(ActorDeathState(isDead: true), for: boss)
        }
        return hours.map {
            hour = $0
            return setup.bridge.isClearedThisHour(Store.barrow)
        }
    }

    /// A death counts for 240 hours, and for 720 once the location is cleared.
    @Test func aFillAgesADeathByItsWholeGameHour() throws {
        #expect(try fillAnswers(at: [250.9]) == [true])
        #expect(try fillAnswers(at: [251]) == [false])
        #expect(try fillAnswers(at: [11, 730.9, 731]) == [true, true, false])
    }

    @Test func aFillKeepsItsAnswerForTheGameHour() throws {
        let setup = try setUp(dead: Store.bosses)
        var hour = 5.0
        setup.bridge.natives.session.clockSource = { GameClock(totalGameSeconds: hour * 3600) }
        #expect(setup.bridge.isClearedThisHour(Store.barrow))
        setup.bridge.worldState.set(ActorDeathState(isDead: false), for: Store.bosses[0])
        hour = 5.9
        #expect(setup.bridge.isClearedThisHour(Store.barrow))
        hour = 6
        #expect(!setup.bridge.isClearedThisHour(Store.barrow))
        #expect(setup.location.flag(ScriptedStateName.everCleared) == true)
    }

    @Test func anotherActorsResetRunsNoCheck() throws {
        let setup = try setUp()
        setup.bridge.updateScriptedState(of: ReferenceKey(resolved: Store.barrow)) {
            $0.setFlag(ScriptedStateName.cleared, true)
        }
        setup.bridge.checkLocation(afterRevivalOf: bandit)
        #expect(setup.location.flag(ScriptedStateName.cleared) == true)
        setup.bridge.checkLocation(afterRevivalOf: Store.bosses[0])
        #expect(setup.location.flag(ScriptedStateName.cleared) == false)
    }

    @Test func aRevivedBossTurnsTheLocationBack() throws {
        let setup = try setUp(dead: [Store.bosses[0]])
        setup.bridge.checkLocation(afterDeathOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == true)
        setup.bridge.checkLocation(afterRevivalOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == false)
        #expect(setup.location.flag(ScriptedStateName.everCleared) == true)
        #expect(setup.bridge.worldState.miscStats.value("Dungeons Cleared") == 1)
    }
}
