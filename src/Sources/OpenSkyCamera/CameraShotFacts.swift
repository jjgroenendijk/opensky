// The facts the camera-path conditions read for one kill: the attack kind from
// the weapon, and which sides of the attacker have room for a camera. See
// docs/skyrim/formats/camera-records.md#condition-functions.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
import simd

nonisolated public enum CameraShotFacts {
    /// How far each side is probed. Paths ask for at most 256 units of room.
    public static let probeDistance: Float = 512
    /// Room a side needs before the target counts as visible from it. OpenSky's choice.
    public static let visibleClearance: Float = 150
    /// xEdit's VATS action values.
    public static let meleeAction: UInt32 = 1
    public static let rangedAction: UInt32 = 4
    public static let magicAction: UInt32 = 3

    /// `room` gets a world-space offset from the attacker's chest and returns
    /// how far a camera could move along it. `yaw` follows `FreeFlyCamera`.
    public static func resolution(
        weapon: Weapon?,
        target: (base: FormID?, distance: Float?),
        yaw: Float,
        room: (SIMD3<Float>) -> Float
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
        for side in CameraConditionResolution.Side.allCases {
            facts.freeDistance[side] = min(
                room(direction(of: side, yaw: yaw) * probeDistance),
                probeDistance
            )
        }
        facts
            .targetVisibleSides = Set(
                [.right, .left]
                    .filter { (facts.freeDistance[$0] ?? 0) >= visibleClearance }
            )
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

    public static func direction(
        of side: CameraConditionResolution.Side,
        yaw: Float
    ) -> SIMD3<Float> {
        let forward = SIMD3<Float>(cosf(yaw), sinf(yaw), 0)
        let right = SIMD3<Float>(sinf(yaw), -cosf(yaw), 0)
        return switch side {
        case .front: forward
        case .back: -forward
        case .right: right
        case .left: -right
        }
    }

    private static func isRanged(_ weapon: Weapon?) -> Bool {
        weapon?.animationType == .bow || weapon?.animationType == .crossbow
    }
}
