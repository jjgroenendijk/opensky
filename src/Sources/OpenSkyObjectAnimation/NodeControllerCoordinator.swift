// Plays the node controllers of each resident placed mesh on its own clock and
// publishes the moved nodes. The rules live in `NIFNodeAnimator`
// (docs/skyrim/animation/object-animation.md#node-controllers).

import Foundation
import OpenSkyActorPresentation
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
public import simd

/// What the node controller coordinator reads from the session.
@MainActor
public protocol NodeControllerWorld: AnyObject {
    func residentNodeAnimations() -> [CellNodeAnimation]
    /// Billboards turn to it and bone LOD distances are measured from it. Nil plays every
    /// bone and leaves billboards at rest.
    var nodeControllerViewer: NIFBillboard.Viewer? { get }
    /// A sequence a script plays on `reference` passed the text key `name`.
    func nodeSequencePassed(textKey name: String, reference: UInt32)
    /// The key of a loaded reference.
    func referenceKey(of reference: UInt32) -> ReferenceKey?
}

@MainActor
public final class NodeControllerCoordinator {
    final class Running {
        let key: ReferenceKey?
        var mesh: CellNodeAnimation
        var animator: NIFNodeAnimator
        /// The sequence a script plays over the mesh's own controllers, if any.
        var scripted: ScriptedSequence?
        /// The clock at the start of each stopped sequence. The game counts the time of a
        /// stopped sequence on, so a later play stands where it would without the stop.
        var startedAt: [String: Float] = [:]

        init(mesh: CellNodeAnimation, key: ReferenceKey?, time: Float) {
            self.key = key
            self.mesh = mesh
            animator = NIFNodeAnimator(animation: mesh.rig.animation, time: time)
        }
    }

    weak let world: (any NodeControllerWorld)?
    private(set) var running: [UInt32: Running] = [:]
    /// The script-played sequence of each unloaded mesh.
    var storedSequences: [ReferenceKey: SavedObjectSequence] = [:]
    /// Off holds every controller in the pose it has; billboards keep turning.
    public var isEnabled = true
    /// The game clock all node controllers share: the sum of the frame times while on. A
    /// mesh that loads starts at it, so a clamped controller that loads late holds its end.
    public private(set) var clock: Float = 0

    public init(world: any NodeControllerWorld) {
        self.world = world
    }

    /// Adopts new meshes and drops departed ones. A rebuilt cell brings a new pose
    /// buffer, and the clock keeps running into it.
    public func sync() {
        guard let world else { return }
        var seen = Set<UInt32>()
        for mesh in world.residentNodeAnimations() where seen.insert(mesh.reference).inserted {
            if let current = running[mesh.reference] {
                current.mesh = mesh
                continue
            }
            let entry = Running(
                mesh: mesh, key: world.referenceKey(of: mesh.reference), time: clock
            )
            resumeStored(entry)
            running[mesh.reference] = entry
        }
        for reference in running.keys where !seen.contains(reference) {
            running.removeValue(forKey: reference).map(store)
        }
    }

    /// Steps every mesh in reference order and publishes its moved nodes. Off stops the
    /// controller clock, but billboards still turn: the game turns them with the camera.
    public func tick(deltaTime: Float) {
        guard deltaTime > 0 else { return }
        if isEnabled {
            clock += deltaTime
        }
        let viewer = world?.nodeControllerViewer
        for reference in running.keys.sorted() {
            guard let entry = running[reference] else { continue }
            let placement = Self.transform(entry.mesh.placement)
            if isEnabled {
                entry.animator.step(
                    deltaTime: deltaTime, placement: placement,
                    cameraDistance: viewer.map { simd_distance($0.eye, placement.translation) }
                )
                playScripted(entry, deltaTime: deltaTime)
            } else if entry.mesh.rig.animation.billboardNodes.isEmpty {
                continue
            }
            if let viewer {
                entry.animator.face(viewer.local(to: entry.mesh.placement))
            }
            let bones = entry.mesh.rig.bonePoses(entry.animator)
            entry.mesh.pose.publish(bones)
            if let light = entry.mesh.rig.lightNode {
                entry.mesh.lightMount?
                    .publish(entry.mesh.placement * light.transform(entry.animator))
            }
            guard !entry.mesh.particles.isEmpty else { continue }
            let deltas = EffectPoseRig.deltas(skeleton: entry.mesh.rig.skeleton, poses: bones)
            for system in entry.mesh.particles {
                system.move(with: entry.mesh.placement, nodeDeltas: deltas)
            }
        }
    }

    /// The references that play node controllers, in order.
    public var references: [UInt32] {
        running.keys.sorted()
    }

    /// Each node a controller of the mesh drives or a billboard turns, or nil when the
    /// reference plays none. A billboard lists its block type and mode as a controller.
    public func nodes(of reference: UInt32) -> [NodeControllerNodeRow]? {
        guard let entry = running[reference] else { return nil }
        let animation = entry.mesh.rig.animation
        let driven = Dictionary(grouping: animation.controllers, by: \.node)
        let billboards = Set(animation.billboardNodes)
        return Set(driven.keys).union(billboards).sorted().map { node in
            let transform = entry.animator.modelTransform(of: node)
            let controllers = driven[node] ?? []
            let billboard = animation.nodes[node].billboardMode.map {
                ["\(NIFBillboard.typeName) mode \($0)"]
            } ?? []
            return NodeControllerNodeRow(
                name: animation.nodes[node].name ?? "",
                translation: transform.translation, rotation: transform.rotation,
                controllers: controllers.map(\.typeName) + billboard,
                isActive: controllers.contains(where: \.isActive) || billboards.contains(node),
                isFrozen: entry.animator.frozen.contains(node)
            )
        }
    }

    /// The first node of the mesh with `name` (any case), in the mesh's own space as the
    /// controllers pose it now. Nil when the reference plays none or has no such node.
    public func posedNode(of reference: UInt32, named name: String) -> float4x4? {
        guard
            let entry = running[reference],
            let node = entry.mesh.rig.animation.nodes.firstIndex(where: {
                $0.name?.caseInsensitiveCompare(name) == .orderedSame
            })
        else { return nil }
        return entry.animator.modelTransform(of: node).matrix
    }

    /// The placement as a node transform; a placed reference has uniform scale.
    static func transform(_ matrix: float4x4) -> NIFNodeTransform {
        let x = SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z)
        let y = SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z)
        let z = SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
        let scale = simd_length(x)
        guard scale > 0 else { return .identity }
        return NIFNodeTransform(
            translation: SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z),
            rotation: simd_quatf(simd_float3x3(x / scale, y / scale, z / scale)).normalized,
            scale: scale
        )
    }
}
