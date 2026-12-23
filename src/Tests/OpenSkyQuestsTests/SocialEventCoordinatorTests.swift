// The shell of the social pass: the pass every frame, a `DialogueActivate`
// conversation, and the state a save restores.

import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyQuests
import OpenSkyQuestsInterface
import Testing

@MainActor
struct SocialEventCoordinatorTests {
    private final class World: SocialEventWorld {
        var frame: SocialFrame?

        func socialFrame(partners _: [ReferenceKey]) -> SocialFrame? {
            frame
        }

        func socialCanSee(_: SocialActor, _: SocialActor) -> Bool {
            true
        }

        func socialDetects(_: SocialActor, _: SocialActor) -> Bool {
            true
        }

        func socialNotices(_: SocialActor, _: SocialActor) -> Bool {
            true
        }
    }

    private let first = ReferenceKey.plugin(name: "test.esm", objectID: 0x100)
    private let second = ReferenceKey.plugin(name: "test.esm", objectID: 0x101)
    private let third = ReferenceKey.plugin(name: "test.esm", objectID: 0x102)

    private func events(_ commands: [SocialEventCommand]) -> [String] {
        commands.compactMap { command in
            guard case let .reportStoryEvent(event) = command else { return nil }
            return event.event.description
        }
    }

    /// The pair `distance` apart, both free to talk.
    private func pairFrame(_ distance: Float, now: Double) -> SocialFrame {
        SocialFrame(
            actors: [
                SocialActor(key: first, feet: .zero, interruptFlags: 0x02),
                SocialActor(key: second, feet: SIMD3(distance, 0, 0), interruptFlags: 0x02)
            ],
            now: now, isInterior: false, playerInConversation: false, player: .zero
        )
    }

    /// The story manager started a quest for the first actor's own `ADIA`.
    private func ask(_ social: SocialEventCoordinator) {
        var saved = SocialState()
        saved.conversations = [SocialConversation(speaker: first, partner: second, startedAt: 0)]
        social.restore(saved)
        var event = StoryEventData(event: "ADIA")
        event.actor1 = first
        event.actor2 = second
        social.storyEventAnswered(event, startedQuest: true)
    }

    @Test func dialogueActivateSendsADIAOnTheNextTick() {
        let social = SocialEventCoordinator(world: World())
        #expect(social.requestConversation(speaker: first, partner: second, now: 5))
        #expect(events(social.tick()) == ["ADIA"])
        #expect(social.tick().isEmpty, "the commands go out once")
        #expect(social.sentCounts[FourCC("ADIA")] == 1)
        #expect(social.recent.map(\.event.description) == ["ADIA"])
        let talk = social.state.conversations.first
        #expect(talk?.answerSeconds == SocialLimits.dialogueActivateAnswerSeconds)
        #expect(social.state.recentPartners[second] == [first])
    }

    @Test func aBusyOrSameActorStartsNoConversation() {
        let social = SocialEventCoordinator(world: World())
        #expect(!social.requestConversation(speaker: first, partner: first, now: 0))
        social.requestConversation(speaker: first, partner: second, now: 0)
        #expect(!social.requestConversation(speaker: third, partner: second, now: 0))
        #expect(social.state.conversations.count == 1)
    }

    @Test func aLargeCreatureLooksFarther() {
        let social = SocialEventCoordinator(world: World())
        #expect(social.headTrackReach(isLargeCreature: false) == 400)
        #expect(social.headTrackReach(isLargeCreature: true) == 12000)
    }

    @Test func theWalkersAndWatchersAreReadFromTheState() {
        let social = SocialEventCoordinator(world: World())
        var saved = SocialState()
        saved.conversations = [SocialConversation(
            speaker: first, partner: second, startedAt: 0, phase: .approaching
        )]
        saved.spectators[third] = SocialSpectator(threats: [], startedAt: 0)
        social.restore(saved)
        #expect(social.approachingSpeakers == [first])
        #expect(social.isWatchingCombat(third))
        #expect(!social.isWatchingCombat(second))
        social.reset()
        #expect(social.state == SocialState())
        #expect(social.approachingSpeakers.isEmpty)
    }

    /// A waiting conversation scene asks its pair to meet. The first actor walks when its own
    /// `ADIA` started the quest, and the end of the scene lets both go.
    @Test func theActorThatAskedWalksToItsPartner() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        ask(social)
        #expect(!social.meetForScene(first: first, second: second, now: 0))
        #expect(social.state.sceneMeetings == [first])
        #expect(social.state.askers.isEmpty, "the mark is used once")
        world.frame = pairFrame(2000, now: 0)
        social.runPass()
        #expect(social.state.conversations.first?.phase == .approaching)
        #expect(social.approachingSpeakers.isEmpty, "the scene has not begun, so nothing pauses")
        #expect(social.tick().contains(.walk(first, to: SIMD3(2000, 0, 0))))

        world.frame = pairFrame(100, now: 1)
        #expect(!social.meetForScene(first: first, second: second, now: 1))
        social.runPass()
        #expect(social.meetForScene(first: first, second: second, now: 1))
        _ = social.tick()

        world.frame = nil
        social.sceneEnded(first: first, second: second)
        #expect(social.tick().contains(.release(second)))
        #expect(social.state.sceneMeetings.isEmpty)
        #expect(social.state.conversations.isEmpty)
    }

    /// A quest that starts in another way, also from a package's `ADIA`, sends the second.
    @Test func theSecondActorWalksWhenTheFirstDidNotAsk() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        social.requestConversation(speaker: first, partner: second, now: 0)
        #expect(!social.meetForScene(first: first, second: second, now: 0))
        #expect(social.state.sceneMeetings == [second])
        world.frame = pairFrame(2000, now: 0)
        #expect(social.tick().contains(.walk(second, to: .zero)))
    }

    /// A partner on its way into a seat refuses the walk, and nobody asks for it again.
    @Test func aPartnerThatSitsDownRefusesTheWalk() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        ask(social)
        var frame = pairFrame(1000, now: 0)
        frame.actors[1].isChangingSeat = true
        world.frame = frame
        social.runPass()
        #expect(!social.meetForScene(first: first, second: second, now: 0))
        #expect(social.isWalkRefused(first: first))
        world.frame = pairFrame(50, now: 5)
        social.runPass()
        #expect(!social.meetForScene(first: first, second: second, now: 5))
        #expect(social.state.conversations.isEmpty)
        social.sceneEnded(first: first, second: second)
        #expect(!social.isWalkRefused(first: first))
    }

    @Test func aBusyPairIsNotAskedToMeet() {
        let social = SocialEventCoordinator(world: World())
        social.requestConversation(speaker: second, partner: third, now: 0)
        #expect(!social.meetForScene(first: first, second: second, now: 0))
        #expect(!social.meetForScene(first: first, second: first, now: 0))
        #expect(social.state.conversations.count == 1)
    }

    @Test func theSpeakerWalksToAPartnerWithNoLoadedBodyAndMeetsItThere() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        func frame(speakerAt distance: Float, now: Double, place: SIMD3<Float>?) -> SocialFrame {
            var frame = SocialFrame(
                actors: [SocialActor(
                    key: first,
                    feet: SIMD3(distance, 0, 0),
                    interruptFlags: 0x02
                )],
                now: now, isInterior: false, playerInConversation: false, player: .zero
            )
            frame.absentPartners[second] = place
            return frame
        }
        let place = SIMD3<Float>(900, 0, 0)
        ask(social)
        #expect(!social.meetForScene(first: first, second: second, now: 0))
        #expect(social.sceneMeetingPartners == [second, first])
        world.frame = frame(speakerAt: 0, now: 0, place: place)
        #expect(social.tick().contains(.walk(first, to: place)))
        #expect(social.state.conversations.first?.phase == .approaching)

        #expect(!social.meetForScene(first: first, second: second, now: 1))
        world.frame = frame(speakerAt: 300, now: 1, place: place)
        #expect(social.tick().isEmpty, "the walk is asked once")
        #expect(!social.meetForScene(first: first, second: second, now: 1))
        world.frame = frame(speakerAt: 890, now: 2, place: place)
        #expect(social.tick() == [.stopWalking(first), .face(first, toward: place)])
        #expect(social.meetForScene(first: first, second: second, now: 2))
        #expect(social.tick().isEmpty, "the pair stays together")

        world.frame = frame(speakerAt: 890, now: 3, place: nil)
        _ = social.tick()
        #expect(social.state.conversations.isEmpty, "a partner with no known place ends it")
    }

    @Test func thePassRunsEveryFrameWhileAWorldIsLoaded() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        let body = SocialActor(
            key: second, feet: SIMD3(100, 0, 0), interruptFlags: 0, isDead: true
        )
        world.frame = SocialFrame(
            actors: [SocialActor(key: first, feet: .zero, interruptFlags: 0x08), body],
            now: 0, isInterior: false, playerInConversation: false, player: .zero
        )
        #expect(events(social.tick()) == ["DEAD"])
        world.frame = nil
        #expect(social.tick().isEmpty, "no world, no pass")
    }

    @Test func theStoryManagersAnswerEndsAPairAndAKillIsRemembered() {
        let social = SocialEventCoordinator(world: World())
        var saved = SocialState()
        saved.conversations = [SocialConversation(speaker: first, partner: second, startedAt: 0)]
        social.restore(saved)
        var event = StoryEventData(event: "ADIA")
        event.actor1 = first
        event.actor2 = second
        social.storyEventAnswered(StoryEventData(event: "AHEL"), startedQuest: false)
        #expect(social.state.conversations.count == 1)
        social.storyEventAnswered(event, startedQuest: false)
        #expect(social.state.conversations.isEmpty)
        social.noteKill(victim: third, killer: first)
        #expect(social.state.bodyKillers[third] == first)
    }
}

extension SocialEventCoordinatorTests {
    /// A seated speaker stands up first, and walks once it has left its seat.
    @Test func aSeatedSpeakerWalksOnceItStands() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        ask(social)
        _ = social.meetForScene(first: first, second: second, now: 0)
        let walk = SocialEventCommand.walk(first, to: SIMD3(2000, 0, 0))
        var seated = pairFrame(2000, now: 0)
        seated.actors[0].posture = .sitting
        world.frame = seated
        let stands = social.tick()
        #expect(stands.contains(.standUp(first)))
        #expect(!stands.contains(walk))

        seated = pairFrame(2000, now: 1)
        seated.actors[0].isChangingSeat = true
        world.frame = seated
        #expect(!social.tick().contains(walk))
        world.frame = pairFrame(2000, now: 2)
        #expect(social.tick().contains(walk))
        world.frame = pairFrame(2000, now: 60)
        #expect(!social.tick().contains(walk), "it has its path")
        world.frame = pairFrame(2050, now: 61)
        #expect(!social.tick().contains(walk), "the partner moved less than 100 units")
    }

    /// Nothing moves a walker with no loaded body, so its scene waits until it is near.
    @Test func aWalkerWithNoLoadedBodyMeetsItsPartnerOnlyWhenItIsNear() {
        let world = World()
        let social = SocialEventCoordinator(world: world)
        ask(social)
        _ = social.meetForScene(first: first, second: second, now: 0)
        func frame(walkerAt x: Float, now: Double) -> SocialFrame {
            var frame = pairFrame(1000, now: now)
            frame.actors.removeFirst()
            frame.absentPartners[first] = SIMD3(x, 0, 0)
            return frame
        }
        world.frame = frame(walkerAt: 0, now: 100)
        #expect(social.tick().isEmpty)
        #expect(!social.meetForScene(first: first, second: second, now: 100))
        world.frame = frame(walkerAt: 850, now: 101)
        _ = social.tick()
        #expect(social.meetForScene(first: first, second: second, now: 101))
    }
}
