// CPU particle playback and GPU billboard upload. One playback per placed particle
// system, held by its `RenderScene`. Emitter, modifier and alpha-function semantics:
// NifTools nif.xml (https://github.com/niftools/nifxml/blob/develop/nif.xml).

@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
public import OpenSkyFormatsMesh
public import OpenSkyRenderCore
public import OpenSkyRenderResources
import OpenSkyShaderTypes
public import simd
import Synchronization

/// One active particle, wholly CPU-owned. Position + velocity are world-space
/// after birth, so static placed emitters need no later transform work.
nonisolated public struct SimulatedParticle: Equatable, Sendable {
    var position: SIMD3<Float>
    var velocity: SIMD3<Float>
    let initialColor: SIMD4<Float>
    var color: SIMD4<Float>
    let initialRadius: Float
    var radius: Float
    var age: Float
    var lifetime: Float
    var atlasIndex: Int
    /// Radians the billboard is turned, and radians per second.
    var rotation: Float = 0
    var rotationSpeed: Float = 0
    /// The axis a mesh particle spins about, unit length. A billboard turns in the screen
    /// plane and ignores it.
    var axis = SIMD3<Float>(0, 0, 1)
    /// The sub-texture start frame, loop start frame, and frame count this particle drew.
    var frames = SIMD3<Float>.zero
    /// The seconds its first update moves it by; nil once it had that update.
    var firstStep: Float?
    /// The way it has come, of a strip system's particle.
    var trail: ParticleTrail?
}

/// Pure simulation. An emitter births at the keyed rate of its `NiPSysEmitterCtlr`, and one
/// without a controller gives no births.
nonisolated public struct ParticleSimulator: Sendable {
    public static let maximumCapacity = 2048

    public let definition: ParticleSystemDefinition
    public private(set) var placementTransform: float4x4
    public let capacity: Int
    public internal(set) var particles: [SimulatedParticle] = []
    /// The measured box around the live particles.
    private(set) var bound = ParticleBound()
    /// Seconds simulated since the last reset or sequence switch; the controllers' clock.
    public private(set) var elapsed: Float = 0
    /// The controllers that play now: the default sequence's, or the played sequence's.
    public internal(set) var controllers: ParticleControllerSet
    /// The lowercased sequences an effect graph last played; empty plays the default.
    public internal(set) var sequences: [String] = []
    /// The controllers of sequences that play at once; empty for a lone one.
    var mixedParts: [(set: ParticleControllerSet, weight: Float)] = []
    var random: ParticleRandom
    /// The active modifiers of the current step, with their controllers applied.
    private(set) var activeModifiers: [ParticleModifier] = []
    /// World units per second the emitter moved during the last step.
    private(set) var emitterVelocity = SIMD3<Float>.zero
    private var pendingDisplacement = SIMD3<Float>.zero
    /// World units per second the inherit object moved during the last step.
    private(set) var inheritVelocity = SIMD3<Float>.zero
    private var pendingInheritDisplacement = SIMD3<Float>.zero
    /// Where the inherit object was at the last move.
    private var inheritPosition: SIMD3<Float>?
    /// The moved nodes of the model at the last move: each node's change from its rest,
    /// in the model frame, by lowercased name.
    private(set) var nodeDeltas: [String: float4x4] = [:]
    /// The target nodes of a particle array, as world-space lines; empty when no array
    /// technique runs.
    public internal(set) var arrayTargets: [ParticleArraySegment] = []
    private var birthCarries: [ParticleBirthCarry] = []
    /// The node that gave the births is gone; the living particles go on.
    var birthsStopped = false
    /// What the distance to the camera does to new particles, now and one update before.
    private(set) var distanceScale = ParticleDistanceScale()
    private var distanceScaleBefore = ParticleDistanceScale()

    public init(definition: ParticleSystemDefinition, placementTransform: float4x4, seed: UInt64) {
        self.definition = definition
        self.placementTransform = placementTransform
        capacity = min(max(definition.maxParticles, 0), Self.maximumCapacity)
        controllers = definition.defaultControllers
        random = ParticleRandom(seed: seed)
        particles.reserveCapacity(capacity)
    }

    public mutating func reset(seed: UInt64) {
        particles.removeAll(keepingCapacity: true)
        bound = ParticleBound()
        random = ParticleRandom(seed: seed)
        birthCarries.removeAll()
        distanceScale = ParticleDistanceScale()
        distanceScaleBefore = distanceScale
        elapsed = 0
        controllers = definition.defaultControllers
        sequences = []
        mixedParts = []
        activeModifiers = []
        emitterVelocity = .zero
        pendingDisplacement = .zero
        inheritVelocity = .zero
        pendingInheritDisplacement = .zero
        inheritPosition = nil
    }

    /// Moves the emitter to `placement`. A world-space system's particles stay where
    /// they were born, so only new ones start from the new place; a local-space
    /// system's particles move and turn with it.
    public mutating func move(to placement: float4x4) {
        move(to: placement, nodeDeltas: nodeDeltas)
    }

    /// Moves the emitter to `placement` with the model's moved nodes, so a system below a
    /// moved node emits where that node is now, and the inherit object's speed is known.
    public mutating func move(to placement: float4x4, nodeDeltas: [String: float4x4]) {
        self.nodeDeltas = nodeDeltas
        // The model placement, before the system's own node change.
        let model = placement
        moveEmitter(to: placement * Self.delta(of: definition.ancestorNodes, in: nodeDeltas))
        trackInheritObject(model: model)
    }

    private mutating func moveEmitter(to placement: float4x4) {
        let change = placement * placementTransform.inverse
        pendingDisplacement += SIMD3(change.columns.3.x, change.columns.3.y, change.columns.3.z)
        placementTransform = placement
        guard !definition.worldSpace else { return }
        for index in particles.indices {
            let position = change * SIMD4(particles[index].position, 1)
            let velocity = change * SIMD4(particles[index].velocity, 0)
            particles[index].position = SIMD3(position.x, position.y, position.z)
            particles[index].velocity = SIMD3(velocity.x, velocity.y, velocity.z)
            particles[index].trail?.move(by: change)
        }
        bound.restart(with: particles)
    }

    /// `detail` is the camera distance as `BSPSysLODModifier` measures it.
    public mutating func advance(
        deltaTime: Float, wind: WindState, emissionScale: Float, detail: Float = 0
    ) {
        let deltaTime = simd_clamp(deltaTime, 0, 0.1)
        guard deltaTime > 0, definition.updatesSimulation else { return }
        emitterVelocity = pendingDisplacement / deltaTime
        pendingDisplacement = .zero
        inheritVelocity = inheritObject == nil ? emitterVelocity
            : pendingInheritDisplacement / deltaTime
        pendingInheritDisplacement = .zero
        mixSequences()
        activeModifiers = definition.modifiers
            .map { $0.controlled(by: controllers.modifiers, at: elapsed) }
            .filter(\.active).sorted { $0.order < $1.order }
        emit(deltaTime: deltaTime, density: max(emissionScale, 0))
        elapsed += deltaTime
        distanceScaleBefore = distanceScale
        distanceScale = ParticleDistanceScale(modifiers: activeModifiers, detail: detail)
        updateExisting(deltaTime: deltaTime, wind: wind)
        startTrails()
        bound.measure(particles, modifiers: activeModifiers, capacity: capacity)
    }

    /// The controller that names this emitter. A file with one emitter and one unnamed
    /// controller pairs them.
    private func controller(of emitter: ParticleEmitter) -> ParticleEmitterController? {
        let controllers = controllers.emitters
        let only = controllers.count == 1 && definition.emitters.count == 1
        return controllers.first { $0.modifierName != nil && $0.modifierName == emitter.name }
            ?? (only ? controllers.first : nil)
    }

    /// Makes the new particles of a step. The youngest is born at its end, and the others
    /// each one rate interval earlier.
    private mutating func emit(deltaTime: Float, density: Float) {
        guard !birthsStopped else { return }
        let step = ParticleBirthStep(
            start: elapsed, end: elapsed + deltaTime, scale: distanceScale.births,
            scaleBefore: distanceScaleBefore.births
        )
        if birthCarries.count != definition.emitters.count {
            birthCarries = Array(repeating: .init(), count: definition.emitters.count)
        }
        for (index, resting) in definition.emitters.enumerated() {
            let emitter = resting.controlled(by: controllers.modifiers, at: elapsed)
            guard emitter.active, let controller = controller(of: emitter) else { continue }
            let births = controller.births(in: step, density: density, carry: &birthCarries[index])
            let rate = (controller.keyedRate(at: elapsed + deltaTime / 2) ?? 0) * step.scale
            for birth in 0 ..< min(births, capacity - particles.count) {
                var particle = makeParticle(emitter: emitter)
                particle.firstStep = rate > 0 ? min(Float(birth) / rate, deltaTime) : 0
                particles.append(particle)
            }
        }
    }

    /// The active emitters, with their parameter controllers applied now.
    public var currentEmitters: [ParticleEmitter] {
        definition.emitters
            .map { $0.controlled(by: controllers.modifiers, at: elapsed) }
            .filter(\.active)
    }

    /// Plays `set` from its start; the living particles stay.
    mutating func setControllers(_ set: ParticleControllerSet) {
        controllers = set
        elapsed = 0
        birthCarries.removeAll()
    }

    /// False while the system's `NiVisController` hides it.
    public var isVisible: Bool {
        controllers.visibility?.isVisible(at: elapsed) ?? true
    }

    var colourRamp: ParticleColourRamp? {
        for modifier in definition.modifiers where modifier.active {
            if case let .simpleColour(ramp) = modifier.kind {
                return ramp
            }
        }
        return nil
    }
}

nonisolated extension ParticleSimulator {
    /// The change of the nearest moved node in `chain`, or identity when none moved.
    public static func delta(of chain: [String], in deltas: [String: float4x4]) -> float4x4 {
        guard !deltas.isEmpty else { return matrix_identity_float4x4 }
        for name in chain {
            if let delta = deltas[name] {
                return delta
            }
        }
        return matrix_identity_float4x4
    }

    /// What an object of the model moved by since the rest pose, in this system's space at rest.
    /// `chain` names the object and the nodes above it.
    func movement(of chain: [String]) -> float4x4 {
        guard !nodeDeltas.isEmpty, !chain.isEmpty else { return matrix_identity_float4x4 }
        let rest = definition.worldTransform
        let system = Self.delta(of: definition.ancestorNodes, in: nodeDeltas) * rest
        guard abs(system.determinant) > .leastNormalMagnitude else {
            return matrix_identity_float4x4
        }
        return system.inverse * Self.delta(of: chain, in: nodeDeltas) * rest
    }

    /// The inherit object of the first inherit velocity modifier that names one.
    private var inheritObject: ParticleInheritVelocity? {
        for modifier in definition.modifiers {
            if case let .inheritVelocity(inherit) = modifier.kind, !inherit.objectNodes.isEmpty {
                return inherit
            }
        }
        return nil
    }

    private mutating func trackInheritObject(model: float4x4) {
        guard let inherit = inheritObject else { return }
        let delta = Self.delta(of: inherit.objectNodes, in: nodeDeltas)
        let point = model * delta * definition.worldTransform * SIMD4(inherit.objectOrigin, 1)
        let position = SIMD3(point.x, point.y, point.z)
        if let last = inheritPosition {
            pendingInheritDisplacement += position - last
        }
        inheritPosition = position
    }
}

nonisolated public final class ParticlePlayback: Sendable {
    nonisolated private struct State {
        var simulator: ParticleSimulator
        var simulationTime: Float = 0
        var lightningPlay = LightningBolt.Play()
        var autoplayAlpha: AutoplayAlpha?
        /// The sequences that play, with the simulation time each one started at.
        var playing: [(sequence: PlayedSequence, start: Float)] = []
    }

    public let name: String
    public let sourcePath: String
    public let texture: any MTLTexture
    public let blendMode: ParticleBlendMode
    /// The system's effect shader. The particle colour always applies, as vertex
    /// colour and alpha, whatever the shader's vertex flags say.
    public let effect: RenderEffectMaterial
    /// The placed reference's `XEMI`, for an effect shader with external emittance.
    public let emittance: EmittanceSource?
    public let instanceBuffer: any MTLBuffer
    /// The meshes each particle of a mesh particle system draws; nil draws billboards.
    public let meshModel: RenderModel?
    /// One `ParticleEffectUniforms` per frame in flight.
    let effectBuffer: any MTLBuffer
    public let capacity: Int
    /// The instances one frame can hold: a trail takes one per point of each ribbon.
    let instanceCapacity: Int
    /// The bolt of a lightning controller; nil for a particle system.
    let lightning: LightningBolt?
    /// The shared master particle system this emitter belongs to; nil for one of its own.
    public let masterGroup: UInt32?
    private let seed: UInt64
    /// Where the cell placed the mesh, before any node moved the system.
    private let restPlacement: float4x4
    /// What the mesh's sequences write into the system's shader.
    private let shaderDrive: SequenceMaterialDrive?
    /// Advanced on the main actor after the build queue hands the scene over.
    private let state: Mutex<State>

    public var simulator: ParticleSimulator {
        state.withLock { $0.simulator }
    }

    /// This system as one of the frame's emitters.
    var masterEmitter: MasterParticleEmitters.Emitter {
        state.withLock {
            let place = $0.simulator.placementTransform.columns.3
            let definition = $0.simulator.definition
            var emitter = MasterParticleEmitters.Emitter(
                group: masterGroup, position: SIMD3(place.x, place.y, place.z),
                stepLimit: definition.defaultControllers.emitters.compactMap(\.nodeLimit).max()
            )
            emitter.live = $0.simulator.particles.count
            emitter.capacity = definition.maxParticles
            return emitter
        }
    }

    public var liveCount: Int {
        state.withLock { $0.simulator.particles.count }
    }

    public init(
        device: any MTLDevice,
        definition: ParticleSystemDefinition,
        placementTransform: float4x4,
        texture: any MTLTexture,
        effect: RenderEffectMaterial = .plainParticles,
        emittance: EmittanceSource? = nil,
        seed: UInt64,
        sourcePath: String = "(synthetic)",
        meshModel: RenderModel? = nil,
        masterGroup: UInt32? = nil
    ) throws {
        name = definition.name ?? "Unnamed emitter"
        self.sourcePath = sourcePath
        self.masterGroup = masterGroup
        self.meshModel = meshModel
        self.texture = texture
        self.effect = RenderEffectMaterial.forParticles(effect, isStrip: definition.isStrip)
        self.emittance = emittance
        blendMode = ParticleBlendMode(alpha: definition.alphaProperty)
        self.seed = seed
        restPlacement = placementTransform
        shaderDrive = SequenceMaterialDrive(tracks: definition.sequenceTracks)
        let simulator = ParticleSimulator(
            definition: definition,
            placementTransform: placementTransform,
            seed: seed
        )
        lightning = definition.lightning.map { LightningBolt(parameters: $0, seed: seed) }
        capacity = lightning?.maxQuads ?? simulator.capacity
        instanceCapacity = max(capacity, 1) * (definition.isStrip
            ? ParticleTrail.instanceLimit(pointCount: definition.trailPointCount) : 1)
        state = Mutex(State(simulator: simulator))
        let count = instanceCapacity * GPUFactory.maxFramesInFlight
        guard
            let buffer = device.makeBuffer(
                length: count * MemoryLayout<ParticleGPUInstance>.stride,
                options: .storageModeShared
            ) else { throw RendererError.bufferAllocationFailed }
        buffer.label = "Particle instances: \(name)"
        instanceBuffer = buffer
        guard
            let uniforms = device.makeBuffer(
                length: Self.effectStride * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            ) else { throw RendererError.bufferAllocationFailed }
        uniforms.label = "Particle effect: \(name)"
        effectBuffer = uniforms
    }

    static let effectStride = (MemoryLayout<ParticleEffectUniforms>.size + 0xFF) & -0x100

    /// The buffers and textures a draw of this system reads.
    var residencyAllocations: [any MTLAllocation] {
        [instanceBuffer, effectBuffer, texture] + (effect.palette.map { [$0] } ?? [])
    }

    /// The effect shader with what the running sequences write into it.
    var shownLook: RenderEffectMaterial.Look {
        effect.driven(by: shaderDrive?.values(ofSlot: 0) ?? [:])
    }

    /// The middle of the live particles; nil while none lives.
    public var liveCentre: SIMD3<Float>? {
        let positions = simulator.particles.map(\.position)
        return positions.isEmpty ? nil : positions.reduce(.zero, +) / Float(positions.count)
    }

    /// The shader's opacity with what the running sequences write into it.
    public var shownOpacity: Float {
        shownLook.baseColor.w
    }

    /// Writes the effect uniforms into the slot's range and returns their address.
    func prepareEffect(
        slot: Int, pointLightCount: Int, regions: [UInt32: SIMD3<Float>]
    ) -> UInt64 {
        let look = shownLook
        var baseColor = look.baseColor
        baseColor.w = state.withLock { $0.autoplayAlpha?.value(at: $0.simulationTime) }
            ?? baseColor.w
        var uniforms = ParticleEffectUniforms(
            flags: effect.flags,
            pointLightCount: UInt32(pointLightCount),
            baseColorScale: look.baseColorScale,
            softDepth: effect.softDepth,
            baseColor: baseColor,
            falloff: look.falloff,
            lighting: SIMD4(effect.lightingInfluence, blendMode.addsLight ? 1 : 0, 0, 0),
            emittance: EmittanceSource.colour(of: emittance, regions: regions)
        )
        let offset = slot * Self.effectStride
        unsafe effectBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<ParticleEffectUniforms>.size)
        return effectBuffer.gpuAddress + UInt64(offset)
    }

    func advance(
        deltaTime: Float, wind: WindState, emissionScale: Float, detail: Float = 0
    ) {
        state.withLock {
            $0.simulator.advance(
                deltaTime: deltaTime, wind: wind, emissionScale: emissionScale, detail: detail
            )
            $0.simulationTime += max(deltaTime, 0)
            let now = $0.simulationTime
            shaderDrive?.play($0.playing.map { playing in
                RunningSequence(
                    name: playing.sequence.name, seconds: now - playing.start,
                    weight: playing.sequence.weight
                )
            })
        }
    }

    /// Plays the alpha of the mesh's autoplay sequences from the system's start.
    public func play(_ alpha: AutoplayAlpha) {
        state.withLock { $0.autoplayAlpha = alpha }
    }

    /// No particle is born any more. The living ones fly on to their end.
    public func stopBirths() {
        state.withLock { $0.simulator.birthsStopped = true }
    }

    public func move(to placement: float4x4) {
        state.withLock { $0.simulator.move(to: placement) }
    }

    /// Moves the emitter with the model's moved nodes, by lowercased node name.
    public func move(to placement: float4x4, nodeDeltas: [String: float4x4]) {
        state.withLock { $0.simulator.move(to: placement, nodeDeltas: nodeDeltas) }
    }

    /// Whether an array emitter of this system takes its target's nodes as sources.
    public var followsTarget: Bool {
        simulator.definition.emitters.contains { emitter in
            if case let .array(source) = emitter.shape { return source.followsTarget }
            return false
        }
    }

    /// The names of the array emitters' own emitter objects, which a target walk skips.
    public var arrayEmitterObjects: [String] {
        simulator.definition.emitters.compactMap { emitter in
            if case let .array(source) = emitter.shape { return source.emitterObjectName }
            return nil
        }
    }

    /// Sets the target lines every array emitter births on, in world space.
    public func setArrayTargets(_ segments: [ParticleArraySegment]) {
        state.withLock { $0.simulator.arrayTargets = Array(segments.prefix(Int(UInt16.max))) }
    }

    /// Plays the controller keys of the named NIF sequences, as an effect graph asks. A bolt
    /// follows the first.
    public func play(_ sequences: [PlayedSequence]) {
        guard let first = sequences.first else { return }
        state.withLock {
            $0.simulator.play(sequences)
            let (before, now) = ($0.playing, $0.simulationTime)
            $0.playing = sequences.map { sequence in
                (sequence, before.first { $0.sequence.name == sequence.name }?.start ?? now)
            }
            if let lightning {
                $0.lightningPlay = lightning.play(
                    $0.lightningPlay, switchedTo: first.name, at: $0.simulationTime
                )
            }
        }
    }

    /// The bolt's quads now, in the shape's own space; empty for a particle system.
    var lightningQuads: [LightningQuad] {
        guard let lightning else { return [] }
        let (time, play) = state.withLock { ($0.simulationTime, $0.lightningPlay) }
        return lightning.quads(at: time, play: play)
    }

    /// True when this system draws ribbon bands instead of square billboards.
    var drawsRibbons: Bool {
        let definition = simulator.definition
        return lightning != nil || definition.isStrip
    }

    /// Lets every system of `rebuilt` that `scene` drew before go on with its particles. A
    /// change in a cell builds all its systems anew, and the fires must not start again.
    static func carry(from scene: [ParticlePlayback], to rebuilt: [ParticlePlayback]) {
        let kept = Set(rebuilt.map(ObjectIdentifier.init))
        let departed = scene.filter { !kept.contains(ObjectIdentifier($0)) }
        guard !departed.isEmpty else { return }
        let known = Set(scene.map(ObjectIdentifier.init))
        var bySystem = Dictionary(grouping: departed.reversed(), by: \.system)
        for playback in rebuilt where !known.contains(ObjectIdentifier(playback)) {
            guard let before = bySystem[playback.system]?.popLast() else { continue }
            playback.goOn(from: before)
        }
    }

    /// What stays the same when the cell of the system is built again.
    private struct System: Hashable {
        let seed: UInt64
        let path: String
        let name: String
        let capacity: Int
    }

    private var system: System {
        System(seed: seed, path: sourcePath, name: name, capacity: instanceCapacity)
    }

    private func goOn(from before: ParticlePlayback) {
        let old = before.state.withLock { $0 }
        state.withLock {
            $0 = old
            if restPlacement != before.restPlacement {
                $0.simulator.move(to: restPlacement)
            }
        }
    }

    public func seek(to time: Float, wind: WindState, emissionScale: Float) {
        let target = max(time, 0)
        state.withLock {
            $0.simulator.reset(seed: seed)
            $0.simulationTime = 0
            while $0.simulationTime + 0.05 < target {
                $0.simulator.advance(deltaTime: 0.05, wind: wind, emissionScale: emissionScale)
                $0.simulationTime += 0.05
            }
            let remainder = target - $0.simulationTime
            $0.simulator.advance(deltaTime: remainder, wind: wind, emissionScale: emissionScale)
            $0.simulationTime = target
        }
    }

    /// The emitter's world origin, the point systems are sorted by.
    var origin: SIMD3<Float> {
        let simulator = simulator
        let origin = (simulator.placementTransform * simulator.definition.worldTransform).columns.3
        return SIMD3(origin.x, origin.y, origin.z)
    }
}
