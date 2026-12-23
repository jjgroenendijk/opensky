import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What the story and scene natives reach. The app answers it.
public protocol PapyrusStoryBridge: AnyObject {
    /// Puts one event in the story queue. `answer` hears after the walk whether the event
    /// started a quest.
    func sendStoryEvent(_ event: StoryEventData, answer: ((Bool) -> Void)?)
    /// The number of the event sent last, which names it in a save.
    var newestStoryEventNumber: UInt64 { get }
    /// Hears the walk of an event that a save brought back.
    func awaitStoryEvent(_ number: UInt64, answer: @escaping (Bool) -> Void)
    /// The story queue starts its work of this frame, so its time budget runs from here.
    func beginStoryQueueFrame()
    /// False once this frame's work on the queue has used its time.
    var storyQueueHasTime: Bool { get }
    /// Walks the events that wait, until the time is used up.
    func walkQueuedStoryEvents()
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
