// Where an NPC's arrow, bolt, or staff shot starts. See docs/skyrim/formats/item-records.md, the
// paragraph on launch nodes.

public import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM

nonisolated public enum NPCLaunchNode {
    /// The node a bow or staff user launches from, in its own 3D.
    public static let weapon = "Weapon"
    /// The node a crossbow user launches from.
    public static let crossbow = "NPC R MagicNode [RMag]"
    /// The node of the weapon in the left hand.
    static let leftWeapon = "Shield"

    /// The node of the weapon a blow of `hand` strikes with.
    static func weapon(in hand: MeleeStrikeHand) -> String {
        hand == .left ? leftWeapon : weapon
    }

    /// The hand whose node gives the path of a bash: the right one, for a shield and a torch
    /// too, unless the race's attack data names the left
    /// (docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object).
    static func bashHand(of attack: RaceAttack.Properties?) -> MeleeStrikeHand {
        attack?.flags.contains(.leftHand) == true ? .left : .right
    }

    /// Without a node, a shot starts this far above the actor's position.
    public static let fallbackHeight: Float = 96

    public static func name(for hand: CombatHandType) -> String {
        hand == .crossbow ? crossbow : weapon
    }

    public static func origin(node: SIMD3<Float>?, feet: SIMD3<Float>) -> SIMD3<Float> {
        node ?? feet + SIMD3(0, 0, fallbackHeight)
    }
}
