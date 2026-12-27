// Engine-facing particle-system values, decoupled from disk layout: capacity,
// emitter shapes, modifiers with key parameters, and the resolved shader and
// alpha blocks. See docs/skyrim/formats/nif-particles.md.

import Foundation
public import OpenSkyFormatsCore
public import simd

/// One particle system collected from the scene graph, in model space.
nonisolated public struct ParticleSystemDefinition: Equatable, Sendable {
    /// NiObjectNET name; nil when unnamed or the string index is junk.
    public let name: String?
    /// Accumulated parent transform times the system's own local transform.
    public internal(set) var worldTransform: float4x4
    /// nif.xml World Space: true = particles birth into world space, false =
    /// object space. Governs how playback treats worldTransform.
    public let worldSpace: Bool
    /// NiPSysData "BS Max Vertices" — max simultaneous particles (capacity).
    /// 0 when the data block ref is absent.
    public let maxParticles: Int
    public internal(set) var emitters: [ParticleEmitter]
    public let modifiers: [ParticleModifier]
    /// Each atlas frame as u, v, width, height in texture space; empty when unused.
    public let subtextureOffsets: [SIMD4<Float>]
    /// BSShaderProperty block index; -1 = none. Kept raw so callers can spot
    /// systems whose shader is not a BSEffectShaderProperty.
    public let shaderPropertyRef: Int32
    /// Camera distances of the alpha fade: far end, far start, near start, near end.
    public var cameraFade = SIMD4<Float>.zero
    /// `Has Rotation Angles` of the particle data; without it the squares do not turn.
    public var hasRotationAngles = true
    /// NiAlphaProperty block index; -1 = none.
    public let alphaPropertyRef: Int32
    /// Resolved shader material when `shaderPropertyRef` points at a
    /// BSEffectShaderProperty; nil for none or other shader types
    /// (BSLightingShaderProperty on a particle shape is legitimate content).
    public let effectShader: NIFEffectShaderProperty?
    /// Resolved blend/test state when `alphaPropertyRef` points at a
    /// NiAlphaProperty.
    public let alphaProperty: NIFAlphaProperty?
    /// The system's `NiPSysEmitterCtlr` blocks; empty when none drives it.
    public let emitterControllers: [ParticleEmitterController]
    /// The controllers that animate one emitter or modifier parameter.
    public let modifierControllers: [ParticleModifierController]
    /// The system's `NiVisController` track; nil when it is always shown.
    public let visibility: ParticleVisibilityTrack?
    /// An `NiPSysUpdateCtlr` is on the system. Without one the game does not step it.
    public let updatesSimulation: Bool
    /// The names of the nodes above the system, lowercased, nearest first. A node a
    /// controller or graph moves carries the emitter with it.
    public var ancestorNodes: [String] = []
    /// The node whose children are the meshes an `NiMeshParticleSystem` draws, or -1.
    public var meshPool: Int32 = -1
    /// A `BSStripParticleSystem`: each particle draws the trail it leaves.
    public var isStrip = false
    /// `BSStripPSysData` max point count, also a trail point's life in 1/60 s.
    public var trailPointCount = 0
    /// The bolt of a lightning controller; such a definition has no emitters.
    public var lightning: ParticleLightning?
    /// The controllers as each named sequence feeds them, by lowercased sequence name; an
    /// effect graph switches to one when it plays that sequence.
    public var sequenceControllers: [String: ParticleControllerSet] = [:]
    /// The keys each sequence has for the system's own shader; every slot is 0.
    public var sequenceTracks: [SequenceMaterialTrack] = []

    /// Every node whose movement changes where the system is, gives births, or pushes.
    public var followedNodes: [String] {
        ancestorNodes + emitters.flatMap { emitter in
            guard case let .mesh(source) = emitter.shape else { return emitter.objectNodes }
            return source.parts.flatMap(\.objectNodes)
        } + modifiers.flatMap { modifier in
            guard case let .colliders(colliders) = modifier.kind
            else { return modifier.objectNodes }
            return colliders.flatMap(\.objectNodes)
        }
    }

    /// The controllers the default sequence feeds.
    public var defaultControllers: ParticleControllerSet {
        ParticleControllerSet(
            emitters: emitterControllers, modifiers: modifierControllers,
            visibility: visibility, updatesSimulation: updatesSimulation
        )
    }

    /// The effect shading with the blend modes of the alpha property.
    public var shading: EffectShading? {
        effectShader.map { alphaProperty?.blending($0.shading) ?? $0.shading }
    }

    public init(
        name: String?,
        worldTransform: float4x4,
        worldSpace: Bool,
        maxParticles: Int,
        emitters: [ParticleEmitter],
        modifiers: [ParticleModifier],
        subtextureOffsets: [SIMD4<Float>],
        shaderPropertyRef: Int32,
        alphaPropertyRef: Int32,
        effectShader: NIFEffectShaderProperty?,
        alphaProperty: NIFAlphaProperty?,
        emitterControllers: [ParticleEmitterController] = [],
        controllers: ParticleControllerSet = ParticleControllerSet()
    ) {
        self.name = name
        self.worldTransform = worldTransform
        self.worldSpace = worldSpace
        self.maxParticles = maxParticles
        self.emitters = emitters
        self.modifiers = modifiers
        self.subtextureOffsets = subtextureOffsets
        self.shaderPropertyRef = shaderPropertyRef
        self.alphaPropertyRef = alphaPropertyRef
        self.effectShader = effectShader
        self.alphaProperty = alphaProperty
        self.emitterControllers = emitterControllers + controllers.emitters
        modifierControllers = controllers.modifiers
        visibility = controllers.visibility
        updatesSimulation = controllers.updatesSimulation
    }
}

/// A NiPSysEmitter leaf: shared birth parameters plus the emission volume.
nonisolated public struct ParticleEmitter: Equatable, Sendable {
    public let name: String?
    /// nif.xml NiPSysModifierOrder — position in the modifier chain.
    public let order: UInt32
    public internal(set) var active: Bool
    public internal(set) var speed: Float
    public let speedVariation: Float
    public internal(set) var declination: Float
    public let declinationVariation: Float
    public internal(set) var planarAngle: Float
    public let planarAngleVariation: Float
    /// RGBA birth color in [0, 1].
    public let initialColor: SIMD4<Float>
    public internal(set) var initialRadius: Float
    public let radiusVariation: Float
    public internal(set) var lifeSpan: Float
    public let lifeSpanVariation: Float
    public internal(set) var shape: Shape
    /// The emitter object's transform in the system's space: it places a volume emitter's
    /// births and turns their direction.
    public internal(set) var objectTransform = matrix_identity_float4x4
    /// A volume emitter's object block; -1 = none.
    var objectRef: Int32 = -1
    /// The emitter object and the nodes above it, lowercased, nearest first.
    public internal(set) var objectNodes: [String] = []

    public init(
        name: String?,
        order: UInt32,
        active: Bool,
        speed: Float,
        speedVariation: Float,
        declination: Float,
        declinationVariation: Float,
        planarAngle: Float,
        planarAngleVariation: Float,
        initialColor: SIMD4<Float>,
        initialRadius: Float,
        radiusVariation: Float,
        lifeSpan: Float,
        lifeSpanVariation: Float,
        shape: Shape
    ) {
        self.name = name
        self.order = order
        self.active = active
        self.speed = speed
        self.speedVariation = speedVariation
        self.declination = declination
        self.declinationVariation = declinationVariation
        self.planarAngle = planarAngle
        self.planarAngleVariation = planarAngleVariation
        self.initialColor = initialColor
        self.initialRadius = initialRadius
        self.radiusVariation = radiusVariation
        self.lifeSpan = lifeSpan
        self.lifeSpanVariation = lifeSpanVariation
        self.shape = shape
    }

    /// Emission volume + its type-specific parameters.
    public enum Shape: Equatable, Sendable {
        case box(width: Float, height: Float, depth: Float)
        case cylinder(radius: Float, height: Float)
        case sphere(radius: Float)
        /// Births on the surface of other shapes in the file.
        case mesh(MeshEmitterSource)
        /// Births on the lines from source nodes to their parents.
        case array(ParticleArraySource)
    }
}

/// `NiPSysMeshEmitter`: where on the emitter meshes a particle is born, and which
/// way it starts.
nonisolated public struct MeshEmitterSource: Equatable, Sendable {
    /// nif.xml `VelocityType`.
    public enum Velocity: UInt32, Equatable, Sendable {
        case normals = 0
        case random = 1
        case direction = 2
    }

    /// nif.xml `EmitFrom`.
    public enum EmitFrom: UInt32, Equatable, Sendable {
        case vertices = 0
        case faceCenter = 1
        case edgeCenter = 2
        case faceSurface = 3
        case edgeSurface = 4
    }

    let meshRefs: [Int32]
    public let velocity: Velocity
    public let emitFrom: EmitFrom
    public let emissionAxis: SIMD3<Float>
    public var parts: [Part]

    /// One emitter shape at rest, in the particle system's own space.
    public struct Part: Equatable, Sendable {
        /// The shape and the nodes above it, lowercased, nearest first.
        public var objectNodes: [String] = []
        /// Turns the emission axis into the system's space.
        public var transform = matrix_identity_float4x4
        public var positions: [SIMD3<Float>] = []
        /// One per position, or empty when the shape stores none.
        public var normals: [SIMD3<Float>] = []
        /// Indices into `positions`.
        public var triangles: [SIMD3<UInt32>] = []
    }

    init(
        meshRefs: [Int32],
        velocity: Velocity,
        emitFrom: EmitFrom,
        emissionAxis: SIMD3<Float>,
        parts: [Part] = []
    ) {
        self.meshRefs = meshRefs
        self.velocity = velocity
        self.emitFrom = emitFrom
        self.emissionAxis = emissionAxis
        self.parts = parts
    }
}

/// A non-emitter NiPSysModifier leaf: shared identity plus the concrete kind.
nonisolated public struct ParticleModifier: Equatable, Sendable {
    public let name: String?
    public let order: UInt32
    public let active: Bool
    public let kind: Kind
    /// The object a bomb, gravity, or drag modifier stands at and the nodes above it,
    /// lowercased, nearest first.
    public var objectNodes: [String] = []

    public init(name: String?, order: UInt32, active: Bool, kind: Kind) {
        self.name = name
        self.order = order
        self.active = active
        self.kind = kind
    }

    /// Concrete modifier type. Unknown/unsupported types are carried by name
    /// so the caller can note + skip them without the decode throwing.
    public enum Kind: Equatable, Sendable {
        /// The spawn a dying particle triggers; nil when death spawns nothing.
        case ageDeath(spawn: ParticleSpawn?)
        case spawn(ParticleSpawn)
        case gravity(ParticleGravity)
        case rotation(ParticleRotation)
        case position
        /// Frames between bound updates; the bound is not used for culling.
        case boundUpdate(skip: UInt16)
        case drag(ParticleDrag)
        case simpleColour(ParticleColourRamp)
        case scale(scales: [Float])
        case wind(strength: Float)
        case inheritVelocity(ParticleInheritVelocity)
        case subTex(ParticleSubTexture)
        case lod(beginDistance: Float, endDistance: Float, endEmitScale: Float, endSize: Float)
        case bomb(ParticleBomb)
        /// The colliders of an `NiPSysColliderManager`, in chain order.
        case colliders([ParticleCollider])
        case recycleBound(ParticleRecycleBound)
        /// Seconds between the points a strip particle adds to its trail.
        case stripUpdate(interval: Float)
        /// The shapes a mesh particle system draws for each particle.
        case meshUpdate(meshRefs: [Int32])
        /// Any modifier type this decoder does not model.
        case unsupported(typeName: String)
    }
}

/// `BSPSysSimpleColorModifier`: three colours over a particle's life, plus an alpha
/// fade in and out. Layout and meaning: docs/skyrim/formats/nif-particles.md.
nonisolated public struct ParticleColourRamp: Equatable, Sendable {
    public let fadeIn: Float
    public let fadeOut: Float
    public let colour1End: Float
    public let colour2Start: Float
    public let colour2End: Float
    public let colour3Start: Float
    public let colours: [SIMD4<Float>]

    init(fades: SIMD2<Float>, stops: SIMD4<Float>, colours: [SIMD4<Float>]) {
        fadeIn = fades.x
        fadeOut = fades.y
        colour1End = stops.x
        colour2Start = stops.y
        colour2End = stops.z
        colour3Start = stops.w
        self.colours = colours
    }

    /// The colour at `fraction` (0 to 1) of the particle's life. The alpha follows only the
    /// fades (docs/skyrim/rendering/particle-motion.md#colour-over-the-life).
    public func colour(at fraction: Float) -> SIMD4<Float> {
        guard colours.count == 3 else { return SIMD4(repeating: 1) }
        let age = simd_clamp(fraction, 0, 1)
        // The game skips colour 1 or colour 3 when its two stops are equal.
        var colour = if age < colour1End, colour1End < colour2Start {
            colours[0]
        } else if age < colour2Start, colour1End < colour2Start {
            simd_mix(colours[0], colours[1], SIMD4(repeating: ramp(age, colour1End, colour2Start)))
        } else if age <= colour2End || colour2End >= colour3Start {
            colours[1]
        } else {
            simd_mix(colours[1], colours[2], SIMD4(repeating: ramp(age, colour2End, colour3Start)))
        }
        colour.w = colours[1].w
        if fadeIn > 0, age < fadeIn {
            colour.w = simd_mix(colours[0].w, colours[1].w, age / fadeIn)
        } else if fadeOut > 0, age > fadeOut {
            colour.w = simd_mix(colours[1].w, colours[2].w, ramp(age, fadeOut, 1))
        }
        return colour
    }

    private func ramp(_ value: Float, _ start: Float, _ end: Float) -> Float {
        end > start ? simd_clamp((value - start) / (end - start), 0, 1) : 1
    }
}
