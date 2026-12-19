// What the Story adapter parts remember between calls. The owner keeps one and hands it to
// each part that needs it, so no part holds the owner.

import OpenSkyConditions
public import OpenSkyDialogue
public import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkySessionInterface
public import OpenSkyWorldState

public final class StoryPartState {
    /// The session's prebuilt persistent reference index. Nil without game data.
    public var persistentReferences: RuntimeReferenceIndex?
    /// Voice file lengths for scene lines. Nil without game data.
    public var voiceTimer: SceneVoiceTimer?
    /// Voice file paths for scene and menu lines. Nil without game data.
    public var voiceLocator: VoiceLineLocator?
    /// The ambient speech pass's frame count.
    /// The emotion of each speaker's scene action, until its line starts.
    public var sceneEmotions: [ReferenceKey: (type: UInt32, value: UInt32)] = [:]
    public var framesSinceAmbientSpeech = 0
    /// The dead actors of the last pass. Nil before the first pass, so bodies that lie
    /// there at a load have no witnesses.
    public var knownDead: Set<ReferenceKey>?
    public var lastAmbientSpeechSeconds: Double?

    public init() {}
}

extension StoryManagerPort {
    /// An event with no `L1` takes the location of its `R1`, or the player's.
    @discardableResult
    func fireLocated(
        _ event: StoryEventData, context: () -> ConditionContext
    ) -> StoryManagerWalk? {
        var event = event
        if event.location1 == nil {
            event.location1 = context().data.currentLocation(of: event.actor1 ?? .player)
        }
        return fire(event)
    }
}
