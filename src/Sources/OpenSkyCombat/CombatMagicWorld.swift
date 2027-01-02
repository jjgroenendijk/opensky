// What the combat loop asks of the world for the magic of its NPC fighters
// (docs/skyrim/combat/npc-casting.md).

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

@MainActor
public protocol CombatMagicWorld: CombatMagicCalls {
    /// Every magic item of `key`, rated against `target`.
    func facts(of key: ReferenceKey, against target: ReferenceKey) -> CombatMagicFacts
    /// Nil for an actor that cannot cast.
    func caster(of key: ReferenceKey) -> CombatCaster?
    /// `item` with what changes between two choices: whether it runs already, and whether its
    /// conditions pass.
    func refreshed(
        _ item: CombatMagicItem, of key: ReferenceKey, against target: ReferenceKey
    ) -> CombatMagicItem
    func isDark(for key: ReferenceKey) -> Bool
    func isInPlainBleedout(_ key: ReferenceKey) -> Bool
    func shoutAim(of key: ReferenceKey, with spell: ReferenceKey) -> CombatShoutAim
    /// Whether `key` holds a weapon that a disarm can take.
    func canBeDisarmed(_ key: ReferenceKey) -> Bool
    /// The longest range of the hostile spells, scrolls, and staffs that `key` holds. Nil
    /// without one.
    func heldRange(of key: ReferenceKey) -> Float?
    /// Whether a dangerous projectile flies at `key`.
    func hasShotOnItsWay(to key: ReferenceKey) -> Bool
    /// Where the shot of `line` meets its target, led by the flight time. The middle of the
    /// target for a spell that launches nothing.
    func aimPoint(of line: CombatFireLine) -> SIMD3<Float>
    /// Where the shot of `line` starts. The feet for a spell that launches nothing.
    func launchPoint(of line: CombatFireLine) -> SIMD3<Float>
}

/// The answers of a world where nothing changes between two choices.
extension CombatMagicWorld {
    public func refreshed(
        _ item: CombatMagicItem, of _: ReferenceKey, against _: ReferenceKey
    ) -> CombatMagicItem {
        item
    }

    public func isDark(for _: ReferenceKey) -> Bool {
        false
    }

    public func isInPlainBleedout(_: ReferenceKey) -> Bool {
        false
    }

    public func shoutAim(of _: ReferenceKey, with _: ReferenceKey) -> CombatShoutAim {
        CombatShoutAim()
    }

    public func canBeDisarmed(_: ReferenceKey) -> Bool {
        false
    }

    public func heldRange(of _: ReferenceKey) -> Float? {
        nil
    }

    public func hasShotOnItsWay(to _: ReferenceKey) -> Bool {
        false
    }

    public func aimPoint(of line: CombatFireLine) -> SIMD3<Float> {
        line.target.feet
    }

    public func launchPoint(of line: CombatFireLine) -> SIMD3<Float> {
        line.shooter.feet
    }
}

/// A world without magic.
struct NoCombatMagic: CombatMagicWorld {
    func facts(of _: ReferenceKey, against _: ReferenceKey) -> CombatMagicFacts {
        CombatMagicFacts()
    }

    func caster(of _: ReferenceKey) -> CombatCaster? {
        nil
    }

    func begin(in _: SpellHand, dual _: Bool, by _: ReferenceKey) -> Bool {
        false
    }

    func release(in _: SpellHand, by _: ReferenceKey) -> Bool {
        false
    }

    func stop(in _: SpellHand, by _: ReferenceKey, losesPayment _: Bool) {}

    func shout(_: ReferenceKey, by _: ReferenceKey) -> Bool {
        false
    }

    func drink(_: FormID, by _: ReferenceKey) -> Bool {
        false
    }
}

extension CombatLoopWorld {
    public var combatMagic: any CombatMagicWorld {
        NoCombatMagic()
    }
}
