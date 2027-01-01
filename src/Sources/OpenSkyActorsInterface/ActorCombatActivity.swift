// Combat values that actor state, conditions, and scripts read about any actor.

/// What one actor is doing about a fight, as `GetCombatState` spells it.
///
/// Three cases because the Creation Kit wiki documents three returns, and 16.7
/// is what makes the third reachable: an actor that lost its target and is
/// looking for it is neither out of combat nor fighting.
nonisolated public enum ActorCombatActivity: UInt8, Equatable, Sendable, CaseIterable {
    /// Not fighting. `GetCombatState` 0.
    ///
    /// Spelled `notFighting` rather than `none`, because `.none` on an
    /// `Optional` of this type would mean "no answer" and read identically at
    /// every call site that chains through one.
    case notFighting = 0
    /// Fighting. `GetCombatState` 1.
    case fighting = 1
    /// Searching for a target it lost. `GetCombatState` 2.
    case searching = 2
}

/// Where the weapon is. `drawing` lasts until the clip sends `weaponDraw`, and
/// `sheathing` until it sends `BeginWeaponSheathe`. The weapon is on the hand node for
/// `drawn` and `sheathing`, and on the sheathed node otherwise.
nonisolated public enum WeaponDrawState: String, Equatable, Sendable, CaseIterable {
    case sheathed
    case drawing
    case drawn
    case sheathing

    /// False while a draw or a sheathe goes on.
    public var isSettled: Bool {
        self == .sheathed || self == .drawn
    }

    /// Whether the attachment rides the hand node in this state.
    public var isWeaponInHand: Bool {
        self == .drawn || self == .sheathing
    }

    /// The weapon is out, or on its way out.
    public var isWeaponWanted: Bool {
        self == .drawn || self == .drawing
    }

    /// Whether a swing is allowed to start. Vanilla will not attack from a
    /// sheathed weapon; it draws first, which is the engine's job to sequence
    /// and not this type's.
    public var canAttack: Bool {
        self == .drawn
    }

    /// The state of an NPC nobody tracks a draw for: it holds its weapon while it fights
    /// or searches, and has it away otherwise.
    public static func ofNPC(_ activity: ActorCombatActivity) -> WeaponDrawState {
        activity == .notFighting ? .sheathed : .drawn
    }
}

/// What an actor's graph did with the last draw or sheathe it was sent.
nonisolated public enum WeaponDrawClip: Equatable, Sendable {
    /// The graph has no equip clip, so there is nothing to wait for.
    case missing
    /// The clip plays, or the graph has not updated yet.
    case playing
    /// The graph took no transition, or left the clip before its mark.
    case refused
}

/// One NPC's weapon: a draw starts when the actor wants its weapon out and ends at the mark
/// of the equip clip (docs/skyrim/animation/actor-graphs.md#when-an-attack-may-start).
nonisolated public struct NPCWeaponDraw: Equatable, Sendable {
    public private(set) var state = WeaponDrawState.sheathed
    /// What the graph was sent last; nil when no idle passed.
    public var event: String?
    private var isFinished = false

    public init() {}

    /// Hears one event the actor's graph fired.
    public mutating func hear(_ event: String) {
        switch state {
        case .drawing where Self.drawMarks.contains(event),
             .sheathing where Self.sheatheMarks.contains(event):
            isFinished = true
        // The graph put the weapon away by itself, as a new graph does in its first update.
        case .drawn where event == Self.putAway, .drawing where event == Self.putAway:
            state = .sheathed
            isFinished = false
        case .sheathing where event == Self.putAway:
            isFinished = true
        default:
            break
        }
    }

    /// One step. `wantsDrawn` is true while the actor fights or searches. A draw that is
    /// called off turns into a sheathe, and the other way round.
    /// - Returns: true when the graph must be sent the draw or the sheathe now: at its start,
    ///   and again after a refusal.
    public mutating func advance(wantsDrawn: Bool, clip: WeaponDrawClip) -> Bool {
        switch state {
        case .sheathed, .sheathing:
            if wantsDrawn {
                return begin(.drawing)
            }
        case .drawn, .drawing:
            if !wantsDrawn {
                return begin(.sheathing)
            }
        }
        guard state == .drawing || state == .sheathing else { return false }
        guard isFinished || clip == .missing else { return clip == .refused }
        state = state == .drawing ? .drawn : .sheathed
        return false
    }

    private mutating func begin(_ next: WeaponDrawState) -> Bool {
        state = next
        isFinished = false
        return true
    }

    private static let putAway = "weaponSheathe"
    private static let drawMarks: Set = ["weaponDraw", "WeapEquip_Out", "Magic_Equip_Out"]
    private static let sheatheMarks: Set = [
        "BeginWeaponSheathe", "Unequip_Out", "Magic_Unequip_Out"
    ]
}
