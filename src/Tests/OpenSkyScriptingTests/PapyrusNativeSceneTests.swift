// `GetCurrentScene` asks the story bridge which scene holds the reference.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

/// A queue with no event.
private final class EmptyStoryQueue: PapyrusStoryQueue {
    let queueHasTime = true
    let queuedEventCount = 0
    let nextPriorityOrder: UInt32? = nil

    func beginQueueFrame() {}
    func walkPriorityEvent() -> Bool {
        true
    }

    func walkQueue() {}
    func dropOutrankedWalk() {}
    func withoutBudget(_ body: () -> Void) {
        body()
    }
}

private final class FakeStoryBridge: PapyrusStoryBridge {
    var scenes: [ReferenceKey: FormID] = [:]

    func sendStoryEvent(_ event: StoryEventData, answer: ((Bool) -> Void)?) {
        answer?(false)
    }

    let newestStoryEventNumber: UInt64 = 0

    func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void) {
        answer(false)
    }

    let storyQueue: any PapyrusStoryQueue = EmptyStoryQueue()

    func startScene(_ scene: FormID, force: Bool) -> Bool {
        false
    }

    var said: [(topic: FormID, speaker: ReferenceKey)] = []
    var inHead: [Bool] = []
    var targets: [ReferenceKey: ReferenceKey] = [:]

    func sayTopicLine(
        topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?, inPlayersHead: Bool
    ) -> Bool {
        said.append((topic, speaker))
        inHead.append(inPlayersHead)
        return true
    }

    func dialogueTarget(of actor: ReferenceKey) -> ReferenceKey? {
        targets[actor]
    }

    func stopScene(_ scene: FormID) {}

    func isScenePlaying(_ scene: FormID) -> Bool {
        false
    }

    func currentScene(of reference: ReferenceKey) -> FormID? {
        scenes[reference]
    }
}

@MainActor
struct PapyrusNativeSceneTests {
    @Test func currentSceneNamesTheSceneThatHoldsTheReference() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let read = { fixture.call("GetCurrentScene", returnType: .object("Scene")) }
        guard case .failed = read() else {
            Issue.record("GetCurrentScene answered without the scene runtime")
            return
        }

        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        #expect(read() == .returned(.none))
        story.scenes[fixture.key] = FormID(PapyrusNativeReferenceFixture.doorID)
        #expect(read() == .returned(.object(fixture.handle(PapyrusNativeReferenceFixture.doorID))))
    }

    @Test func sayHandsTheTopicToTheStoryBridge() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        let topic = PapyrusValue.object(fixture.handle(PapyrusNativeReferenceFixture.doorID))
        #expect(fixture.call("Say", arguments: [topic, .none, .boolean(false)]) == .returned(.none))
        #expect(story.said.map(\.speaker) == [fixture.key])
        #expect(story.said.map(\.topic) == [FormID(PapyrusNativeReferenceFixture.doorID)])

        #expect(fixture.call("Say", arguments: [.none, .none, .boolean(false)]) == .returned(.none))
        #expect(story.said.count == 1)

        _ = fixture.call("Say", arguments: [topic, .none, .boolean(true)])
        #expect(story.inHead == [false, true])
    }

    @Test func theDialogueTargetComesFromTheStoryBridge() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        fixture.session.bridge.natives.session.conditionEvaluator = {
            ConditionEvaluator(context: ConditionContext().using(ConditionFunctionRegistry()))
        }
        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        let read = {
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "GetDialogueTarget", receiver: fixture.receiver,
                returnType: .object("Actor")
            ))
        }
        #expect(read() == .returned(.none))
        story.targets[fixture.key] = .player
        let player = fixture.session.world.objectHandle(for: .player)
        #expect(read() == .returned(.object(player)))
    }

    /// `SendStoryEventAndWait` waits until the story manager has walked the event.
    @Test func aStoryEventCanBeWaitedFor() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        func send() -> PapyrusNativeResult {
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Keyword", "SendStoryEventAndWait", receiver: fixture.receiver,
                arguments: [], returnType: .boolean
            ))
        }
        let story = FakeStoryBridge()
        fixture.session.bridge.ports.story = story
        guard case .failed = send() else {
            Issue.record("the start-game pass is not done, so the call must fail")
            return
        }
        var state = StoryManagerState()
        state.isNewGamePassDone = true
        fixture.session.bridge.worldState.set(state, for: .player)
        let result = withExtendedLifetime(story) { send() }
        guard case .suspended = result else {
            Issue.record("the call answered \(result)")
            return
        }
    }
}
