// Fakes of the spellbook seams: the known spells per holder in a set, every cast recorded.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

@MainActor
public final class FakeSpellbookAccess: SpellbookAccess {
    public var spells = SpellStore(plugins: [])
    public var known: [ReferenceKey: Set<ReferenceKey>] = [:]

    public init() {}

    public func state(of holder: ActorValueHolder) -> SpellbookState {
        SpellbookState(known: (known[holder.key] ?? []).sorted())
    }

    public func record(_ spell: ReferenceKey) -> ResolvedSpell? {
        spells.spell(key: spell)
    }

    public func learn(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        known[holder.key, default: []].insert(spell).inserted
    }

    public func forget(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        known[holder.key]?.remove(spell) != nil
    }

    public func equip(
        _ spell: ReferenceKey,
        in _: SpellHand,
        on _: ActorValueHolder,
        inventory _: InventoryHolder?
    ) throws -> SpellEquipChange {
        throw SpellbookError.unknownSpell(spell: spell)
    }

    public func goesToVoice(_: ResolvedSpell) -> Bool {
        false
    }

    public func takesBothHands(_: ResolvedSpell) -> Bool {
        false
    }

    public func unequip(_: SpellHand, on _: ActorValueHolder) -> ReferenceKey? {
        nil
    }
}

@MainActor
public final class FakeSpellCaster: SpellCasting {
    public let spellbook = FakeSpellbookAccess()

    public var spellbookAccess: any SpellbookAccess {
        spellbook
    }

    public init() {}

    public func apply(_: ResolvedSpell, caster _: ActorValueHolder) -> Int {
        0
    }

    public private(set) var interrupted: [ReferenceKey] = []

    public func interruptCasts(on caster: ActorValueHolder) -> Int {
        interrupted.append(caster.key)
        return 0
    }

    public func interruptCasts(of _: ReferenceKey, on caster: ActorValueHolder) {
        interrupted.append(caster.key)
    }
}

/// Records the casts scripts order and answers each with `refusal`.
@MainActor
public final class FakeScriptedCasts: ScriptedSpellCasting {
    public var refusal: ScriptedCastRefusal?
    public private(set) var casts: [ScriptedSpellCast] = []
    public private(set) var interrupted: [ReferenceKey] = []
    public var channels: [ScriptedChannel] = []

    public init() {}

    public func cast(_ cast: ScriptedSpellCast) -> ScriptedCastRefusal? {
        casts.append(cast)
        return refusal
    }

    public func interrupt(_ source: ReferenceKey) -> Bool {
        interrupted.append(source)
        return true
    }
}
