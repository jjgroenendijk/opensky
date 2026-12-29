// Whether a drawn melee attack will reach: where both fighters stand when the weapon strikes.
// See docs/skyrim/combat/attack-reach.md.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

/// What the check reads of an attack's first clip.
nonisolated public struct AttackClipReach: Equatable, Sendable {
    /// The time of the hit frame, in seconds at weapon speed 1.
    public var hitSeconds: Float
    /// The clip's root offsets at the hit frame and at its end.
    public var hitOffset: SIMD3<Float>
    public var endOffset: SIMD3<Float>
    /// The clip moves nobody: the attacker keeps the speed it has.
    public var hasNoTravel: Bool

    public init(
        hitSeconds: Float, hitOffset: SIMD3<Float> = .zero, endOffset: SIMD3<Float> = .zero,
        hasNoTravel: Bool = false
    ) {
        self.hitSeconds = hitSeconds
        self.hitOffset = hitOffset
        self.endOffset = endOffset
        self.hasNoTravel = hasNoTravel
    }
}

nonisolated struct AttackReachCheck: Equatable, Sendable {
    struct Body: Equatable, Sendable {
        var feet: SIMD3<Float>
        var velocity = SIMD3<Float>.zero
        var height: Float

        func ahead(_ seconds: Float) -> SIMD3<Float> {
            feet + velocity * seconds
        }
    }

    /// An attack that moves its attacker at most this far counts as one from the spot.
    static let standingTravel: Float = 32
    /// A clip that moves the root less than this leaves the attacker in its place.
    static let leastTravel: Float = 5
    /// The travel from which the free way it needs is this much shorter than the travel.
    static let longTravel: Float = 256
    static let longTravelSlack: Float = 128
    /// The share of the reach that counts for an attacker on the move.
    static let movingReachShare: Float = 0.9
    /// `fCombatAttackMovingStrikeAngleMult`.
    static let movingConeMultiplier: Float = 1.5

    var attacker: Body
    var target: Body
    /// The attacker's yaw, in radians, and its scale.
    var heading: Float
    var scale: Float = 1
    var reach: Float
    /// Both bodies' radii.
    var radii: Float
    var targetIsPlayer = false

    /// Where an attack takes both fighters.
    struct Strike: Equatable, Sendable {
        var seconds: Float
        /// How far the attacker moves up to the hit frame.
        var travel: Float
        /// Where the attacker strikes from, and where its clip ends.
        var place: SIMD3<Float>
        var end: SIMD3<Float>
        var targetPlace: SIMD3<Float>
        /// The free length an attack with a travel of its own needs. Nil needs none.
        var freeLength: Float?
    }

    /// The strike of an attack whose hit frame comes in time. Nil when the early test fails.
    func strike(of clip: AttackClipReach, weaponSpeed: Float) -> Strike? {
        guard clip.hitSeconds > 0, weaponSpeed > 0 else { return nil }
        let seconds = clip.hitSeconds / weaponSpeed
        let travel = clip.hasNoTravel ? simd_length(attacker.velocity) * seconds
            : simd_length(clip.hitOffset) * scale
        let targetMove = simd_length(target.velocity) * seconds
        guard distance(attacker.feet, target.feet) <= travel + reach + radii + targetMove
        else { return nil }
        var place = attacker.feet
        if clip.hasNoTravel {
            place = attacker.ahead(seconds)
        } else if travel > Self.leastTravel {
            place += turned(clip.hitOffset)
        }
        let standsForHalf = targetIsPlayer && !targetMovesAway
        return Strike(
            seconds: seconds, travel: travel, place: place,
            end: attacker.feet + turned(clip.endOffset),
            targetPlace: target.ahead(standsForHalf ? seconds / 2 : seconds),
            freeLength: clip.hasNoTravel || travel <= Self.standingTravel ? nil
                : Self.neededFreeLength(travel)
        )
    }

    /// Whether the weapon gets to the target from the strike's place, which a body or a wall
    /// may have moved back.
    func reaches(_ strike: Strike, with attack: RaceAttack.Properties) -> Bool {
        let moves = strike.travel > Self.standingTravel
        let limit = (moves ? Self.movingReachShare * reach : reach) + radii
        guard distance(strike.place, strike.targetPlace) <= limit else { return false }
        guard moves else { return true }
        let offset = strike.targetPlace - strike.place
        return NPCAttackPick.isInCone(
            attack, heading: heading,
            directionToTarget: offset.x == 0 && offset.y == 0 ? heading
                : atan2f(offset.y, offset.x),
            mult: Self.movingConeMultiplier
        )
    }

    static func neededFreeLength(_ travel: Float) -> Float {
        guard travel < longTravel else { return travel - longTravelSlack }
        return max(0, travel - standingTravel) / (longTravel - standingTravel) * longTravelSlack
    }

    private var targetMovesAway: Bool {
        simd_dot(
            SIMD2(target.velocity.x, target.velocity.y),
            SIMD2(target.feet.x - attacker.feet.x, target.feet.y - attacker.feet.y)
        ) > 0
    }

    private func distance(_ own: SIMD3<Float>, _ other: SIMD3<Float>) -> Float {
        CombatFlatDistance.between(
            own, height: attacker.height, and: other, height: target.height
        )
    }

    /// A clip's root offset, whose y is forward, in the world.
    private func turned(_ offset: SIMD3<Float>) -> SIMD3<Float> {
        let (sine, cosine) = (sinf(heading), cosf(heading))
        return SIMD3(
            offset.x * sine + offset.y * cosine, offset.y * sine - offset.x * cosine, offset.z
        ) * scale
    }
}

nonisolated enum CombatFlatDistance {
    /// The flat distance between two pairs of feet. Height counts once the middles of the
    /// bodies differ by half the height of the taller one.
    static func between(
        _ first: SIMD3<Float>, height: Float, and second: SIMD3<Float>, height other: Float
    ) -> Float {
        let offset = second - first
        let rise = offset.z + (other - height) / 2
        let counts = abs(rise) >= max(height, other) / 2
        return simd_length(SIMD3(offset.x, offset.y, counts ? rise : 0))
    }
}
