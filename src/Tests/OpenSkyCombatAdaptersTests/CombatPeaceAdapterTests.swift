// Who takes a yield, over fakes of the crime, faction, and social ports
// (docs/skyrim/combat/groups.md#yielding).

import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct CombatPeaceAdapterTests {
    private static let bandit = ReferenceKey.generated(1)
    private static let ally = ReferenceKey.generated(2)

    private static func setUp() -> (host: CombatHost, peace: CombatPeaceAdapter) {
        let host = CombatHost()
        host.fakeCrime.hasEscapedJail = false
        return (host, CombatPeaceAdapter(game: host))
    }

    private static func mark(_ host: CombatHost) {
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.attackedOnSight, true)
        host.fakeWorldState.deltaResult = ReferenceStateDelta(
            components: [state.erased.kind: state.erased]
        )
    }

    @Test func aPrisonerAndAnEscapedOneMayNotYield() {
        let (host, peace) = Self.setUp()
        #expect(peace.mayYield)
        host.fakeCrime.hasEscapedJail = true
        #expect(!peace.mayYield)
    }

    @Test func anAngryActorRefusesUnlessItsCrimeIsNew() {
        let (host, peace) = Self.setUp()
        #expect(!peace.refusesPeace(Self.bandit))
        host.fakeCrime.isAngryResult = true
        #expect(peace.refusesPeace(Self.bandit))
        host.fakeCrime.isRecentVictimResult = true
        #expect(!peace.refusesPeace(Self.bandit))
    }

    @Test func aGuardPastTheBountyLineRefuses() {
        let (host, peace) = Self.setUp()
        host.fakeCrime.attacksPlayerOnSightForCrimesResult = true
        #expect(!peace.refusesPeace(Self.bandit), "no guard")
        host.fakeCrime.isGuardResult = true
        #expect(peace.refusesPeace(Self.bandit))
    }

    @Test func anEnemyRefusesOnlyAMarkedPlayer() {
        let (host, peace) = Self.setUp()
        host.fakeFactions.reactionResult = .enemy
        #expect(!peace.refusesPeace(Self.bandit))
        #expect(!peace.isBitter(Self.ally, toward: Self.bandit, foughtByOther: false))
        Self.mark(host)
        #expect(peace.refusesPeace(Self.bandit))
        #expect(peace.isBitter(Self.ally, toward: Self.bandit, foughtByOther: false))
    }

    @Test func anAllyStaysAgainstAFoeOfItsOwnUnlessTheyAreFriends() {
        let (host, peace) = Self.setUp()
        #expect(peace.isBitter(Self.ally, toward: Self.bandit, foughtByOther: true))
        host.fakeFactions.reactionResult = .friend
        #expect(!peace.isBitter(Self.ally, toward: Self.bandit, foughtByOther: true))
    }

    @Test func aSurrenderAndPeaceClearTheAnger() {
        let (host, peace) = Self.setUp()
        #expect(!peace.surrender(to: [Self.bandit]))
        #expect(host.fakeFactions.forgetAngerCalls.isEmpty)
        host.fakeCrime.surrenderResult = true
        #expect(peace.surrender(to: [Self.bandit]))
        host.fakeCrime.isRecentVictimResult = true
        peace.forgiveCrimes(against: [Self.ally])
        #expect(host.fakeFactions.forgetAngerCalls == [Self.bandit, Self.ally])
        #expect(host.fakeCrime.forgiveCrimesCalls == [[Self.ally]])
    }

    @Test func aYieldCalmsThoseThatRunOrWatchAndTheNearestSpeaks() {
        let (host, peace) = Self.setUp()
        peace.calmBystanders()
        #expect(host.fakePackages.endFlightsCalls == [.player])
        peace.sayPeace(Self.bandit)
        #expect(host.fakeStoryWorld.sayTopicCalls.count == 1)
        peace.resumeResistance()
        #expect(host.fakeCrime.resumeResistanceCallCount == 1)
    }

    @Test func theCombatWorldMakesPeaceThroughTheSamePorts() {
        let (host, _) = Self.setUp()
        CombatWorldAdapter(game: host).peace.calmBystanders()
        #expect(host.fakePackages.endFlightsCalls == [.player])
    }
}
