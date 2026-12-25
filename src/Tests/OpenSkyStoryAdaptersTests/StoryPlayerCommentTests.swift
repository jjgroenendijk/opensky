// One NPC near the player reacts to an act: the idle, then the line.
// docs/skyrim/dialogue/player-comments.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyMagicInterface
@testable import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct StoryPlayerCommentTests {
    private static let near = ReferenceKey.plugin(name: "base.esm", objectID: 0x31)
    private static let next = ReferenceKey.plugin(name: "base.esm", objectID: 0x32)

    private let host = StoryHost()
    private let perception = FakePerceptionRuntimePort()
    private let talk: StoryAmbientTalkAdapter

    init() throws {
        talk = StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        ).ambientTalk
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.gameSession = FakeGameSessionPort()
        host.fakeDialogue.isSharedReadyResult = true
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.next, feet: SIMD3(300, 0, 0)),
            CombatActorObservation(key: Self.near, feet: SIMD3(100, 0, 0))
        ]
        perception.stateResult = Self.detection(lineOfSight: true)
        host.fakePerception.runtime = perception
        host.fakePackages.runtime = try Self.packages(interruptFlags: 0x10)
    }

    private static func detection(lineOfSight: Bool) -> DetectionPairState {
        var pair = DetectionPairState(value: 1)
        pair.hasLineOfSight = lineOfSight
        return pair
    }

    private static func packages(interruptFlags: UInt16) throws -> FakeActorPackageRuntimePort {
        let package = try PackageRuntimeFixture.package(id: 0x101, interruptFlags: interruptFlags)
        let runtime = FakeActorPackageRuntimePort()
        runtime.currentPackageResult = ResolvedPackage(
            package: package, templateChain: [], procedure: .sandbox, ridesHorse: false,
            definition: package, tree: PackageProcedureTree(single: .sandbox)
        )
        return runtime
    }

    private func act(_ act: PlayerAct, on object: ReferenceKey? = nil) {
        talk.acts.notePlayerAct(act, on: object)
        talk.commentOnActs()
    }

    private var speakers: [ReferenceKey] {
        host.fakeDialogue.commentOnPlayerCalls.map(\.speaker)
    }

    private var reactions: [ReactionMomentResolution] {
        (host.fakeIdleWorld.idles as? FakeIdlePort)?.reactCalls ?? []
    }

    @Test func onlyTheNearestFitActorReactsAndSpeaks() {
        act(.swing)
        #expect(reactions == [ReactionMomentResolution(actor: Self.near, action: .swing)])
        #expect(host.fakeDialogue.commentOnPlayerCalls.map(\.speaker) == [Self.near])
    }

    @Test func aShoutGetsALineButNoIdle() {
        act(.shout)
        #expect(reactions.isEmpty)
        #expect(host.fakeDialogue.commentOnPlayerCalls.count == 1)
    }

    @Test func aPackageOfTheEngineStopsTheIdleOnly() {
        host.fakePackages.runsEnginePackageResult = true
        act(.swing)
        host.fakePackages.runsEnginePackageResult = false
        host.fakeFurniture.isLeavingSeatResult = true
        act(.shot)
        host.fakeFurniture.isLeavingSeatResult = false
        host.fakeCrime.isPursuingResult = true
        act(.projectileSpell)
        #expect(reactions.isEmpty)
        #expect(host.fakeDialogue.commentOnPlayerCalls.count == 3)
    }

    @Test func withoutALineOfSightThereIsNoIdle() {
        perception.stateResult = Self.detection(lineOfSight: false)
        act(.shot)
        #expect(reactions.isEmpty)
        #expect(host.fakeDialogue.commentOnPlayerCalls.count == 1)
    }

    @Test func aPackageWithoutTheFlagRefuses() throws {
        host.fakePackages.runtime = try Self.packages(interruptFlags: 0x01)
        act(.pushObject)
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }

    @Test func aTeammateRefuses() {
        let bridge = FakePapyrusWorldStateBridgePort()
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.playerTeammate, true)
        bridge.scriptedStateResult = state
        host.fakeScripts.bridge = bridge
        act(.pushObject)
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }

    @Test func anActInAFightOfThePlayerCountsForNothing() {
        let loop = FakeCombatLoopRuntimePort()
        loop.isPlayerInCombat = true
        host.fakeCombat.loop = loop
        act(.shout)
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }

    @Test func aSwingHasOneTryAndAShoutHasMore() {
        host.fakeActorWorld.combatActorsResult = []
        act(.swing)
        act(.shout)
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.near, feet: SIMD3(100, 0, 0))
        ]
        talk.commentOnActs()
        #expect(host.fakeDialogue.commentOnPlayerCalls.map(\.line) == [.playerAction("PCSH")])
        talk.state.playerActs.remove(.shout)
        talk.commentOnActs()
        #expect(speakers.count == 1)
    }

    @Test func anActWaitsForTheSharedWaitAndLastsASecond() {
        host.fakeDialogue.isSharedReadyResult = false
        act(.shot)
        #expect(host.fakeDialogue.notePlayerActCalls == [0])
        #expect(speakers.isEmpty)
        host.fakeDialogue.isSharedReadyResult = true
        talk.state.advanceSceneTime(by: 0.5)
        talk.commentOnActs()
        #expect(speakers == [Self.near])
        talk.state.advanceSceneTime(by: 0.5)
        talk.commentOnActs()
        #expect(speakers.count == 1)
    }

    @Test func aHelplessActorRefuses() {
        host.fakeActorWorld.combatActorsResult.removeFirst()
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence(isParalysed: true)
        act(.shout)
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        host.fakeRagdoll.knockdowns.isKnockedDownResult = true
        talk.commentOnActs()
        host.fakeRagdoll.knockdowns.isKnockedDownResult = false
        host.fakeRagdoll.isDownedEssentialResult = true
        talk.commentOnActs()
        #expect(speakers.isEmpty)
        host.fakeRagdoll.isDownedEssentialResult = false
        talk.commentOnActs()
        #expect(speakers == [Self.near])
    }

    @Test func onlyWhoMayUseThePushedObjectMindsThePush() {
        let base = ReferenceKey.plugin(name: "base.esm", objectID: 0x41)
        host.fakeCrime.crimeOwnerResult = .actor(base)
        host.fakeCrime.crimeActorResult = CrimeActor()
        act(.pushObject, on: Self.next)
        #expect(speakers.isEmpty)
        host.fakeCrime.crimeActorResult = CrimeActor(base: base)
        talk.commentOnActs()
        #expect(speakers == [Self.near])
    }
}
