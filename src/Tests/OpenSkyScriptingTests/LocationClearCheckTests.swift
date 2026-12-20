// The boss check the bridge runs after a death or a revival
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

    /// Both bosses and, unless `playerElsewhere`, the player stand in Barrow.
    /// `disabled` bosses are left out; `dead` ones carry the death latch.
    private func setUp(
        clearable: Bool = true, playerElsewhere: Bool = false,
        disabled: Set<ReferenceKey> = [], dead: [ReferenceKey] = []
    ) throws -> Setup {
        let bridge = try PapyrusNativeReferenceFixture.make().session.bridge
        let store = try Store.store(keywords: clearable ? [Store.clearable] : [])
        var places = Dictionary(
            uniqueKeysWithValues: (Store.bosses + [bandit]).map { ($0, Store.barrow) }
        )
        if !playerElsewhere {
            places[.player] = Store.barrow
        }
        bridge.natives.session.conditionData = { [places] in
            ConditionDataResolution(locations: store, currentLocations: places)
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

    @Test func noCheckRunsWhileThePlayerIsElsewhere() throws {
        let setup = try setUp(playerElsewhere: true, dead: [Store.bosses[0]])
        setup.bridge.checkLocation(afterDeathOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) != true)
    }

    @Test func aRevivedBossTurnsTheLocationBack() throws {
        let setup = try setUp(dead: [Store.bosses[0]])
        setup.bridge.checkLocation(afterDeathOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == true)
        setup.bridge.recordReads.checkLocation(afterRevivalOf: Store.bosses[1])
        #expect(setup.location.flag(ScriptedStateName.cleared) == false)
        #expect(setup.location.flag(ScriptedStateName.everCleared) == true)
        #expect(setup.bridge.worldState.miscStats.value("Dungeons Cleared") == 1)
    }
}
