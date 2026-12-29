// Which hand an item or a spell goes to, and when a press takes it off instead.
// See docs/skyrim/items/hands.md#the-hand-of-each-input.

public import OpenSkyGameData

/// How the player asked for an item or a spell.
nonisolated public enum HandPress: Equatable, Sendable {
    /// Activate, Accept, or a menu row that names no hand.
    case activate
    case rightAttack
    case leftAttack
    case hotkey

    /// The hand an attack button names.
    var hand: HandSlots? {
        switch self {
        case .rightAttack: .rightHand
        case .leftAttack: .leftHand
        case .activate, .hotkey: nil
        }
    }
}

/// What a press does. `ready` into the other hand moves a single copy there.
nonisolated public enum HandAction: Equatable, Sendable {
    case ready(HandSlots)
    case takeOff(HandSlots)
    case nothing
}

/// One item or spell the player can hold, and where it is now.
nonisolated public struct HandCandidate: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case spell
        case scroll
        /// A one-handed weapon or a staff.
        case oneHanded
        /// A two-handed weapon, a shield, or a torch, which has one place of its own.
        case fixed
    }

    public let kind: Kind
    /// The hands its slot takes: both for `BothHands`, and for `EitherHand` the choice.
    public let slot: EquipSlotHandChoice
    /// The hands that hold it now.
    public var held: HandSlots = []
    public var copies: Int32 = 1

    public init(kind: Kind, slot: EquipSlotHandChoice) {
        self.kind = kind
        self.slot = slot
    }
}

nonisolated public enum HandUseRule {
    /// `filled` is every hand that holds a weapon, a shield, a torch, a spell, or a scroll.
    public static func action(
        _ press: HandPress, on candidate: HandCandidate, filled: HandSlots
    ) -> HandAction {
        guard case let .choice(open) = candidate.slot, candidate.kind != .fixed else {
            return toggle(candidate, press: press)
        }
        let first = defaultHand(of: candidate.kind, filled: filled)
        let usual = open.contains(first) ? first : open
        let asked = press.hand.flatMap { open.contains($0) ? $0 : nil }
        if candidate.kind == .spell {
            return spellAction(candidate.held, hand: asked ?? usual, press: press)
        }
        guard !candidate.held.isEmpty else { return .ready(asked ?? usual) }
        if press == .hotkey {
            return hotkeyAction(on: candidate, open: open)
        }
        guard let asked else { return .takeOff(candidate.held) }
        return candidate.held.contains(asked) ? .takeOff(asked) : .ready(asked)
    }

    /// A weapon starts in the right hand. A spell or a scroll starts in the left one, unless
    /// only the left one is filled.
    static func defaultHand(of kind: HandCandidate.Kind, filled: HandSlots) -> HandSlots {
        guard kind == .spell || kind == .scroll else { return .rightHand }
        return filled == .leftHand ? .rightHand : .leftHand
    }

    /// A thing with one place goes there, and every press but a spell's hotkey takes it off.
    private static func toggle(_ candidate: HandCandidate, press: HandPress) -> HandAction {
        guard candidate.held.isEmpty else {
            return candidate.kind == .spell && press == .hotkey
                ? .nothing : .takeOff(candidate.held)
        }
        return candidate.slot.hands.isEmpty ? .nothing : .ready(candidate.slot.hands)
    }

    private static func spellAction(
        _ held: HandSlots, hand: HandSlots, press: HandPress
    ) -> HandAction {
        guard press == .hotkey else {
            return held.contains(hand) ? .takeOff(hand) : .ready(hand)
        }
        if !held.contains(.leftHand) {
            return .ready(.leftHand)
        }
        return held.contains(.rightHand) ? .nothing : .ready(.rightHand)
    }

    /// Only a weapon with a second copy goes into the other hand too.
    private static func hotkeyAction(
        on candidate: HandCandidate, open: HandSlots
    ) -> HandAction {
        guard candidate.held != .bothHands else { return .nothing }
        let other = open.subtracting(candidate.held)
        guard candidate.kind == .oneHanded, candidate.copies > 1, !other.isEmpty else {
            return .takeOff(candidate.held)
        }
        return .ready(other)
    }
}
