// Which NPC comments on an act of the player, and what it says.
// docs/skyrim/dialogue/player-comments.md.

import OpenSkyConditions
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
@testable import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PlayerCommentTests {
    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "base.esm", objectID: id)
    }

    private static var fit: PlayerCommentWitness {
        var witness = PlayerCommentWitness()
        witness.detectsPlayer = true
        witness.packageAllowsReaction = true
        return witness
    }

    @Test func theNearestFitActorIsPicked() {
        let distances = [Self.key(1): Float(300), Self.key(2): 100, Self.key(3): 200]
        let picked = PlayerCommentRule.commenter(among: distances) { actor in
            var witness = Self.fit
            witness.isTalking = actor == Self.key(2)
            return witness
        }
        #expect(picked == Self.key(3))
    }

    @Test func exactly350UnitsIsTooFar() {
        #expect(PlayerCommentRule.commenter(among: [Self.key(1): 350]) { _ in Self.fit } == nil)
        #expect(PlayerCommentRule.commenter(among: [Self.key(1): 349.9]) { _ in Self.fit } != nil)
    }

    @Test func unfitActorsUseUpThePlaces() {
        let distances = Dictionary(uniqueKeysWithValues: (1 ... 11).map {
            (Self.key($0), Float($0))
        })
        let picked = { (fitActor: UInt32) in
            PlayerCommentRule.commenter(among: distances) { actor in
                actor == Self.key(fitActor) ? Self.fit : PlayerCommentWitness()
            }
        }
        #expect(picked(10) == Self.key(10))
        #expect(picked(11) == nil)
    }

    @Test func eachOfTheseStatesMakesAnActorUnfit() {
        #expect(Self.fit.isFit)
        let states: [WritableKeyPath<PlayerCommentWitness, Bool>] = [
            \.isDead, \.isFighting, \.isAsleep, \.isTeammate, \.awaitsOrder, \.isTalking,
            \.isHelpless
        ]
        for state in states {
            var witness = Self.fit
            witness[keyPath: state] = true
            #expect(!witness.isFit)
        }
    }

    @Test func aTeammateUpTo400UnitsAwayMindsTheAim() {
        var witness = Self.fit
        witness.isTeammate = true
        #expect(PlayerCommentRule.mindsAim(distance: 400) { witness })
        #expect(!PlayerCommentRule.mindsAim(distance: 400.1) { witness })
        witness.isHelpless = true
        #expect(!PlayerCommentRule.mindsAim(distance: 100) { witness })
    }

    @Test func anActMakesAShortWaitATenthOfASecond() throws {
        let coordinator = try coordinator()
        coordinator.notePlayerAct(now: 5)
        #expect(!coordinator.isSharedReady(.knockOver, now: 5.05))
        #expect(coordinator.isSharedReady(.knockOver, now: 5.11))
        _ = coordinator.commentOnPlayer(.knockOver, speaker: Self.key(0x99), now: 6)
        coordinator.notePlayerAct(now: 7)
        #expect(!coordinator.isSharedReady(.knockOver, now: 25))
        #expect(coordinator.isSharedReady(.knockOver, now: 26))
    }

    @Test func theCommenterStandsForFiveSecondsAtMost() throws {
        let coordinator = try coordinator()
        let speaker = Self.key(0x99)
        _ = coordinator.advanceDialogueMode(now: 0)
        #expect(coordinator.standWithPlayer(speaker) == [.letStand(speaker)])
        #expect(coordinator.talkStays.isEmpty, "a comment is no talk")
        #expect(coordinator.advanceDialogueMode(now: 4.9).isEmpty)
        #expect(coordinator.advanceDialogueMode(now: 5.1) == [.endStanding(speaker)])
        #expect(coordinator.endStay(of: speaker).isEmpty)
        _ = coordinator.standWithPlayer(speaker)
        #expect(coordinator.endStay(of: speaker) == [.endStanding(speaker)])
    }

    @Test func anActorWithoutALineForTheActGreets() throws {
        let coordinator = try coordinator()
        let speaker = DialogueRuntimeFixture.speakerKey
        let line = coordinator.commentOnPlayer(.playerAction("PCSH"), speaker: speaker, now: 0)
        #expect(line?.info.rawValue == DialogueRuntimeFixture.greetingInfo)
        #expect(!coordinator.isSharedReady(.knockOver, now: 19))
        #expect(!coordinator.isSharedReady(.hello, now: 2))
    }

    @Test func theWaitStartsAlsoWithoutALine() throws {
        let coordinator = try coordinator()
        let stranger = Self.key(0x99)
        let line = coordinator.commentOnPlayer(.knockOver, speaker: stranger, now: 0)
        #expect(line == nil)
        #expect(!coordinator.isSharedReady(.playerAction("PCSH"), now: 19))
        #expect(coordinator.isSharedReady(.hello, now: 0))
    }

    /// A load or a new game sets this wait to 0 and leaves the others.
    @Test func endingTheWaitLetsTheNextActGetAComment() throws {
        let coordinator = try coordinator()
        let speaker = DialogueRuntimeFixture.speakerKey
        _ = coordinator.commentOnPlayer(.playerAction("PCSH"), speaker: speaker, now: 0)
        #expect(!coordinator.isSharedReady(.knockOver, now: 1))
        coordinator.endCommentWait()
        #expect(coordinator.isSharedReady(.knockOver, now: 1))
        #expect(!coordinator.isSharedReady(.hello, now: 1))
    }

    @Test func nobodySpeaksWhileThePlayerIsInAConversation() throws {
        let coordinator = try coordinator()
        let speaker = DialogueRuntimeFixture.speakerKey
        _ = coordinator.begin(with: speaker)
        #expect(coordinator.commentOnPlayer(.knockOver, speaker: speaker, now: 0) == nil)
        #expect(!coordinator.isSharedReady(.knockOver, now: 19))
    }

    private func coordinator() throws -> DialogueCoordinator {
        let world = try FakeDialogueWorld(
            quests: QuestResolution(defaults: DialogueRuntimeFixture.questStore()),
            context: DialogueRuntimeFixture.context()
        )
        return try DialogueCoordinator(
            store: WorldStateStore(), world: world, index: DialogueRuntimeFixture.dialogueStore()
        )
    }
}
