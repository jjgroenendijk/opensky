import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The events that wait for their walk (docs/skyrim/quests/start-and-stop.md#the-queue).
public protocol PapyrusStoryQueue: AnyObject {
    /// The queue starts its work of this frame, so its time budget runs from here.
    func beginQueueFrame()
    /// False once this frame's work on the queue has used its time.
    var queueHasTime: Bool { get }
    var queuedEventCount: Int { get }
    /// The place of the first priority event in the line that it shares with script starts;
    /// nil with none.
    var nextPriorityOrder: UInt32? { get }
    /// Walks the first priority event. False when the walk waits for a later frame.
    func walkPriorityEvent() -> Bool
    /// Walks the events that wait, until the time is used up.
    func walkQueue()
    /// Throws away the waiting fill of an event that is no priority event, when a priority
    /// entry waits.
    func dropOutrankedWalk()
    /// Runs `body` with no time budget. A fill that waits starts again in it.
    func withoutBudget(_ body: () -> Void)
}

/// What the story and scene natives reach. The app answers it.
public protocol PapyrusStoryBridge: AnyObject {
    /// Puts one event in the story queue. `answer` hears after the walk whether the event
    /// started a quest.
    func sendStoryEvent(_ event: StoryEventData, answer: ((Bool) -> Void)?)
    /// The number of the event sent last, which names it in a save.
    var newestStoryEventNumber: UInt64 { get }
    /// Hears the walk of an event that a save brought back.
    func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void)
    /// The queue of story events, which shares its time budget and its order with script starts.
    var storyQueue: any PapyrusStoryQueue { get }
    /// `speaker` says the first line of the `DIAL` that passes. A speaker that is not an
    /// actor picks the line as `speakAs`. `inPlayersHead` plays the line of a speaker that
    /// is not near without a place. False when no line passed
    /// (docs/skyrim/scripting/papyrus-world-reads.md#say).
    @discardableResult func sayTopicLine(
        topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?, inPlayersHead: Bool
    ) -> Bool
    /// Whom `actor` last spoke to, until its conversation ends.
    func dialogueTarget(of actor: ReferenceKey) -> ReferenceKey?
    /// True when the scene plays afterwards. `force` first stops the scenes that
    /// share an actor with it.
    func startScene(_ scene: FormID, force: Bool) -> Bool
    func stopScene(_ scene: FormID)
    func isScenePlaying(_ scene: FormID) -> Bool
    /// The playing scene `reference` acts in.
    func currentScene(of reference: ReferenceKey) -> FormID?
}
