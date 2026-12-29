// Who could see an attack or a killing, over fakes of the session's ports
// (docs/skyrim/combat/detection-dialogue.md#detectfrienddie).

import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatWitnessAdapterTests {
    private static let guardsman = ReferenceKey.generated(1)
    private static let victim = ReferenceKey.generated(2)

    private let host = CombatHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private var witnesses: any CombatWitnessWorld {
        CombatWorldAdapter(game: host).witnesses
    }

    init() {
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
    }

    @Test func aReportedAttackIsNoNewEvent() {
        let attack = CombatWitnessEvent(.attack, by: .player, on: Self.victim)
        let killing = CombatWitnessEvent(.killing, by: .player, on: Self.victim)
        #expect(!witnesses.isEvent(attack))
        host.fakeCrime.reportsPlayerCrimes = true
        #expect(witnesses.isEvent(attack))
        host.fakeCrime.hasReportedAttackResult = true
        #expect(!witnesses.isEvent(attack))
        #expect(witnesses.isEvent(killing))
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.playerTeammate: true]
        )
        #expect(witnesses.isEvent(killing))
    }

    @Test func theDeadTheParalysedAndTheMountSeeNothing() {
        let event = CombatWitnessEvent(.attack, by: .player, on: Self.victim)
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.guardsman, feet: .zero),
            CombatActorObservation(key: Self.victim, feet: .zero, isDead: true)
        ]
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence.none
        #expect(witnesses.witnesses(of: event) == [Self.guardsman])
        host.fakeMountWorld.riddenMount = Self.guardsman
        #expect(witnesses.witnesses(of: event).isEmpty)
        host.fakeMountWorld.riddenMount = nil
        var held = ActorMagicInfluence.none
        held.isParalysed = true
        host.fakeMagic.archetypeActions.influenceResult = held
        #expect(witnesses.witnesses(of: event).isEmpty)
    }

    @Test func aWitnessWaitsForAFreshCheckOfBoth() throws {
        let event = CombatWitnessEvent(.attack, by: .player, on: Self.victim)
        #expect(witnesses.facts(of: Self.guardsman, about: event) == nil)
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        #expect(witnesses.facts(of: Self.guardsman, about: event) == nil)
        runtime.hasFreshCheckResult = true
        runtime.detectsResult = true
        runtime.stateResult = DetectionPairState()
        host.fakeCrime.isGuardResult = true
        host.fakeCrime.caresResult = true
        host.fakeFactions.hostilityResult = .hostile
        host.fakeFactions.reactionResult = .friend
        let facts = try #require(witnesses.facts(of: Self.guardsman, about: event))
        #expect(!facts.detectsAttacker, "the player is only noticed")
        #expect(facts.detectsVictim && facts.isGuard && facts.caresAboutCrime)
        #expect(facts.isHostileToAttacker && facts.isFriendOfVictim && facts.isFriendOfAttacker)
        #expect(!facts.isInCombat)
    }

    @Test func aWitnessTurnsAngryAndMournsAFriend() {
        witnesses.turnAngry(Self.guardsman)
        #expect(host.fakeFactions.setHostilityCalls.map(\.key) == [Self.guardsman])
        witnesses.sayFriendDied(Self.guardsman)
        #expect(host.fakeDialogue.friendDeathLineCalls == [Self.guardsman])
        #expect(host.fakeStoryWorld.speakCalls.isEmpty, "no line, so nothing is said")
    }
}
