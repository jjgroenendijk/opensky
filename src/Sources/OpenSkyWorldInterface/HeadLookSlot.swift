public import OpenSkyFormatsESM

/// The look slots of an actor above the default target. The highest one that holds a target
/// wins (docs/skyrim/animation/head-tracking.md#what-an-actor-looks-at).
nonisolated public enum HeadLookSlot: Int, CaseIterable, Comparable, Sendable {
    /// An actor: the one a line is said to, a partner, a leader, or a first threat.
    case actor = 1
    /// `Actor.SetLookAt`, or the listener of a scene line.
    case script = 2
    case combat = 3
    /// The player, during a conversation.
    case dialogue = 4
    /// The exact target of a package step, or a warned actor.
    case exact = 5

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// When the package of an actor lets the body turn to a look target
/// (docs/skyrim/animation/body-turn.md#the-package-of-the-actor).
nonisolated public enum PackageBodyTurn: Equatable, Sendable {
    case always
    case never
    case whileStill
    /// At a heading marker, an idle marker, or furniture only an exact target turns the body.
    case unlessPlaceHolds
}

/// What the package an actor runs says about its look.
nonisolated public struct PackageLook: Equatable, Sendable {
    /// The target of a shout, spell, or weapon step.
    public var exact: ReferenceKey?
    /// The leader of a Follow, or the target of an Activate.
    public var actor: ReferenceKey?
    public var bodyTurn: PackageBodyTurn
    /// The reference the package's place is near.
    public var place: ReferenceKey?

    public static let none = PackageLook()

    public init(
        exact: ReferenceKey? = nil, actor: ReferenceKey? = nil,
        bodyTurn: PackageBodyTurn = .always, place: ReferenceKey? = nil
    ) {
        self.exact = exact
        self.actor = actor
        self.bodyTurn = bodyTurn
        self.place = place
    }
}
