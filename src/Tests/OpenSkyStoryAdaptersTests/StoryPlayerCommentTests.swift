// One NPC near the player reacts to an act: the idle, then the line.
// docs/skyrim/dialogue/player-comments.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyPerceptionInterface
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
    private var talk: StoryAmbientTalkAdapter {
        StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        ).ambientTalk
    }

    init() throws {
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
        var pair = DetectionPairState()
        pair.state = .detected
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

    private var reactions: [ReactionMomentResolution] {
        (host.fakeIdleWorld.idles as? FakeIdlePort)?.reactCalls ?? []
    }

    @Test func onlyTheNearestFitActorReactsAndSpeaks() {
        talk.commentOnPlayer(.playerAction("SWMW"))
        #expect(reactions == [ReactionMomentResolution(actor: Self.near, action: .swing)])
        #expect(host.fakeDialogue.commentOnPlayerCalls.map(\.speaker) == [Self.near])
    }

    @Test func aShoutGetsALineButNoIdle() {
        talk.commentOnPlayer(.playerAction("PCSH"))
        #expect(reactions.isEmpty)
        #expect(host.fakeDialogue.commentOnPlayerCalls.count == 1)
    }

    @Test func withoutALineOfSightThereIsNoIdle() {
        perception.stateResult = Self.detection(lineOfSight: false)
        talk.commentOnPlayer(.playerAction("FIWE"))
        #expect(reactions.isEmpty)
        #expect(host.fakeDialogue.commentOnPlayerCalls.count == 1)
    }

    @Test func aPackageWithoutTheFlagRefuses() throws {
        host.fakePackages.runtime = try Self.packages(interruptFlags: 0x01)
        talk.commentOnPlayer(.knockOver)
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }

    @Test func aTeammateRefuses() {
        let bridge = FakePapyrusWorldStateBridgePort()
        var state = ScriptedReferenceState()
        state.setFlag(ScriptedStateName.playerTeammate, true)
        bridge.scriptedStateResult = state
        host.fakeScripts.bridge = bridge
        talk.commentOnPlayer(.knockOver)
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }

    @Test func anActInAFightOfThePlayerCountsForNothing() {
        let loop = FakeCombatLoopRuntimePort()
        loop.isPlayerInCombat = true
        host.fakeCombat.loop = loop
        talk.commentOnPlayer(.playerAction("PCSH"))
        #expect(host.fakeDialogue.commentOnPlayerCalls.isEmpty)
    }
}
