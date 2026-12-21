// Which spells a rider on a flying mount casts (docs/skyrim/world/dragon-riding.md).

public import OpenSkyFormatsESM
import OpenSkyGameData

/// The load order's `FMYS` and `FMNS` form lists, flattened.
nonisolated public struct FlyingMountSpellLists: Equatable, Sendable {
    public var allowed: Set<ResolvedFormID>
    public var refused: Set<ResolvedFormID>

    public init(allowed: Set<ResolvedFormID> = [], refused: Set<ResolvedFormID> = []) {
        self.allowed = allowed
        self.refused = refused
    }
}

nonisolated enum FlyingMountSpellRules {
    /// The allowed list wins, then the refused list; past both, only an aimed spell, power,
    /// or shout passes, and every other type is allowed.
    static func allows(
        _ ids: [ResolvedFormID], type: SpellType, delivery: MagicEffectDelivery,
        lists: FlyingMountSpellLists
    ) -> Bool {
        if ids.contains(where: lists.allowed.contains) {
            return true
        }
        if ids.contains(where: lists.refused.contains) {
            return false
        }
        switch type {
        case .spell, .power, .lesserPower, .voice:
            return delivery == .aimed
        default:
            return true
        }
    }

    static func allows(_ spell: ResolvedSpell, lists: FlyingMountSpellLists) -> Bool {
        allows(
            [spell.id], type: spell.spellType, delivery: spell.data?.delivery ?? .selfTarget,
            lists: lists
        )
    }

    static func allows(_ shout: ResolvedShout, lists: FlyingMountSpellLists) -> Bool {
        let spell = shout.words.lazy.compactMap(\.spell).first
        return allows(
            [shout.id] + (spell.map { [$0.id] } ?? []), type: .voice,
            delivery: spell?.data?.delivery ?? .selfTarget, lists: lists
        )
    }
}
