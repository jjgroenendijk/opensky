// The world archetypes that hold something while their spell is held: a Telekinesis or
// Grab Actor hold, and a Guide trail. Pure rules over values.
// Quotes are from the Creation Kit wiki's Magic Effect page
// (<https://ck.uesp.net/wiki/Magic_Effect>). See docs/skyrim/magic/archetypes.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// One running hold. It begins and ends with the effect that keeps it.
nonisolated struct MagicHold: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case telekinesis
        case grabActor
        case guide
    }

    let kind: Kind
    /// Who cast it. A hold sits in front of it.
    let caster: ReferenceKey
    /// The MGEF, whose conditions or hazard the hold reads.
    let effect: ReferenceKey
    /// The actor that carries the effect, and the effect's number there.
    let carrier: ActorValueHolder
    let sequence: UInt64
    var isDual = false
    /// The held bodies, or the grabbed actor.
    var held: [MagicHeldObject] = []
    /// How far Telekinesis has pulled its objects in.
    var pull: TelekinesisPull?
    /// The grabbed actor stays on its feet, so nothing pulls it.
    var isUpright = false
    /// The held thing is gone or stuck, so its effect ends without a throw.
    var isLost = false

    init(kind: Kind, caster: ReferenceKey, action: MagicWorldAction) {
        self.kind = kind
        self.caster = caster
        effect = action.effect
        carrier = action.target
        sequence = action.sequence
        isDual = action.isDual
    }

    func isKept(by action: MagicWorldAction) -> Bool {
        sequence == action.sequence && carrier.key == action.target.key
    }
}

/// How Telekinesis pulls an object in and then charges its throw. See
/// docs/skyrim/physics/grab.md#the-end-of-a-magic-hold.
nonisolated struct TelekinesisPull: Equatable, Sendable {
    /// Units a second, and units a second each second.
    static let startSpeed: Float = 50
    static let acceleration: Float = 400
    static let greatestSpeed: Float = 1000
    /// The hold point lies this much further along the aim than `distance`.
    static let pointOffset: Float = 30
    static let chargePerSecond: Float = 10
    static let greatestCharge: Float = 30
    static let throwSpeed: Float = 1000
    static let dualThrowFactor: Float = 2

    /// From the eye along the aim. Only a wall takes it below `least`, for one frame.
    private(set) var distance: Float
    private(set) var speed = Self.startSpeed
    private(set) var charge: Float = 0
    private(set) var isComplete = false
    /// `fMagicTelekinesisDistanceMin`.
    let least: Float

    init(objectDistance: Float, least: Float) {
        self.least = least
        distance = objectDistance
    }

    var pointDistance: Float {
        distance + Self.pointOffset
    }

    mutating func advance(by seconds: Float) {
        if isComplete {
            charge = min(charge + Self.chargePerSecond * seconds, Self.greatestCharge)
        } else {
            speed = min(speed + Self.acceleration * seconds, Self.greatestSpeed)
            distance -= speed * seconds
        }
        guard distance < least else { return }
        distance = least
        isComplete = true
    }

    /// Something stands in the way: the object stays that near from now on.
    mutating func shorten(to hit: Float) {
        distance = max(0, min(distance, hit))
    }

    func throwSpeed(isDual: Bool) -> Float {
        (Self.throwSpeed + charge) * (isDual ? Self.dualThrowFactor : 1)
    }
}

/// The spring of a magic hold. See docs/skyrim/physics/grab.md#magic-holds.
nonisolated enum MagicHoldSpring {
    static let object = spring(damping: 0.5, elasticity: 0.075, objectDamping: 0.95)
    /// An actor, and an object whose model has the "complex" bit.
    static let actor = spring(damping: 0.9, elasticity: 0.1, objectDamping: 0.7)

    static func spring(for body: MagicHeldBody) -> GrabHold {
        body.isComplex ? actor : object
    }

    private static func spring(
        damping: Float, elasticity: Float, objectDamping: Float
    ) -> GrabHold {
        var settings = GrabSettings()
        settings.maxForce = 1000
        settings.damping = damping
        settings.elasticity = elasticity
        settings.objectDamping = objectDamping
        // Only a heavy contact breaks a magic hold.
        settings.breakDistance = .infinity
        return GrabHold(
            strength: GrabStrength(force: 1, elasticity: 1), grabDistance: 0, playerRadius: 0,
            settings: settings
        )
    }
}

/// One point of a Guide trail.
nonisolated struct MagicTrailPoint: Equatable, Sendable {
    let position: SIMD3<Float>
    /// The way of the path there, unit length.
    let direction: SIMD3<Float>
}

nonisolated public enum MagicHoldCore {
    /// The most objects a dual Telekinesis holds.
    static let dualObjects = 4
    /// How far along the aim Grab Actor reaches.
    static let grabActorReach: Float = 750

    /// Points along `path` every `spacing` units, at most `limit` of them, starting
    /// one spacing from its first point.
    static func trail(along path: [SIMD3<Float>], spacing: Float, limit: Int)
        -> [MagicTrailPoint]
    {
        guard spacing > 0, limit > 0, path.count > 1 else { return [] }
        var points: [MagicTrailPoint] = []
        var carried: Float = spacing
        for (from, to) in zip(path, path.dropFirst()) {
            let length = simd_distance(from, to)
            guard length > 0 else { continue }
            var along = carried
            while along <= length {
                points.append(MagicTrailPoint(
                    position: from + (to - from) * (along / length),
                    direction: (to - from) / length
                ))
                if points.count == limit {
                    return points
                }
                along += spacing
            }
            carried = along - length
        }
        return points
    }
}
