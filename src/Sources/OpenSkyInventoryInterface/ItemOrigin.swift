// Who owns one copy of an item, which reference it came from, and what an item native of a
// script names. See docs/skyrim/items/inventory-state.md#script-item-natives.

public import OpenSkyFormatsESM

/// The owner data of one copy: an `NPC_` or a `FACT`, and the `COED` middle word. For a
/// faction the word is the required rank, for an actor a `GLOB`.
nonisolated public struct ItemOwner: Hashable, Sendable {
    /// The player's `NPC_` record and its reference.
    private static let playerForms: Set<FormID> = [FormID(0x7), FormID(0x14)]

    /// Set on a placed item whose record has an owner that a pick-up took off.
    public static let nobody = ItemOwner(form: FormID(0), data: 0)

    public let form: FormID
    public let data: UInt32

    public init(form: FormID, data: UInt32) {
        self.form = form
        self.data = data
    }

    /// An `XOWN` with its `XRNK`.
    public init(form: FormID, rank: Int32?) {
        self.init(form: form, data: UInt32(bitPattern: rank ?? -1))
    }

    /// The rank a faction owner asks for; nil when the data holds -1.
    public var rank: Int32? {
        let rank = Int32(bitPattern: data)
        return rank == -1 ? nil : rank
    }

    public var isPlayer: Bool {
        Self.playerForms.contains(form)
    }
}

/// The reference a stack was before it went into an inventory. The first copy holds it.
nonisolated public struct ItemReference: Hashable, Sendable {
    public let key: ReferenceKey
    /// How many items the reference stood for.
    public let count: Int32

    public init(key: ReferenceKey, count: Int32) {
        self.key = key
        self.count = count
    }
}

/// What the first argument of `AddItem` or `RemoveItem` names.
nonisolated public enum ScriptItemSource: Equatable, Sendable {
    /// A base form or a leveled item.
    case form(FormID)
    /// The forms of a form list, references and forms made in play left out.
    case list([FormID])
    /// A placed reference, or one that a pick-up put into an inventory.
    case reference(ReferenceKey)
}
