// An enchanted weapon landing a hit: the value the combat runtimes hand out,
// the seam, and what applying it does. A contact enchantment applies through
// `SpellHitApplication`, resistances included. A blade pays charge at impact, a bow
// when the arrow leaves. The worn restriction is not checked.
// See docs/skyrim/magic/item-enchantments.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyPhysics
import simd

/// One enchanted weapon's hit, as the world seam receives it.
nonisolated public struct WeaponEnchantmentHit: Equatable, Sendable {
    /// The weapon's resolved enchantment, fixed when the swing or the shot
    /// started.
    public let profile: ItemEnchantmentProfile
    /// Who swung or shot. The charge comes off this owner's copy of the item.
    public let attacker: ReferenceKey
    /// Every actor the hit reached, the struck one first. A bystander gets only
    /// the entries whose area covers its distance from the contact point.
    public let targets: [SpellHitTarget]
    /// The charge was paid before the hit, as a bow does at launch.
    public var isPaid = false

    public init(
        profile: ItemEnchantmentProfile,
        attacker: ReferenceKey,
        targets: [SpellHitTarget]
    ) {
        self.profile = profile
        self.attacker = attacker
        self.targets = targets
    }

    /// A hit that reaches only the struck actor.
    init(profile: ItemEnchantmentProfile, attacker: ReferenceKey, target: ReferenceKey) {
        self.init(profile: profile, attacker: attacker, targets: [SpellHitTarget(key: target)])
    }

    /// A hit at the contact point `position`. `candidates` is read only when
    /// an entry has an area.
    public init(
        profile: ItemEnchantmentProfile,
        attacker: ReferenceKey,
        struck: ReferenceKey,
        at position: SIMD3<Float>,
        candidates: @autoclosure () -> [MeleeTarget],
        settings: MagicAreaSettings = .documentedDefaults
    ) {
        self.init(profile: profile, attacker: attacker, targets: SpellHitTargeting.targets(
            of: profile.entries,
            landing: (position, struck),
            candidates: candidates(),
            excluding: attacker,
            settings: settings
        ))
    }
}

/// What applying one enchanted hit did.
nonisolated public struct WeaponEnchantmentReport: Equatable, Sendable {
    /// The enchantment's display name, so a readout names it rather than a form.
    public let name: String
    /// The charge after the hit. Unchanged from before it when nothing fired.
    public let charge: EnchantmentCharge
    /// False when the weapon had nothing left to spend, which is the one reason
    /// a landed hit from an enchanted weapon applies nothing.
    public let didFire: Bool
    /// Effect entries handed to the effect runtime.
    public let entryCount: Int
    /// Timed and constant effects the runtime stored.
    public let storedCount: Int
    /// Every hostile entry's resistance adjustment, in application order.
    public let adjustments: [SpellMagnitudeAdjustment]

    /// One line for a readout: what fired, on what, and what is left.
    var describedLine: String {
        guard didFire else {
            return "\(name): out of charge (\(charge.describedLine))"
        }
        return "\(name): \(storedCount)/\(entryCount) effect(s) applied, \(charge.describedLine)"
    }

    public init(
        name: String,
        charge: EnchantmentCharge,
        didFire: Bool,
        entryCount: Int,
        storedCount: Int,
        adjustments: [SpellMagnitudeAdjustment]
    ) {
        self.name = name
        self.charge = charge
        self.didFire = didFire
        self.entryCount = entryCount
        self.storedCount = storedCount
        self.adjustments = adjustments
    }
}

/// The seam a combat runtime applies an enchanted hit through.
///
/// One method for melee and archery both, for the reason `SpellHitApplying` is one
/// for a projectile and a target-actor cast: the two differ in how they find the
/// actor and not at all in what happens once they have one.
@MainActor
public protocol WeaponEnchantmentApplying {
    /// Applies `hit`, spending the weapon's charge.
    ///
    /// - Returns: what it did, or nil when this session cannot apply enchantments
    ///   at all — every synthetic scene, which has no effect runtime.
    @discardableResult
    func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport?
    /// Takes one use of charge from `attacker`'s copy before the hit lands. False when it
    /// cannot pay; an attacker that holds no copy, such as a trap, pays nothing.
    func payWeaponEnchantment(_ profile: ItemEnchantmentProfile, by attacker: ReferenceKey) -> Bool
    /// Delivers one dose of the poison on the weapon, if it carries one.
    func applyWeaponPoison(_ hit: WeaponPoisonHit)
    /// Lands the attacker's running Enhance Weapon enchantments on the struck actor.
    /// Returns the effects stored.
    @discardableResult
    func applyWeaponEnhancement(attacker: ReferenceKey, target: ReferenceKey) -> Int
}

extension WeaponEnchantmentApplying {
    public func payWeaponEnchantment(
        _: ItemEnchantmentProfile, by _: ReferenceKey
    ) -> Bool {
        true
    }

    @discardableResult
    public func applyWeaponEnhancement(attacker _: ReferenceKey, target _: ReferenceKey) -> Int {
        0
    }
}
