// A story bridge that starts nothing, over a story queue the test may give.

@testable import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// A queue with no event.
final class EmptyStoryQueue: PapyrusStoryQueue {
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

/// Keeps who waits for which event, and lets the test answer.
final class StoryBridgeStub: PapyrusStoryBridge {
    var answers: [UInt64: (Bool) -> Void] = [:]
    let newestStoryEventNumber: UInt64 = 0
    let storyQueue: any PapyrusStoryQueue

    init(queue: any PapyrusStoryQueue = EmptyStoryQueue()) {
        storyQueue = queue
    }

    func sendStoryEvent(_: StoryEventData, answer _: ((Bool) -> Void)?) {}

    func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void) {
        answers[number] = answer
    }

    func sayTopicLine(
        topic _: FormID, speaker _: ReferenceKey, speakAs _: ReferenceKey?, inPlayersHead _: Bool
    ) -> Bool {
        false
    }

    func dialogueTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    func startScene(_: FormID, force _: Bool) -> Bool {
        false
    }

    func stopScene(_: FormID) {}

    func isScenePlaying(_: FormID) -> Bool {
        false
    }

    func currentScene(of _: ReferenceKey) -> FormID? {
        nil
    }
}
