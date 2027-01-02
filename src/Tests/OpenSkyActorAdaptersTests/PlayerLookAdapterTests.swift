// What the look and the body turn of an NPC read from the session, and what they send
// back to its graph.

@testable import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PlayerLookAdapterTests {
    private static let actor = ReferenceKey.plugin(name: "Test.esm", objectID: 1)
    private static let other = ReferenceKey.plugin(name: "Test.esm", objectID: 2)
    private let host = ActorHost()
    private let player: PlayerWorldAdapter
    private let bridge = FakePapyrusWorldStateBridgePort()

    init() {
        player = PlayerWorldAdapter(game: host, stage: nil)
        bridge.scriptedStateResult = ScriptedReferenceState()
        host.fakeScripts.bridge = bridge
        host.fakePackages.packageLookResult = PackageLook.none
        host.fakeIdles.furnitureResolutionValue = .empty
        host.fakeStoryManager.social.stateValue = SocialState()
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
    }

    @Test func aPlainActorMayTurnItsBody() {
        #expect(player.bodyTurnFacts(of: Self.actor) == BodyTurnFacts())
    }

    @Test func walkingAndKnockdownsHoldTheBody() {
        host.fakeStreamer.actors.isActorWalkingResult = true
        host.fakePackages.packageLookResult = PackageLook(bodyTurn: .whileStill, place: Self.other)
        host.fakeRagdoll.knockdowns.phases[Self.actor] = .gettingUp(elapsed: 0, duration: 1)
        let facts = player.bodyTurnFacts(of: Self.actor)
        #expect(facts.isStuck && facts.isBusy && facts.isMoving)
        #expect(facts.package == .whileStill)
        #expect(!facts.placeHolds, "the place is not loaded")
    }

    @Test func theBodyTurnsAlongTheLineToThePoint() {
        #expect(player.turnBody(of: Self.actor, toward: .one, within: 5) == nil)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(key: Self.actor, feet: .zero)
        _ = player.turnBody(of: Self.actor, toward: [10, 0, 0], within: 5)
        let actors = host.fakeStreamer.actors
        #expect(actors.turnActorCalls.map(\.actor) == [Self.actor])
        player.releaseBody(of: Self.actor)
        #expect(actors.releaseActorFacingCalls == [Self.actor])
        host.fakeActorWorld.isInCombatResult = true
        player.releaseBody(of: Self.actor)
        #expect(actors.releaseActorFacingCalls.count == 1, "a fight holds the body")
    }

    @Test func theGraphGetsTheTargetAndSaysWhenItIsOutOfReach() {
        player.steerHead(of: Self.actor, toward: [1, 2, 3])
        player.steerHead(of: Self.actor, toward: nil)
        #expect(host.fakeActorGraphs.setVariableCalls.map(\.value) == [
            .bool(true), .quad([1, 2, 3, 0]), .bool(false)
        ])
        #expect(!player.isLookOutOfReach(of: Self.actor))
        host.fakeActorGraphs.variableResult = .bool(true)
        #expect(player.isLookOutOfReach(of: Self.actor))
        #expect(!player.isDoor(Self.other))
    }

    @Test func aLookDropsTheScriptsTarget() {
        player.dropScriptLook(of: Self.actor)
        player.dropBodyLook(of: Self.actor)
        #expect(bridge.updateScriptedStateCalls == [Self.actor, Self.actor])
    }

    @Test func theSlotsComeFromThePackageTheScriptAndTheTalk() {
        var scripted = ScriptedReferenceState()
        scripted.setForm(ScriptedStateName.lookAt, .player)
        bridge.scriptedStateResult = scripted
        host.fakePackages.packageLookResult = PackageLook(exact: Self.other, actor: .player)
        var look = player.looks.facts.lookFacts(of: Self.actor)
        #expect(look.targets[.exact] == Self.other)
        #expect(look.targets[.script] == .player)
        #expect(look.targets[.actor] == .player)
        #expect(look.targets[.combat] == nil)

        var social = SocialState()
        social.conversations = [SocialConversation(
            speaker: Self.other, partner: Self.actor, startedAt: 0, phase: .talking
        )]
        host.fakeStoryManager.social.stateValue = social
        look = player.looks.facts.lookFacts(of: Self.actor)
        #expect(look.targets[.actor] == Self.other, "the talk partner comes first")
    }
}
