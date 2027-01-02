// Cell-owned actor playback. HKX local tracks, or the pose of the actor's own behaviour
// graph, are composed through the hkaSkeleton parent graph, name-mapped onto each NIF
// skin palette, then uploaded once per render frame. See docs/skyrim/animation/actor-graphs.md.

public import Foundation
import OpenSkyBehavior
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
public import OpenSkyWorldInterface
public import simd
import Synchronization

nonisolated public enum ActorAnimationLoadError: LocalizedError {
    case unsupportedSkeleton(String)
    case missing(String)
    case noRig(String)
    case noClip(String)
    case noBinding(String)
    case invalid(String, any Error)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedSkeleton(path):
            "no verified direct idle path for skeleton \(path)"
        case let .missing(path):
            "animation asset missing: \(path)"
        case let .noRig(path):
            "no hkaSkeleton rig in \(path)"
        case let .noClip(path):
            "no spline animation in \(path)"
        case let .noBinding(path):
            "no animation binding in \(path)"
        case let .invalid(path, error):
            "invalid animation asset \(path): \(String(describing: error))"
        }
    }
}

nonisolated public final class ActorAnimationPlayback: SharedPoseAnimation,
    LipHeadMotionApplying
{
    nonisolated private struct State {
        /// The idle clip, or a bounded combat override.
        var clip: ActorAnimationClip
        var locomotionClip: ActorAnimationClip
        /// Animation time the override started at, so it is sampled from its own
        /// frame zero rather than from wherever the shared clock happened to be.
        var overrideStart: Float = 0
        /// Animation time the override ends at. Zero when none is playing.
        var overrideEnd: Float = 0
        var speechHeadMotion = LipHeadMotion.zero
        var weaponsDrawn = false
        /// The actor's running behaviour graph. It replaces the gait and idle clip,
        /// but a combat override still wins while it plays.
        var graph: GraphSource?
        var lag = ActorLagBoneState()
        var lagIndices: [ObjectIdentifier: SkeletonBoneIndex] = [:]
        /// The lag bones' matrices of the last drawn pose, for the props that ride them.
        var lagMatrices: [float4x4] = []
        var placement: float4x4
        var clock: Float?
        var frameTime: Float = 0
    }

    nonisolated private struct GraphSource {
        let skeleton: HKASkeleton
        let boneIndex: SkeletonBoneIndex
        let buffer: SkinnedPoseBuffer
        var revision: Int?
        var pose: SkeletonPose?

        /// The newest graph pose, composed once per published revision.
        mutating func current() -> SkeletonPose? {
            let snapshot = buffer.snapshot
            if snapshot.revision != revision {
                revision = snapshot.revision
                pose = snapshot.bones.isEmpty ? nil : attempt {
                    try SkeletonPoseMath.worldMatrices(
                        skeleton: skeleton, localPoses: snapshot.bones
                    )
                }.map { SkeletonPose(bones: boneIndex, matrices: $0) }
            }
            return pose
        }
    }

    /// What the pose of one moment depends on.
    nonisolated private struct PoseSource: Equatable {
        let time: Float
        let clip: ObjectIdentifier
        let start: Float
        let graphRevision: Int?
    }

    public let actor: FormID
    public let female: Bool
    /// Where the cell build drew the actor, so a prop drawn later lands on it.
    public let transform: float4x4
    /// The clip this actor returns to when an override ends.
    private let idleClip: ActorAnimationClip
    /// The newest named pose, because many rules read an actor in one frame.
    private let newestNamed = Mutex<(source: PoseSource, pose: [String: float4x4])?>(nil)
    /// Changed on the main actor after the build queue hands the scene over.
    private let state: Mutex<State>
    private let meshes: [RenderMesh]
    let hungBones = HungBones()
    /// Hand node to sheath node, from `ResolvedActorVisual.sheathNodes`.
    public let sheathNodes: [String: String]
    /// The armour addon models the actor wears; one that names a graph runs it as a sub-graph.
    public let armorAddons: [WornArmorAddon]
    /// `ResolvedActorVisual.wornWeaponAdjust`, for the actor's graph.
    public let weaponAdjust: Float
    /// The models on the actor's nodes: its weapons, shield, and quiver.
    public let attachments: [ResolvedAttachment]
    /// True for the cut head of `actor`, which the scene poses from its own table.
    public let posesSeveredHead: Bool
    /// The race's decapitation armour for the actor's sex; nil when it cannot be cut.
    public let decapitationArmour: FormID?
    /// The skeleton's lag bones, which trail the actor as it moves.
    public let lagBones: ActorLagBoneRig?
    /// The skeleton model's nodes outside the Havok rig.
    public let modelNodes: ActorModelNodes

    /// The clip currently playing: the idle one, or a bounded combat override.
    public var clip: ActorAnimationClip {
        state.withLock { $0.clip }
    }

    public init(
        actor: FormID,
        clip: ActorAnimationClip,
        models: [RenderModel],
        female: Bool = false,
        transform: float4x4 = matrix_identity_float4x4,
        sheathNodes: [String: String] = [:],
        armorAddons: [WornArmorAddon] = [],
        weaponAdjust: Float = 0,
        attachments: [ResolvedAttachment] = [],
        posesSeveredHead: Bool = false,
        lagBones: ActorLagBoneRig? = nil,
        modelNodes: ActorModelNodes = .empty,
        decapitationArmour: FormID? = nil
    ) {
        self.actor = actor
        self.decapitationArmour = decapitationArmour
        self.lagBones = lagBones
        self.modelNodes = modelNodes
        self.posesSeveredHead = posesSeveredHead
        self.sheathNodes = sheathNodes
        self.armorAddons = armorAddons
        self.weaponAdjust = weaponAdjust
        self.attachments = attachments
        self.female = female
        self.transform = transform
        idleClip = clip
        state = Mutex(State(clip: clip, locomotionClip: clip, placement: transform))
        var seen = Set<ObjectIdentifier>()
        meshes = models.flatMap(\.meshes).filter {
            $0.isSkinned && seen.insert(ObjectIdentifier($0)).inserted
        }
    }

    /// Plays `clip` for `seconds`, then returns to idle; infinite `seconds` hold it. A
    /// second request replaces the first, so a stagger takes an attack's clip away.
    public func play(
        _ clip: ActorAnimationClip,
        startingAt time: Float,
        forSeconds seconds: Float
    ) {
        guard seconds > 0, !seconds.isNaN else { return }
        state.withLock {
            $0.clip = clip
            $0.overrideStart = time
            $0.overrideEnd = time + seconds
        }
    }

    /// Ends the playing override now, as when a held idle is released.
    func endOverride() {
        state.withLock {
            $0.clip = $0.locomotionClip
            $0.overrideEnd = 0
            $0.overrideStart = 0
        }
    }

    /// Selects the in-place gait clip a kinematic NPC drive resolved. Combat
    /// overrides remain authoritative until their bounded hold expires.
    public func setLocomotionClip(_ clip: ActorAnimationClip?) {
        state.withLock {
            $0.locomotionClip = clip ?? idleClip
            if $0.overrideEnd == 0 {
                $0.clip = $0.locomotionClip
            }
        }
    }

    /// The skeleton-ordered pose to draw at `time`, with an expired override retired.
    /// The one place the override's own clock is applied, so every consumer —
    /// skinning here, the ragdoll hand-off in the app — reads the same pose.
    public func skeletonPose(at time: Float) -> SkeletonPose? {
        let (clip, clipTime, graphPose) = state.withLock { state in
            if state.overrideEnd > 0, time >= state.overrideEnd {
                state.clip = state.locomotionClip
                state.overrideEnd = 0
                state.overrideStart = 0
            }
            let graphPose = state.overrideEnd == 0 ? state.graph?.current() : nil
            let clipTime = state.overrideEnd > 0 ? time - state.overrideStart : time
            return (state.clip, clipTime, graphPose)
        }
        return graphPose ?? clip.worldPose(at: clipTime)
    }

    private func poseSource(at time: Float) -> PoseSource {
        state.withLock { state in
            let plays = state.overrideEnd > time
            return PoseSource(
                time: time, clip: ObjectIdentifier(plays ? state.clip : state.locomotionClip),
                start: plays ? state.overrideStart : 0,
                graphRevision: plays ? nil : state.graph?.buffer.revision
            )
        }
    }

    /// True when the loaded 3D has a node named `node`, matched without case: a bone of
    /// its skeleton or one of its shapes.
    public func hasNode(named node: String) -> Bool {
        if hasBone(named: node) {
            return true
        }
        let folded = node.lowercased()
        return meshes.contains { $0.name?.lowercased() == folded }
    }

    /// True when the skeleton has `bone`, in its rig or only in its model.
    public func hasBone(named bone: String) -> Bool {
        modelNodes.node(named: bone) != nil || state.withLock { state in
            let bones = state.overrideEnd == 0 ? state.graph?.boneIndex : nil
            return (bones ?? state.clip.boneIndex).index(of: bone) != nil
        }
    }

    /// Goes on with what the actor's replaced body played, from the same time, so no frame
    /// draws the rebuilt body in its idle pose. Another skeleton starts afresh.
    func continuePlaying(from old: ActorAnimationPlayback) {
        guard old !== self, old.idleClip.skeletonMeshPath == idleClip.skeletonMeshPath
        else { return }
        var carried = old.state.withLock { $0 }
        if carried.locomotionClip === old.idleClip {
            carried.locomotionClip = idleClip
        }
        if carried.overrideEnd == 0 {
            carried.clip = carried.locomotionClip
        }
        if old.lagBones?.bones != lagBones?.bones {
            carried.lag = ActorLagBoneState()
            carried.lagIndices = [:]
            carried.lagMatrices = []
        }
        state.withLock { $0 = carried }
        hungBones.take(from: old.hungBones)
    }

    func hasSkinBone(named name: String) -> Bool {
        meshes.contains { $0.hasSkinBone(named: name) }
    }

    @discardableResult
    public func update(at time: Float) -> Int {
        guard let pose = skeletonPose(at: time) else { return 0 }
        var updatedMeshes = Set<ObjectIdentifier>()
        return apply(pose, updating: &updatedMeshes)
    }

    public var actorFormID: UInt32 {
        actor.rawValue
    }

    public func advanceClock(to time: Float) {
        state.withLock { state in
            state.frameTime += max(time - (state.clock ?? time), 0)
            state.clock = time
        }
    }

    /// An actor that plays an idle from its own start, or that a graph drives, shares its
    /// pose with no other actor.
    public var sharedClipKey: ObjectIdentifier {
        state.withLock { state in
            state.overrideEnd > 0 || state.graph != nil
                ? ObjectIdentifier(self) : ObjectIdentifier(state.clip)
        }
    }

    public var poseParents: [Int] {
        state.withLock { state in
            let graphDriven = state.overrideEnd == 0 && state.graph != nil
            return ((graphDriven ? state.graph?.skeleton : nil) ?? state.clip.skeleton)
                .parentIndices
        }
    }

    public func sampleSharedPose(at time: Float) -> SkeletonPose? {
        skeletonPose(at: time)
    }

    public func apply(
        _ pose: SkeletonPose,
        updating updatedMeshes: inout Set<ObjectIdentifier>
    ) -> Int {
        let (look, skeleton, drawn) = state.withLock { state in
            let graphDriven = state.overrideEnd == 0 && state.graph != nil
            let skeleton = graphDriven ? state.graph?.skeleton : nil
            return (
                HeadLook.forward.adding(state.speechHeadMotion),
                skeleton ?? state.clip.skeleton, state.weaponsDrawn
            )
        }
        let sheathed = WeaponSheathing.apply(sheathNodes, drawn: drawn, to: pose)
        let posed = HeadTrackingCore.apply(look, to: sheathed, parents: skeleton.parentIndices)
        return meshes.applySkinningPose(
            hungBones.adding(to: trailingLagBones(posed)), updating: &updatedMeshes
        )
    }
}

nonisolated extension ActorAnimationPlayback {
    /// Hands the pose to the actor's behaviour graph: `pose` is what the graph publishes,
    /// in the bone order of `skeleton`.
    func attachGraph(skeleton: HKASkeleton, pose: SkinnedPoseBuffer) {
        let source = GraphSource(
            skeleton: skeleton, boneIndex: SkeletonBoneIndex(names: skeleton.boneNames),
            buffer: pose
        )
        state.withLock { $0.graph = source }
    }

    /// Returns the actor to its clips.
    func detachGraph() {
        state.withLock { $0.graph = nil }
    }

    /// True while a behaviour graph poses the actor.
    public var isGraphDriven: Bool {
        state.withLock { $0.graph != nil }
    }

    /// True once the attached graph has published a pose. Until then the actor's own
    /// clips still draw it.
    public var hasGraphPose: Bool {
        state.withLock { !($0.graph?.buffer.snapshot.bones.isEmpty ?? true) }
    }

    /// Where the actor stands now, which its lag bones trail.
    var placement: float4x4 {
        get { state.withLock { $0.placement } }
        set { state.withLock { $0.placement = newValue } }
    }

    /// How far each lag bone trails its rest, in world units.
    public var lagBoneOffsets: [String: Float] {
        state.withLock { $0.lag.offsets }
    }

    /// `pose` with the lag bones of the last drawn pose, unchanged.
    public func addingLagBones(to pose: SkeletonPose) -> SkeletonPose {
        guard let lagBones else { return pose }
        return state.withLock { state in
            guard state.lagMatrices.count == lagBones.bones.count else { return pose }
            let index = Self.lagIndex(for: pose.bones, lagBones, &state.lagIndices)
            return SkeletonPose(bones: index, matrices: pose.matrices + state.lagMatrices)
        }
    }

    private func trailingLagBones(_ pose: SkeletonPose) -> SkeletonPose {
        guard let lagBones else { return pose }
        return state.withLock { state in
            let index = Self.lagIndex(for: pose.bones, lagBones, &state.lagIndices)
            let trailed = state.lag.pose(
                pose, on: (lagBones, index), placement: state.placement,
                deltaTime: state.frameTime
            )
            state.frameTime = 0
            state.lagMatrices = Array(trailed.matrices.dropFirst(pose.matrices.count))
            return trailed
        }
    }

    private static func lagIndex(
        for bones: SkeletonBoneIndex, _ rig: ActorLagBoneRig,
        _ cache: inout [ObjectIdentifier: SkeletonBoneIndex]
    ) -> SkeletonBoneIndex {
        if let known = cache[ObjectIdentifier(bones)] {
            return known
        }
        let index = SkeletonBoneIndex(names: bones.names + rig.bones.map(\.name))
        cache[ObjectIdentifier(bones)] = index
        return index
    }

    /// False keeps each weapon and the shield on its sheath node.
    public var weaponsDrawn: Bool {
        get { state.withLock { $0.weaponsDrawn } }
        set { state.withLock { $0.weaponsDrawn = newValue } }
    }

    /// The head turn the current voice line's lip track adds.
    public var speechHeadMotion: LipHeadMotion {
        get { state.withLock { $0.speechHeadMotion } }
        set { state.withLock { $0.speechHeadMotion = newValue } }
    }

    @discardableResult
    public func resetToBindPose() -> Int {
        meshes.resetSkinningPoses()
    }
}

nonisolated public struct ActorAnimationCacheKey: Hashable, Sendable {
    public let skeletonPath: String
    public let female: Bool

    public init(skeletonPath: String, female: Bool) {
        self.skeletonPath = skeletonPath
        self.female = female
    }
}

nonisolated extension ActorAnimationPlayback {
    /// Places the own bones of the models the actor holds, such as a bow's.
    public func bendModelBones(_ bones: [String: float4x4]) {
        for mesh in meshes {
            mesh.bendModelBones(bones)
        }
    }
}

nonisolated extension ResolvedActorVisual {
    public var wornArmorAddons: [WornArmorAddon] {
        parts.map {
            WornArmorAddon(armature: $0.armature, modelPath: $0.modelPath, slots: $0.slots)
        }
    }
}

nonisolated extension [WornArmorAddon] {
    /// The armatures whose `ARMA` footstep set may apply, feet-slot parts first. A
    /// creature skin such as a horse's names its set on a part with no feet slot.
    public var footstepArmatures: [FormID] {
        let feet = filter { $0.slots.contains(.feet) }
        let rest = filter { !$0.slots.contains(.feet) }
        return (feet + rest).map(\.armature)
    }
}

nonisolated extension ActorAnimationPlayback {
    /// The pose the scene draws at `time`, keyed by bone name, for every rule that asks
    /// where a bone is.
    public func namedPose(at time: Float) -> [String: float4x4]? {
        let source = poseSource(at: time)
        if let newest = newestNamed.withLock({ $0 }), newest.source == source {
            return newest.pose
        }
        guard let named = skeletonPose(at: time)?.named else { return nil }
        newestNamed.withLock { $0 = (source, named) }
        return named
    }

    /// The drawn pose at `time` in the bone order of `clip.skeleton`, which a ragdoll starts
    /// from. A bone the pose does not name keeps its bind place.
    public func orderedPose(at time: Float) -> [float4x4]? {
        guard let pose = skeletonPose(at: time) else { return nil }
        let index = clip.boneIndex
        if pose.bones === index {
            return index.firstIndices.map { pose.matrices[$0] }
        }
        let bind = clip.bindWorldMatrices
        return index.names.enumerated().map { bone, name in
            if let posed = pose.bones.index(of: name) {
                return pose.matrices[posed]
            }
            return bind.indices.contains(bone) ? bind[bone] : matrix_identity_float4x4
        }
    }

    /// The skinned meshes' posed bone spheres merged, as the game merges an actor's
    /// shape spheres into its root sphere (docs/skyrim/rendering/actor-culling.md).
    public var poseBound: BoundingSphere? {
        var merged: BoundingSphere?
        for mesh in meshes {
            guard let own = mesh.posedBound?.transformed(by: mesh.localTransform) else { continue }
            merged = merged.map { $0.merged(with: own) } ?? own
        }
        return merged
    }

    /// The drawn meshes that a cast of `length` from `start` tests, with the actor at `place`.
    public func pickShapes(
        placedBy place: float4x4, from start: SIMD3<Float>, within length: Float
    ) -> [DrawnPickShape] {
        meshes.compactMap { $0.pickShape(placedBy: place, from: start, within: length) }
    }
}
