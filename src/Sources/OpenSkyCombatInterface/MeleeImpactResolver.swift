import Foundation
import OpenSkyAudio
public import OpenSkyFormatsESM
import simd

/// What a resolved hit impact turns into. The melee counterpart of
/// `ResolvedFootstep`, and deliberately the same shape.
nonisolated public struct ResolvedMeleeImpact: Equatable, Sendable {
    /// The SNDR to play. Never null: a resolution with no sound is reported as
    /// nil instead.
    public let sound: FormID
    /// The IPCT, for its model and decal.
    public let impact: Impact?
    /// The actor struck, so a blood decal can find the ground under it.
    public var target: ReferenceKey?
    /// Who struck the blow or fired the projectile, for what a slow frame leaves out.
    public var attacker: ReferenceKey?
    /// The struck surface's normal; nil for an actor.
    public var surfaceNormal: SIMD3<Float>?
    /// A projectile's flight direction, which its decal projects along.
    public var direction: SIMD3<Float>?

    /// A projectile left the mark: its decal and sound then stop at a camera distance.
    public var isProjectileMark = false
    /// The projectile came from a weapon and carries no spell.
    public var isWeaponShot = false

    /// The effects are the blood of an actor, not a projectile's own mark: a weapon's shot
    /// never marks an actor by itself (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
    public var isBlood: Bool {
        target != nil && (!isProjectileMark || isWeaponShot)
    }

    /// The impact as the player's own normal hit plays it: the `IPCT` `NAM1` second sound
    /// in place of the main one, when it has one (docs/skyrim/formats/footstep.md#ipct).
    public func playedByThePlayer() -> ResolvedMeleeImpact {
        guard let secondary = impact?.secondarySound else { return self }
        var played = ResolvedMeleeImpact(sound: secondary, impact: impact)
        played.target = target
        played.attacker = attacker
        played.surfaceNormal = surfaceNormal
        played.direction = direction
        return played
    }

    public init(
        sound: FormID,
        impact: Impact? = nil,
        target: ReferenceKey? = nil,
        surfaceNormal: SIMD3<Float>? = nil
    ) {
        self.sound = sound
        self.impact = impact
        self.target = target
        self.surfaceNormal = surfaceNormal
    }
}
