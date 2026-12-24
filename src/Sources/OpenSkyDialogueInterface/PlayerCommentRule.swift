// Which NPC comments on what the player just did, and plays the idle for it.
// See docs/skyrim/dialogue/player-comments.md.

public import OpenSkyFormatsESM

/// One NPC as the comment rule sees it.
nonisolated public struct PlayerCommentWitness: Equatable, Sendable {
    public var isDead = false
    public var isFighting = false
    public var isAsleep = false
    public var detectsPlayer = false
    public var isTeammate = false
    /// It waits for an order of the player.
    public var awaitsOrder = false
    public var isTalking = false
    /// Paralysed, knocked down, unconscious, or bleeding out.
    public var isHelpless = false
    /// Its package has the `PKDT` interrupt flag 0x10.
    public var packageAllowsReaction = false

    public init() {}

    public var isFit: Bool {
        detectsPlayer && packageAllowsReaction && !isDead && !isFighting && !isAsleep
            && !isTeammate && !awaitsOrder && !isTalking && !isHelpless
    }

    /// Whether it may comment on the bow that points at it. A teammate may too.
    public var isFitToBeAimedAt: Bool {
        packageAllowsReaction && !isDead && !isFighting && !isAsleep && !isTalking && !isHelpless
    }
}

nonisolated public enum PlayerCommentRule {
    /// Only this many of the nearest NPCs are looked at. An unfit one uses up a place.
    static let nearestCount = 10
    /// An NPC this far away is already too far.
    static let distance: Float = 350
    /// The player's aim is noticed up to and including this distance.
    public static let aimDistance: Float = 400

    /// The nearest fit NPC, or nil.
    public static func commenter(
        among distances: [ReferenceKey: Float],
        witness: (ReferenceKey) -> PlayerCommentWitness
    ) -> ReferenceKey? {
        distances
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .prefix(nearestCount)
            .prefix { $0.value < distance }
            .first { witness($0.key).isFit }?.key
    }

    /// Whether the actor under the crosshair comments on the bow zoom.
    public static func mindsAim(
        distance: Float, witness: () -> PlayerCommentWitness
    ) -> Bool {
        distance <= aimDistance && witness().isFitToBeAimedAt
    }
}
