import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
public import simd

/// The `HAZD` numbers a hazard runs on, with its spell already resolved.
nonisolated public struct HazardSpec: Equatable, Sendable {
    /// A target interval at or below zero hits this often, so a bad record cannot
    /// hit every frame. OpenSky's value.
    public static let minimumInterval: Float = 0.1

    public let hazard: ReferenceKey
    public let name: String
    /// The `SPEL` it applies, or nil when the record names none.
    public let spell: ReferenceKey?
    /// World units: the `HAZD` feet x `unitsPerFoot`.
    public private(set) var radius: Float
    /// Seconds a spawned hazard lasts. At or below zero it lasts until removed.
    public private(set) var lifetime: Float
    public let targetInterval: Float
    /// How many spawned copies may exist at once. Zero means no limit.
    public let limit: UInt32
    public let affectsPlayerOnly: Bool
    /// `HAZD` flag 0x10: a placed hazard moves down to the ground when it first loads.
    public var dropsToGround = false
    /// `HAZD` flag 0x04: the model turns to the surface the hazard was made on.
    public var alignsToSurface = false
    /// `HAZD` flags 0x08 and 0x02: a launch passes its spell's area and duration.
    public var inheritsRadius = false
    public var inheritsDuration = false

    /// The game's hazard radius unit: one foot.
    public static let unitsPerFoot: Float = 22

    public init(
        hazard: ReferenceKey,
        name: String,
        spell: ReferenceKey?,
        radius: Float,
        lifetime: Float,
        targetInterval: Float,
        limit: UInt32 = 0,
        affectsPlayerOnly: Bool = false
    ) {
        self.hazard = hazard
        self.name = name
        self.spell = spell
        self.radius = radius.isFinite ? max(0, radius) : 0
        self.lifetime = lifetime.isFinite ? lifetime : 0
        self.targetInterval = targetInterval.isFinite
            ? max(targetInterval, Self.minimumInterval) : Self.minimumInterval
        self.limit = limit
        self.affectsPlayerOnly = affectsPlayerOnly
    }

    /// The spec a launch places: its area and duration win when the flags ask for them and
    /// they are above 0. See docs/skyrim/formats/hazards.md.
    public func launched(_ launch: HazardLaunch) -> HazardSpec {
        var spec = self
        if inheritsRadius, launch.area > 0, launch.area.isFinite {
            spec.radius = launch.area * Self.unitsPerFoot
        }
        if inheritsDuration, launch.duration > 0, launch.duration.isFinite {
            spec.lifetime = launch.duration
        }
        return spec
    }
}

/// The running magic effect that made a hazard. When it ends early, the hazard ends too.
nonisolated public struct HazardMaker: Hashable, Sendable {
    /// The actor the effect runs on.
    public let actor: ReferenceKey
    public let effect: ReferenceKey
    /// The effect's number on the actor; zero for a trail that landings renew.
    public let sequence: UInt64

    public init(actor: ReferenceKey, effect: ReferenceKey, sequence: UInt64 = 0) {
        self.actor = actor
        self.effect = effect
        self.sequence = sequence
    }
}

/// What a launch passes to the hazard it places.
nonisolated public struct HazardLaunch: Equatable, Sendable {
    /// Who made the hazard. Only the player's hazards count toward the `HAZD` limit.
    public var creator: ReferenceKey?
    /// The largest area of the spell's effects, feet.
    public var area: Float
    /// The longest duration of the spell's effects, seconds.
    public var duration: Float
    /// A projectile's impact: a copy too near another of the same creator is not made.
    public var fromProjectile = false
    /// A concentration spell's impact: hazards are made at most every minimum interval.
    public var isConcentration = false
    /// The surface a projectile struck.
    public var surface: HazardSurface?
    /// Above or below 0, it replaces the magnitude of each effect of the hazard's spell.
    public var magnitude: Float = 0
    public var maker: HazardMaker?

    public init(creator: ReferenceKey?, area: Float, duration: Float) {
        self.creator = creator
        self.area = area
        self.duration = duration
    }

    /// The spell's largest area and longest duration, conditions not checked.
    public init(payload: SpellPayload) {
        self.init(
            creator: payload.caster,
            area: Float(payload.entries.map(\.area).max() ?? 0),
            duration: Float(payload.entries.map(\.duration).max() ?? 0)
        )
        isConcentration = payload.isConcentration
    }
}

/// One hazard in the world.
nonisolated public struct ActiveHazard: Equatable, Sendable {
    public let id: ReferenceKey
    public let spec: HazardSpec
    public let position: SIMD3<Float>
    public let source: HazardSource
    /// Who made it; nil for a placed hazard.
    public var creator: ReferenceKey?
    /// Whether a spell launched it, so it hurts only actors hostile to its creator.
    public var isLaunched = false
    /// A placed hazard's `XSCL`, which sizes its model only.
    public var scale: Float = 1
    /// The turn of the model: a placed hazard's reference, or the surface it was made on.
    public var rotation = matrix_identity_float3x3
    /// Not 0, it replaces the magnitude of each effect of the spell.
    public var magnitude: Float = 0
    public var maker: HazardMaker?
    /// The cell a spawned hazard stands in, whose detach ends it.
    public var cell: CellSceneLocation?
    public package(set) var age: Float = 0
    /// Steps on which this hazard hit at least one actor.
    public package(set) var tickCount = 0
    /// Seconds since the last test, or since the hazard began.
    public package(set) var intervalClock: Float = 0

    /// Only a spawned hazard expires: a placed one lives while its cell is resident
    /// and its enable state allows. OpenSky's reading of the lifetime field.
    public var remainingLifetime: Float? {
        guard source == .spawned, spec.lifetime > 0 else { return nil }
        return max(0, spec.lifetime - age)
    }

    public init(
        id: ReferenceKey,
        spec: HazardSpec,
        position: SIMD3<Float>,
        source: HazardSource
    ) {
        self.id = id
        self.spec = spec
        self.position = position
        self.source = source
    }

    /// Where the model stands.
    public var transform: simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4(rotation.columns.0 * scale, 0), SIMD4(rotation.columns.1 * scale, 0),
            SIMD4(rotation.columns.2 * scale, 0), SIMD4(position, 1)
        ))
    }
}

/// Where a hazard came from: a `PHZD` of a resident cell, or a runtime spawn.
nonisolated public enum HazardSource: Hashable, Sendable {
    case placed(CellSceneLocation)
    case spawned
}
