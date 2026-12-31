// Live visual effects: an effect-art model and an optional membrane, attached
// to an actor or a point. Each frame the caller supplies where each anchor is;
// the runtime answers which models and membranes to draw. Pure values, so it
// tests without Metal. See docs/opensky/rendering/visual-effects.md.

import Foundation
public import OpenSkyFormatsESM
public import simd

/// What an effect follows.
nonisolated public enum EffectAnchor: Hashable, Sendable {
    case actor(ReferenceKey)
    /// One bone of an actor's skeleton, such as a hand's magic node.
    case node(ReferenceKey, String)
    case point(SIMD3<Float>)
    /// A point on a surface, with the model's up turned to the surface normal.
    case surface(SIMD3<Float>, normal: SIMD3<Float>)
    /// A point, with the model's +Y turned along `forward`, such as a muzzle flash.
    case facing(SIMD3<Float>, forward: SIMD3<Float>)
    /// The weapon an actor holds: art hangs at its weapon node, a membrane covers the
    /// weapon only.
    case weapon(ReferenceKey, hold: WeaponHold = .rightHand)
}

/// Which weapon of an actor an effect covers, and the skeleton node its art hangs from
/// (docs/skyrim/formats/magic-records.md#mgef-data).
nonisolated public enum WeaponHold: Hashable, Sendable {
    case rightHand
    case bow
    case offHand

    public var node: String {
        switch self {
        case .rightHand: "Weapon"
        case .bow, .offHand: "Shield"
        }
    }
}

/// Why an effect is live, for the readout and for removing one source's effects.
nonisolated public enum VisualEffectCause: String, Equatable, Sendable, CaseIterable {
    case race, spellHit, explosion, impact, script, casting, enchantment, weather, debug
}

/// The resolved look of one `RFCT` (or one `EFSH` alone).
nonisolated public struct VisualEffectSpec: Equatable, Sendable {
    public let name: String
    /// The effect art's model path, nil when the effect is a membrane only.
    public let artModel: String?
    public let membrane: MembraneLook?
    /// The shader's particles; nil with the no-particle flag or no particle texture.
    public var particles: EffectShaderParticleLook?
    /// The size the model shows at.
    public var scale: Float = 1
    /// `RFCT` flag 0x02: the art rides the camera instead of its target.
    public let attachesToCamera: Bool
    /// `RFCT` flag 0x04: a camera effect turns with the view, not only moves with it.
    public let inheritsRotation: Bool
    /// `RFCT` flag 0x01: the art turns its +Z toward the object it was played facing.
    public let facesTarget: Bool

    public init(
        name: String, artModel: String?, membrane: MembraneLook?,
        attachesToCamera: Bool = false, inheritsRotation: Bool = false, facesTarget: Bool = false
    ) {
        self.name = name
        self.artModel = artModel
        self.membrane = membrane
        self.attachesToCamera = attachesToCamera
        self.inheritsRotation = inheritsRotation
        self.facesTarget = facesTarget
    }

    /// Whether drawing it would show anything.
    public var isVisible: Bool {
        artModel != nil || membrane != nil || particles != nil
    }
}

nonisolated public struct VisualEffectInstance: Equatable, Sendable {
    public let id: Int
    public let spec: VisualEffectSpec
    public let anchor: EffectAnchor
    public let cause: VisualEffectCause
    /// Seconds it lives, or nil for one that stays until it is detached.
    public internal(set) var duration: Float?
    /// The magic effect it shows, and ends with; nil for one that runs on its own time.
    public var magicEffect: ReferenceKey?
    /// What a face-target effect turns toward; nil keeps the anchor's facing.
    public var facing: ReferenceKey?
    /// The last turn toward `facing`, kept when `facing` is gone.
    public internal(set) var turn: simd_float3x3?
    public internal(set) var elapsed: Float = 0

    public var isExpired: Bool {
        duration.map { elapsed >= $0 } ?? false
    }
}

/// One effect model to draw this frame.
/// When a kind of model feeds the shared particle systems with its add-on nodes
/// (docs/skyrim/formats/nif-extra-data.md#add-on-nodes).
nonisolated public enum AddOnFeed: Equatable, Sendable {
    /// Hit art and casting art.
    case never
    /// A projectile: when the model's `BSXFlags` name add-on nodes.
    case whenFlagged
    /// An impact, an explosion's one-shot model, and a splash.
    case always
}

nonisolated public struct VisualEffectModel: Equatable, Sendable {
    public let path: String
    public let transform: float4x4
    /// The live effect it draws for, so its particle systems persist across frames.
    public let instanceID: Int?
    /// See `RenderPlacement.fadeOut`.
    public var fadeOut: Float = 0
    /// See `RenderPlacement.alphaFade`.
    public var alphaFade: Float = 0
    /// What the effect hangs on; nil for a model no effect owns.
    public var anchor: EffectAnchor?
    /// A beam's length, which stretches the model's shapes to it; nil for any other model.
    public var beamLength: Float?
    /// Whether the model's add-on nodes give births to the shared particle systems.
    public var addOns = AddOnFeed.never
    /// An arrow whose trail does not show: it has just been shot, or it has hit something.
    public var hidesTrail = false

    public init(path: String, transform: float4x4, instanceID: Int? = nil) {
        self.path = path
        self.transform = transform
        self.instanceID = instanceID
    }
}

nonisolated public struct VisualEffectRuntime: Sendable {
    /// At most this many effects live at once; the oldest timed one goes first.
    public static let limit = 32

    public private(set) var instances: [VisualEffectInstance] = []
    public private(set) var attachedTotal = 0
    /// The models that at most three effects show at once.
    public var sharedModels = SharedModelLimit()
    private var nextID = 1
    /// The effects from this id on started in this update.
    private var firstNewID = 1
    /// The particles of each live effect whose shader emits them, by instance id.
    var particleEmitters: [Int: EffectShaderParticleEmitter] = [:]

    public init() {}

    /// Attaches `spec` to `anchor`. A lasting effect already on the same anchor is kept
    /// rather than doubled. Returns the instance id, or nil for an invisible spec.
    @discardableResult
    public mutating func attach(
        _ spec: VisualEffectSpec,
        to anchor: EffectAnchor,
        cause: VisualEffectCause,
        duration: Float?,
        facing: ReferenceKey? = nil,
        replacesMembrane: Bool = false,
        magicEffect: ReferenceKey? = nil
    ) -> Int? {
        guard spec.isVisible else { return nil }
        var duration = duration
        if let seconds = duration, sharedModels.covers(spec.artModel) {
            guard let joined = joinShared(spec, for: seconds) else { return nil }
            duration = joined
        }
        if replacesMembrane, let membrane = spec.membrane {
            // A matching membrane that is still running ends, so the new one replaces it.
            instances.removeAll {
                $0.anchor == anchor && $0.spec.membrane == membrane && !$0.isExpired
            }
        }
        if
            duration == nil,
            let existing = instances.first(where: {
                $0.duration == nil && $0.anchor == anchor && $0.spec == spec
                    && $0.magicEffect == magicEffect
            })
        {
            return existing.id
        }
        let id = nextID
        nextID += 1
        attachedTotal += 1
        let clamped = duration.map { $0.isFinite ? max($0, 0) : 0 }
        instances.append(VisualEffectInstance(
            id: id, spec: spec, anchor: anchor, cause: cause, duration: clamped,
            magicEffect: magicEffect, facing: facing
        ))
        if let look = spec.particles {
            particleEmitters[id] = EffectShaderParticleEmitter(look: look, seed: UInt64(id))
        }
        if instances.count > Self.limit {
            let victim = instances.firstIndex { $0.duration != nil } ?? 0
            instances.remove(at: victim)
        }
        return id
    }

    /// How long a new effect of a shared model lives, or nil while every object is in use.
    /// Two that start in one update take the same object: the later one places it, and the
    /// first one to end takes it away.
    private mutating func joinShared(_ spec: VisualEffectSpec, for duration: Float) -> Float? {
        let key = spec.artModel.map(SharedModelLimit.key(of:))
        let sharing = instances.filter { $0.spec.artModel.map(SharedModelLimit.key(of:)) == key }
        guard sharing.count(where: { $0.id < firstNewID }) < SharedModelLimit.objects
        else { return nil }
        var seconds = duration
        for old in sharing where old.id >= firstNewID {
            seconds = min(seconds, old.duration ?? seconds)
            end(old.id)
        }
        return seconds
    }

    /// Removes every effect on `anchor`, for an actor that unloads or dies. An actor
    /// anchor also takes the effects on that actor's bones and weapon. With a `cause`, only the
    /// effects of that cause go.
    public mutating func detachAll(from anchor: EffectAnchor, cause: VisualEffectCause? = nil) {
        instances.removeAll { instance in
            guard cause == nil || instance.cause == cause else { return false }
            if case let .actor(key) = anchor {
                switch instance.anchor {
                case let .node(owner, _), let .weapon(owner, _): return owner == key
                default: break
                }
            }
            return instance.anchor == anchor
        }
    }

    /// Removes the effects of `spec` on `anchor`. Returns how many went.
    @discardableResult
    public mutating func detach(_ spec: VisualEffectSpec, from anchor: EffectAnchor) -> Int {
        let before = instances.count
        instances.removeAll { $0.spec == spec && $0.anchor == anchor }
        return before - instances.count
    }

    /// The effects of `spec` on `anchor` that no time ends, by instance id.
    public func lasting(_ spec: VisualEffectSpec, on anchor: EffectAnchor) -> [Int] {
        instances.filter { $0.duration == nil && $0.spec == spec && $0.anchor == anchor }.map(\.id)
    }

    /// Ends the effect `id` in `seconds` from now, or at once for zero.
    public mutating func end(_ id: Int, after seconds: Float = 0) {
        guard let index = instances.firstIndex(where: { $0.id == id }) else { return }
        guard seconds > 0 else {
            instances.remove(at: index)
            return
        }
        instances[index].duration = instances[index].elapsed + seconds
    }

    /// Removes the looks whose magic effect no longer acts on their owner.
    public mutating func removeEnded(isActive: (ReferenceKey, ReferenceKey) -> Bool) {
        instances.removeAll { instance in
            guard let effect = instance.magicEffect, let owner = instance.anchor.owner
            else { return false }
            return !isActive(effect, owner)
        }
    }

    public mutating func removeAll(cause: VisualEffectCause? = nil) {
        instances.removeAll { cause == nil || $0.cause == cause }
    }

    /// Ages every effect and drops the expired. Returns the ids that expired.
    @discardableResult
    public mutating func advance(_ seconds: Float) -> [Int] {
        firstNewID = nextID
        let step = seconds.isFinite ? max(seconds, 0) : 0
        for index in instances.indices {
            instances[index].elapsed += step
        }
        let expired = instances.filter(\.isExpired).map(\.id)
        instances.removeAll(where: \.isExpired)
        return expired
    }

    /// The models to draw, at the transform `locate` gives each anchor, or at `camera`
    /// for a camera effect. An anchor `locate` cannot place (an unloaded actor) draws
    /// nothing this frame.
    public func models(
        camera: CameraPose? = nil, locate: (EffectAnchor) -> float4x4?
    ) -> [VisualEffectModel] {
        instances.compactMap { instance in
            let spec = instance.spec
            let onCamera = spec.attachesToCamera
                ? camera.map { $0.placement(turning: spec.inheritsRotation) } : nil
            guard let path = spec.artModel, var transform = onCamera ?? locate(instance.anchor)
            else { return nil }
            if let turn = instance.turn {
                transform = float4x4(columns: (
                    SIMD4(turn.columns.0, 0), SIMD4(turn.columns.1, 0), SIMD4(turn.columns.2, 0),
                    transform.columns.3
                ))
            }
            if spec.scale != 1 {
                transform *= float4x4(diagonal: SIMD4(SIMD3(repeating: spec.scale), 1))
            }
            var model = VisualEffectModel(path: path, transform: transform, instanceID: instance.id)
            model.anchor = instance.anchor
            model.addOns = [.impact, .explosion].contains(instance.cause) ? .always : .never
            return model
        }
    }

    /// Turns each face-target effect's +Z from its owner's centre to the centre of what it
    /// faces. `centre` gives a reference's centre, nil when it is gone; a gone target keeps
    /// the last turn. See docs/skyrim/formats/art-objects.md.
    public mutating func aim(centre: (ReferenceKey) -> SIMD3<Float>?) {
        for index in instances.indices {
            guard
                let facing = instances[index].facing,
                let owner = instances[index].anchor.owner,
                let from = centre(owner),
                let toward = centre(facing)
            else { continue }
            instances[index].turn = Self.pointing(toward - from)
        }
    }

    /// A turn whose +Z runs along `direction`, its roll set by the world axes. Two points
    /// that meet give the plain world turn.
    static func pointing(_ direction: SIMD3<Float>) -> simd_float3x3 {
        guard simd_length_squared(direction) > 1e-6 else { return matrix_identity_float3x3 }
        let ahead = simd_normalize(direction)
        let reference: SIMD3<Float> = abs(ahead.y) > 0.999 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let right = simd_normalize(simd_cross(reference, ahead))
        return simd_float3x3(right, simd_cross(ahead, right), ahead)
    }

    /// At `position`, with +Y along `forward` and +Z as near world up as it can be,
    /// the way an effect mesh is authored.
    public static func facing(_ position: SIMD3<Float>, forward: SIMD3<Float>) -> float4x4 {
        let ahead = simd_length_squared(forward) > 1e-8 ? simd_normalize(forward) : SIMD3(0, 1, 0)
        let worldUp: SIMD3<Float> = abs(ahead.z) > 0.999 ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)
        let right = simd_normalize(simd_cross(ahead, worldUp))
        let up = simd_cross(right, ahead)
        return float4x4(columns: (
            SIMD4(right, 0), SIMD4(ahead, 0), SIMD4(up, 0), SIMD4(position, 1)
        ))
    }

    /// Where the view is, for an effect that rides the camera.
    public struct CameraPose: Equatable, Sendable {
        public let eye: SIMD3<Float>
        public let target: SIMD3<Float>

        public init(eye: SIMD3<Float>, target: SIMD3<Float>) {
            self.eye = eye
            self.target = target
        }

        /// At the eye. Turning puts the model's +Y along the view and +Z up, the
        /// way an effect mesh is authored; otherwise it keeps the world axes.
        func placement(turning: Bool) -> float4x4 {
            var matrix = matrix_identity_float4x4
            let look = target - eye
            let worldUp = SIMD3<Float>(0, 0, 1)
            let side = simd_cross(look, worldUp)
            if turning, simd_length_squared(look) > 1e-8, simd_length_squared(side) > 1e-8 {
                let forward = simd_normalize(look)
                let right = simd_normalize(side)
                let up = simd_cross(right, forward)
                matrix.columns.0 = SIMD4(right, 0)
                matrix.columns.1 = SIMD4(forward, 0)
                matrix.columns.2 = SIMD4(up, 0)
            }
            matrix.columns.3 = SIMD4(eye, 1)
            return matrix
        }
    }

    /// The membranes to draw, on the target `target` names for each anchor.
    public func membranes(target: (EffectAnchor) -> MembraneTarget?) -> [MembraneDraw] {
        instances.compactMap { instance in
            guard let look = instance.spec.membrane, let on = target(instance.anchor)
            else { return nil }
            return look.draw(on: on, at: instance.elapsed)
        }
    }
}

nonisolated extension EffectAnchor {
    /// The reference the anchor rides on; nil for a point in the world.
    public var owner: ReferenceKey? {
        switch self {
        case let .actor(key), let .weapon(key, _), let .node(key, _): key
        default: nil
        }
    }
}
