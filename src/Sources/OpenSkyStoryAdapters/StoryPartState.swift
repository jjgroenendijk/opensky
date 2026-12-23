// What the Story adapter parts remember between calls. The owner keeps one and hands it to
// each part that needs it, so no part holds the owner.

import OpenSkyConditions
public import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkySessionInterface
public import OpenSkyWorldState

/// The body turn of one speaker while its scene line plays.
struct SceneLineFacing {
    let listener: ReferenceKey
    /// The scene second at which the line ends.
    let until: Double
    var isOutOfRange = false
    var isTurning = false
}

public final class StoryPartState {
    /// The session's prebuilt persistent reference index. Nil without game data.
    public var persistentReferences: RuntimeReferenceIndex?
    /// Voice file lengths for scene lines. Nil without game data.
    public var voiceTimer: SceneVoiceTimer?
    /// Voice file paths for scene and menu lines. Nil without game data.
    public var voiceLocator: VoiceLineLocator?
    /// Scene seconds: the sum of the frame times, which no pausing menu moves
    /// (docs/skyrim/dialogue/scenes.md#time).
    public private(set) var sceneSeconds: Double = 0
    /// The scene emotion each loaded face was given.
    var sceneFaces: [ReferenceKey: SceneEmotion] = [:]
    /// The speakers whose scene line waits until they face the player: this frame's and the
    /// last frame's.
    var waitingSpeakers: Set<ReferenceKey> = []
    var waitedSpeakers: Set<ReferenceKey> = []
    /// Whom each speaker of a scene line with the face target flag turns to.
    var lineFacings: [ReferenceKey: SceneLineFacing] = [:]
    /// The ambient speech pass's frame count.
    public var framesSinceAmbientSpeech = 0
    /// The dead actors of the last pass. Nil before the first pass, so bodies that lie
    /// there at a load have no witnesses.
    public var knownDead: Set<ReferenceKey>?
    public var lastAmbientSpeechSeconds: Double?
    /// Whom each actor last spoke to, and until which scene second its own line lasts.
    var addressed: [ReferenceKey: (target: ReferenceKey, until: Double)] = [:]

    public init() {}

    func advanceSceneTime(by seconds: Float) {
        sceneSeconds += Double(max(seconds, 0))
    }
}

extension StoryManagerPort {
    /// An event with no `L1` takes the location of its `R1`, or the player's. An item the
    /// player gets always has the player's.
    func sendLocated(
        _ event: StoryEventData, answer: ((Bool) -> Void)? = nil, context: () -> ConditionContext
    ) {
        var event = event
        if event.location1 == nil {
            let place = event.event == "AIPL" ? .player : event.actor1 ?? .player
            event.location1 = context().data.currentLocation(of: place)
        }
        send(event, answer: answer)
    }
}
