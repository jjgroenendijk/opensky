// The distances and times of NPC social behaviour that no game setting holds.
// docs/skyrim/dialogue/random-conversations.md#settings.

import Foundation

/// The fixed distances and times of the social pass that no game setting holds.
nonisolated public enum SocialLimits {
    /// Both actors of a conversation are this close to the player.
    public static let playerDistance: Float = 3000
    /// Indoors, the pair's height difference is below this.
    public static let interiorHeight: Float = 90
    /// How often an actor forgets its recent partners.
    public static let recentPartnerSeconds: Double = 120
    /// How long a `DialogueActivate` package waits for a quest to answer its `ADIA`.
    public static let dialogueActivateAnswerSeconds: Double = 20
    /// The speaker stops this close to the partner.
    public static let stopDistance: Float = 170
    /// A larger height difference adds itself to the stop and the trigger distance.
    public static let heightAllowance: Float = 20
    /// The scene's trigger distance when the speaker sees the partner.
    public static let seenTriggerDistance: Float = 500
    /// The speaker paths again when its goal is this far from the partner.
    public static let repathDistance: Float = 100
    /// How far an actor reacts to a body, and says its line.
    public static let bodyDistance: Float = 400
    /// How long a checked body waits before another actor reacts to it.
    public static let bodySeconds: Double = 20
    /// The finder walks this close to the body before its line.
    public static let bodyArriveDistance: Float = 100
    /// A finder that stands outside its goal asks for a path again after this time. The game
    /// asks at each AI update, which looks the same (docs/opensky/unverified-values.md).
    public static let finderPathSeconds: Double = 1
    /// Seconds between two detection passes of one actor, random in this range
    /// (docs/skyrim/dialogue/watching-and-bodies.md#the-detection-pass).
    public static let reactionSeconds: ClosedRange<Double> = 1 ... 2
    /// Watching ends this far from the fight's centre, and no watch starts farther.
    public static let watchDistance: Float = 2000
    /// How far a melee fighter and a ranged fighter widen the fight area.
    public static let meleeThreatDistance: Float = 512
    public static let rangedThreatDistance: Float = 256
    /// A watcher refreshes a threat it detects this often.
    public static let threatRefreshSeconds: Double = 2
    /// Seconds between two back-off steps of a watcher.
    public static let watchStepSeconds = 1.5
    /// A watcher inside the fight radius backs off this far outside it.
    public static let watchBackOff: Float = 128
    /// Shortest time between two comments of one watcher.
    public static let commentSeconds: Double = 20
    /// The next default look check after a talk with the player ends.
    public static let lookAfterTalkSeconds: Double = 1
    /// The default look target: how near an NPC may be, and the half angle for a new
    /// target (docs/skyrim/animation/head-tracking.md). `SocialSettings` holds the rest.
    public static let lookNearDistance: Float = 100
    public static let lookHalfAngle: Float = 120 * .pi / 180
    /// The `RACE DATA` size of a large creature: Extra Large.
    public static let largeCreatureRaceSize: UInt32 = 3
    /// Game units a second an actor moves to count as walking, as for a scene line.
    public static let movingSpeed: Float = 5
}
