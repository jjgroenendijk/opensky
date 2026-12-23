// What an actor reacts to while the game picks its reaction idle: 305 `GetPlayerAction`,
// 274 `IsSmallBump`, and 642 `GetLastBumpDirection` hold only for that moment.
// See docs/skyrim/scripting/condition-functions-states.md#weight-player-actions-and-bumps.

public import OpenSkyFormatsESM

/// The `GetPlayerAction` numbers that pick a reaction idle, and that of a bump.
nonisolated public enum ReactionPlayerAction: Int, Sendable {
    case swing = 1
    case projectileSpell = 2
    case bowShot = 3
    case bump = 14
}

nonisolated public struct ReactionMomentResolution: Equatable, Sendable {
    public static let empty = ReactionMomentResolution(actor: nil, action: nil)

    /// The actor that reacts.
    public let actor: ReferenceKey?
    public let action: ReactionPlayerAction?
    /// Degrees from 0 to 360, clockwise from the actor's facing to the player.
    public var bumpDirection: Float = 0
    public var isSmallBump = false

    public init(actor: ReferenceKey?, action: ReactionPlayerAction?) {
        self.actor = actor
        self.action = action
    }

    public static func bump(
        of actor: ReferenceKey, direction: Float, isSmall: Bool
    ) -> ReactionMomentResolution {
        var moment = ReactionMomentResolution(actor: actor, action: .bump)
        moment.bumpDirection = direction
        moment.isSmallBump = isSmall
        return moment
    }
}

nonisolated extension ReactionMomentResolution: ConditionResolution {}
