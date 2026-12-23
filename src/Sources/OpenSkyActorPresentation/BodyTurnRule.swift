// Whether the body of an actor may turn to its look target
// (docs/skyrim/animation/body-turn.md#when-the-body-does-not-turn).

public import OpenSkyWorldInterface

/// What the running world says about the body of one actor.
nonisolated public struct BodyTurnFacts: Equatable, Sendable {
    /// It sits, sleeps, uses furniture, is paralysed, restrained, unconscious, or knocked
    /// down, gets up, or flies without hovering.
    public var isStuck: Bool
    /// It follows a path or fights, or its race never turns to look.
    public var isBusy: Bool
    /// It moves at 5 units a second or more.
    public var isMoving: Bool
    public var package: PackageBodyTurn
    /// The package's place is a heading marker, an idle marker, or furniture.
    public var placeHolds: Bool
    /// The player sneaks, and the actor does not detect the player.
    public var missesPlayer: Bool

    public init(
        isStuck: Bool = false, isBusy: Bool = false, isMoving: Bool = false,
        package: PackageBodyTurn = .always, placeHolds: Bool = false, missesPlayer: Bool = false
    ) {
        self.isStuck = isStuck
        self.isBusy = isBusy
        self.isMoving = isMoving
        self.package = package
        self.placeHolds = placeHolds
        self.missesPlayer = missesPlayer
    }

    /// Whether the body may turn to a target in `slot`.
    func allowsTurn(in slot: HeadLookSlot, isPlayer: Bool) -> Bool {
        guard !isStuck, !isBusy, !(isPlayer && missesPlayer) else { return false }
        return switch package {
        case .always: true
        case .never: false
        case .whileStill: !isMoving
        case .unlessPlaceHolds: !placeHolds || slot == .exact
        }
    }
}
