// How much health a landed arrow takes off. Base damage is the WEAP's plus the
// AMMO's, and a partial draw scales it by the draw power.
// Documented in docs/skyrim/combat/archery.md.

import Foundation
public import OpenSkyCombatInterface

nonisolated public enum ArcheryDamage: Sendable {
    /// The Archery skill assumed for a character with no skill table: 15, the starting
    /// value for a race with no Archery bonus (UESP "Skyrim:Archery"). Same reasoning as
    /// `MeleeDamage.defaultBlockSkill`.
    public static let defaultArcherySkill: Float = 15

    /// The lowest fraction a released shot can deal.
    public static let minimumDrawFraction: Float = 0.35
    /// The hold before the power starts to rise, at any speed.
    static let drawDelay: Float = 0.8
    /// The hold that gives full power at speed 1.
    static let fullDrawTime: Float = 1.6667

    /// The damage an arrow leaves the bow with (docs/skyrim/combat/archery.md#damage).
    /// `drawFraction` is 0...1, and 1 is a full draw. `skillMultiplier` is the shooter's
    /// Archery factor.
    public static func resolve(
        bowDamage: Float,
        arrowDamage: Float,
        tempering: Float = 0,
        weaponMult: Float = 1,
        drawFraction: Float = 1,
        skillMultiplier: Float = 1
    ) -> ArcheryDamageResult {
        let bow = clamp(bowDamage)
        let arrow = clamp(arrowDamage)
        let draw = min(max(clamp(drawFraction), 0), 1)
        let applied = ((bow + arrow) * clamp(weaponMult) + clamp(tempering))
            * clamp(skillMultiplier) * draw
        return ArcheryDamageResult(
            bowDamage: bow,
            arrowDamage: arrow,
            drawFraction: draw,
            applied: applied.isFinite ? max(0, applied) : 0
        )
    }

    /// The draw power after `heldSeconds`. `speed` is WEAP DNAM speed times any multiplier;
    /// a non-positive or non-finite one becomes 1.
    public static func drawFraction(heldSeconds: Float, speed: Float) -> Float {
        let scale = speed.isFinite && speed > 0 ? speed : 1
        let elapsed = (heldSeconds.isFinite ? heldSeconds : 0) - drawDelay
        guard elapsed > 0 else { return minimumDrawFraction }
        let share = elapsed * scale / (fullDrawTime - drawDelay)
        return min(1, minimumDrawFraction + (1 - minimumDrawFraction) * share)
    }

    private static func clamp(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}
