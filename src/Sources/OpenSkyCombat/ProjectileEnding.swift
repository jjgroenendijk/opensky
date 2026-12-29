// How an impact ends a projectile.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import OpenSkyCombatInterface
import OpenSkyFormatsESM

nonisolated enum ProjectileEnding: Equatable, Sendable {
    case vanishes
    case bounces
    case sticks

    /// What an impact offers the rule.
    struct Contact: Equatable, Sendable {
        /// The result byte of the `IPCT` that plays: 1 destroy, 2 bounce, 3 impale, 4 stick;
        /// 0 or nil is the default.
        var result: UInt8?
        /// An arrow or a bolt; false for a spell's missile.
        var isArrow = true
        var isActor = false
        var material: FormID?
        var shield: ShieldStrike?
        /// The shield deflected the arrow.
        var isDeflected = false
    }

    /// The ending of `contact`. An impaled actor would need a body part cut off before.
    static func of(_ contact: Contact, arrows: ArrowSettings) -> Self {
        if contact.result == 1 { return .vanishes }
        if contact.isDeflected { return .bounces }
        if let shield = contact.shield {
            return byMaterial(shield.material, arrows: arrows)
        }
        switch contact.result {
        case 2: return .bounces
        case 3: return contact.isActor ? .vanishes : .sticks
        case 4: return .sticks
        default: return contact.isArrow ? byMaterial(contact.material, arrows: arrows) : .vanishes
        }
    }

    private static func byMaterial(_ material: FormID?, arrows: ArrowSettings) -> Self {
        guard let holding = arrows.holdingMaterials else { return .sticks }
        guard let material else { return .vanishes }
        return holding.contains(material) ? .sticks : .bounces
    }
}
