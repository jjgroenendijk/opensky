import Foundation

nonisolated public enum ArcheryGraphNames: Sendable {
    // MARK: - Events raised into the graph

    /// Begin drawing. Raised when the attack button goes down with a bow in hand;
    /// `1hm_behavior.hkx` enters `Bow_AttackState` on it. The graph fires `bowDrawStart`
    /// back from the draw clip, so that name is not an input.
    public static let bowAttackStart = "bowAttackStart"
    /// The crossbow's draw. The graph fires `bowDrawn` at once, so a bolt always leaves
    /// at full draw.
    public static let crossbowAttackStart = "crossbowAttackStart"
    /// Loose. Shared with melee's held power attack, which is the same button
    /// coming back up.
    public static let attackRelease = CombatGraphNames.attackRelease
    /// The graph's own give-up-the-draw event. The engine never raises it.
    public static let bowReset = "bowReset"

    /// Every event the archery runtime raises, in the order the runtime raises
    /// edges in.
    public static let raisedEvents = [bowAttackStart, crossbowAttackStart, attackRelease]

    // MARK: - Events observed coming back out

    /// The clip annotation that puts an arrow in the draw hand. This is the
    /// nock, and it is the frame the arrow becomes a visible attachment.
    public static let arrowAttach = "arrowAttach"
    /// Full draw reached. Past this the shot deals its full damage; see
    /// `ArcheryDamage`.
    public static let bowDrawn = "bowDrawn"
    /// The frame the arrow leaves the string. This is the spawn frame.
    public static let arrowRelease = "arrowRelease"
    /// The arrow leaves the hand, which is the frame its attachment is dropped.
    public static let arrowDetach = "arrowDetach"
    /// The two clip annotations that bracket the draw animation itself.
    public static let bowDraw = "BowDraw"
    public static let bowRelease = "BowRelease"

    /// Ends the Eagle Eye zoom; the crossbow release clips carry it after the bolt leaves.
    public static let bowZoomStop = "bowZoomStop"
    /// The weight of the additive zoom layer, which moves the field of view bone.
    public static let bowZoomAmount = "bowZoomAmt"

    /// Every event the archery state machine and the zoom act on when the graph fires it.
    public static let observedEvents = [
        arrowAttach, bowDrawn, arrowRelease, arrowDetach, bowReset, bowDraw, bowRelease,
        bowZoomStop
    ]
}
