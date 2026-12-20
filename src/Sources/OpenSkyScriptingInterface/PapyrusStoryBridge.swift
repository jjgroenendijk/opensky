import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What the story and scene natives reach. The app answers it.
public protocol PapyrusStoryBridge: AnyObject {
    /// Fires one event. True when it started a quest.
    func sendStoryEvent(_ event: StoryEventData) -> Bool
    /// `speaker` says the first line of the `DIAL` that passes. A speaker that is not an
    /// actor picks the line as `speakAs`. False when nothing was said
    /// (docs/skyrim/scripting/papyrus-world-reads.md#say).
    @discardableResult func say(topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?)
        -> Bool
    /// True when the scene plays afterwards. `force` first stops the scenes that
    /// share an actor with it.
    func startScene(_ scene: FormID, force: Bool) -> Bool
    func stopScene(_ scene: FormID)
    func isScenePlaying(_ scene: FormID) -> Bool
    /// The playing scene `reference` acts in.
    func currentScene(of reference: ReferenceKey) -> FormID?
}
