// The pure parts of an explosion: damage falloff over the radius, the strength
// an image-space modifier plays at, and the copies a debris spawn makes. See
// docs/skyrim/formats/explosions.md, section "Runtime".

import Foundation
public import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import simd

nonisolated public enum ExplosionFalloff {
    /// Full damage at the center, falling as `1 - (d / R)^2` to zero at the edge. A zero
    /// radius reaches only the center point.
    public static func damage(_ base: Float, radius: Float, distance: Float) -> Float {
        guard base.isFinite, base > 0, distance.isFinite else { return 0 }
        guard radius.isFinite, radius > 0 else { return distance <= 0 ? base : 0 }
        return base * fraction(radius: radius, distance: distance)
    }

    /// The share of a blast that reaches `distance`: `1 - (d / R)^2`, 0 past the radius.
    public static func fraction(radius: Float, distance: Float) -> Float {
        guard radius.isFinite, radius > 0, distance.isFinite else { return distance <= 0 ? 1 : 0 }
        let share = max(distance, 0) / radius
        return share >= 1 ? 0 : 1 - share * share
    }

    /// Modifier strength for a viewer `distance` away: `1 - (d / r)^2`, 0 at the
    /// image-space radius. A zero radius plays at full strength, as for a spell hit.
    static func imageSpaceStrength(radius: Float, distance: Float) -> Float {
        guard radius.isFinite, radius > 0 else { return 1 }
        guard distance.isFinite else { return 0 }
        return fraction(radius: radius, distance: distance)
    }

    /// The swap power for a viewer `distance` away: `1 - (d / R)^2`, 0 past the
    /// blast radius and for a blast with no radius.
    static func swapPower(radius: Float, distance: Float) -> Float {
        guard radius.isFinite, radius > 0, distance.isFinite else { return 0 }
        return fraction(radius: radius, distance: distance)
    }
}

/// One debris spawn: the asked total, where it happens, the size factor, and the ground
/// height below it, or nil when nothing is below.
nonisolated struct DebrisSpawn {
    let total: Int
    let center: SIMD3<Float>
    let scale: Float
    let floor: Float?
}

nonisolated public enum DebrisSelection {
    /// Seconds a physics piece lives.
    static let physicsLifetime: Float = 90
    /// Seconds a physics piece fades out over at the end; an INI value, not in `Skyrim.esm`.
    static let physicsFade: Float = 1
    /// Seconds a particle piece lives, with no fade.
    static let particleLifetime: Float = 10
    /// A particle piece's size, times the spawn's size factor.
    static let particleScale: Float = 10
    /// Units per second squared, roughly 9.8 m/s² at 70 units per meter.
    public static let gravity: Float = 686

    /// How many copies of each model one spawn of `total` makes, in record order: n =
    /// percentage × total ÷ 100 rounded down, or one copy while the running sum is below
    /// the total when n is 0. An entry with percentage 0 or no path is dropped.
    static func counts(_ models: [Debris.Model], total: Int) -> [(
        model: Debris.Model,
        copies: Int
    )] {
        var sum = 0
        return models.compactMap { model in
            guard model.percentage > 0, !model.path.isEmpty else { return nil }
            let share = Int(model.percentage) * max(total, 0) / 100
            let copies = share >= 1 ? share : (sum < total ? 1 : 0)
            sum += copies
            return copies > 0 ? (model, copies) : nil
        }
    }

    /// The copies of one spawn, each facing a random direction. A physics piece is the
    /// spawn's scale big and falls to its floor; a particle piece is 10 × the scale with a
    /// random roll.
    static func spawn(
        _ models: [Debris.Model],
        _ spawn: DebrisSpawn,
        seed: UInt64
    ) -> [DebrisPiece] {
        var random = SplitMix64(seed: seed)
        let factor = spawn.scale.isFinite && spawn.scale > 0 ? spawn.scale : 1
        let center = spawn.center
        let floor = spawn.floor
        return counts(models, total: spawn.total).flatMap { entry in
            (0 ..< entry.copies).map { _ in
                let facing = facing(&random)
                let physics = entry.model.hasCollision
                let roll = simd_quatf(
                    angle: 2 * Float.pi * unit(&random), axis: facing.act(SIMD3(0, 1, 0))
                )
                return DebrisPiece(
                    path: entry.model.path,
                    position: center,
                    rotation: physics ? facing : roll * facing,
                    scale: physics ? factor : factor * particleScale,
                    isPhysics: physics,
                    floor: physics ? floor : nil,
                    lifetime: physics ? physicsLifetime : particleLifetime,
                    fadeSeconds: physics ? physicsFade : 0
                )
            }
        }
    }

    /// Moves every physics piece one step down under gravity until it reaches its floor, and
    /// drops the expired.
    public static func step(_ pieces: [DebrisPiece], seconds: Float) -> [DebrisPiece] {
        let dt = seconds.isFinite ? max(seconds, 0) : 0
        return pieces.compactMap { piece in
            var piece = piece
            piece.age += dt
            if piece.isPhysics, let floor = piece.floor, piece.position.z > floor {
                piece.velocity.z -= gravity * dt
                piece.position += piece.velocity * dt
                if piece.position.z <= floor {
                    piece.position.z = floor
                    piece.velocity = .zero
                }
            }
            return piece.isExpired ? nil : piece
        }
    }

    /// A rotation from the model's forward axis (+Y) to a random unit direction: three random
    /// numbers in -1...1, made unit length.
    private static func facing(_ random: inout SplitMix64) -> simd_quatf {
        var direction = SIMD3<Float>.zero
        while simd_length_squared(direction) < 1e-6 {
            direction = SIMD3(unit(&random), unit(&random), unit(&random)) * 2 - 1
        }
        return simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(direction))
    }

    private static func unit(_ random: inout SplitMix64) -> Float {
        Float(random.next() >> 40) / Float(1 << 24)
    }
}

/// Whether a blast reaches an actor: a clear line from just off its centre.
/// See docs/skyrim/combat/explosions.md#damage.
nonisolated public enum ExplosionSight {
    /// The line starts this far from the centre, along the blast's direction.
    static let startOffset: Float = 24
    /// A blast pointing almost straight down ignores a hit this close to the start.
    static let downwardSlack: Float = 3
    /// Below this z, a unit direction counts as almost straight down.
    static let downwardZ: Float = -0.95

    public static func start(center: SIMD3<Float>, direction: SIMD3<Float>?) -> SIMD3<Float> {
        guard let direction, simd_length_squared(direction) > 0 else { return center }
        return center + simd_normalize(direction) * startOffset
    }

    /// Whether the first hit along the line, `hitDistance` from the start, blocks it.
    public static func blocks(hitDistance: Float?, direction: SIMD3<Float>?) -> Bool {
        guard let hitDistance else { return false }
        let downward = direction.map {
            simd_length_squared($0) > 0 && simd_normalize($0).z < downwardZ
        } ?? false
        return !(downward && hitDistance < downwardSlack)
    }
}

nonisolated public enum ExplosionSkill {
    /// The damage factor of the shooter's skill: `1 + 0.5 x skill / 100` for the player,
    /// `1 + 2 x skill / 100` for an NPC, and 1 for a source with no skill.
    public static func scale(skill: Float?, isPlayer: Bool) -> Float {
        guard let skill, skill.isFinite else { return 1 }
        return 1 + (isPlayer ? 0.5 : 2) * max(skill, 0) / 100
    }
}
