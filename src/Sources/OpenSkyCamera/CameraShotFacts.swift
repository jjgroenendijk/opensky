// The facts `GetVATSValue` reads for one kill: the attack kind from the weapon. See
// docs/skyrim/formats/camera-records.md#condition-functions.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM

nonisolated public enum CameraShotFacts {
    /// xEdit's VATS action values.
    public static let meleeAction: UInt32 = 1
    public static let rangedAction: UInt32 = 4
    public static let magicAction: UInt32 = 3

    public static func resolution(
        weapon: Weapon?,
        target: (base: FormID?, distance: Float?)
    ) -> CameraConditionResolution {
        var facts = CameraConditionResolution()
        facts.isAvailable = true
        facts.weapon = weapon?.formID
        facts.weaponType = weapon?.animationType.map { UInt32($0.rawValue) }
        facts.action = isRanged(weapon) ? rangedAction : meleeAction
        facts.targetBase = target.base
        facts.targetDistance = target.distance
        if isRanged(weapon) {
            facts.projectileType = vatsProjectileType(.arrow)
        }
        return facts
    }

    /// `GetVATSValue` member 18: the bit number of the PROJ type.
    static func vatsProjectileType(_ kind: Projectile.Kind) -> UInt32 {
        switch kind {
        case .missile: 0
        case .lobber: 1
        case .beam: 2
        case .flame: 3
        case .cone: 4
        case .barrier: 5
        case .arrow: 6
        }
    }

    /// The facts of a cast spell's shot: a magic action, and the projectile type as
    /// the bit index of the PROJ type, so 0 missile, 2 beam, 6 arrow.
    public static func noteSpell(
        _ facts: inout CameraConditionResolution, projectile: Projectile.Kind?,
        delivery: MagicEffectDelivery, castingType: MagicEffectCastingType
    ) {
        facts.action = magicAction
        facts.projectileType = projectile.map(vatsProjectileType)
        facts.delivery = delivery.rawValue
        facts.castingType = castingType.rawValue
    }

    private static func isRanged(_ weapon: Weapon?) -> Bool {
        weapon?.animationType == .bow || weapon?.animationType == .crossbow
    }
}
