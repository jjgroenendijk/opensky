// The player's third-person body. It does not stream: the renderer holds it directly and
// it survives every scene swap (`RendererPlayerBody.swift`). The palette is pose in rig
// space, so the world placement rides the model matrix, and draw groups are rebuilt
// through `RenderScene(instances:)` when the transform changes.

public import Metal
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyRendering
public import OpenSkyRenderResources
public import OpenSkyWorldInterface
public import simd

nonisolated public final class PlayerBody {
    /// The vanilla player base record: `Skyrim.esm` `NPC_ 00000007`, editor ID
    /// `Player`. Probed rather than remembered — `openskycli actor appearance --npc
    /// 00000007` resolves it through the same template and visual chains a
    /// streamed ACHR uses and reports a skeleton, an outfit, and a FaceGen head.
    /// A load order without that record leaves the player bodiless and says so,
    /// exactly as a missing mesh does.
    public static let baseFormID = FormID(0x0000_0007)

    /// The identity the body renders under. The player is not a plugin
    /// reference (`ReferenceKey.player`), so it carries the null FormID here and
    /// the assembly's reason-tagged skips name it as "player" in the readout.
    public static let actorFormID = FormID(0)
    /// The player's placed reference, which keys the body's fades in the renderer.
    public static let referenceFormID: UInt32 = 0x14

    public let assembly: ActorAssembly<ActorRenderAsset>
    public let animation: SkinnedPosePlayback
    /// Race, chargen, and expression morphs on the assembled head parts; empty for a
    /// baked head.
    public let faceMorphs: [ObjectIdentifier: FaceMorphBuffer]
    /// The face's blinks and expressions, driven like an NPC's.
    public let face: FaceMorphPlayback?
    /// The cape's cloth, when the body wears the cape armour.
    public let cloth: ClothPlayback?

    private let pivotBoneIndex: Int?

    /// The height of the node the third-person camera orbits, before the actor's scale. A rig
    /// with the bone gives it for the pose now shown. The werewolf rig has none, so its
    /// skeleton file gives the node's rest height.
    public var pivotHeight: Float {
        guard
            let pivotBoneIndex, let bones = animation.animatedBoneMatrices,
            bones.indices.contains(pivotBoneIndex)
        else { return assembly.orbitNodeHeight ?? ThirdPersonCamera.humanPivotHeight }
        return bones[pivotBoneIndex].columns.3.z
    }

    /// Where the body stands, rebuilt from the capsule every frame.
    public private(set) var transform = matrix_identity_float4x4
    /// The animation objects in the player's hands.
    private var heldModels: [RenderModel] = []
    /// The draw lists for the current transform.
    public private(set) var render: RenderScene

    public init(
        assembly: ActorAssembly<ActorRenderAsset>,
        animation: SkinnedPosePlayback,
        faceMorphs: [ObjectIdentifier: FaceMorphBuffer] = [:],
        cloth: ClothPlayback? = nil
    ) {
        self.assembly = assembly
        self.animation = animation
        self.faceMorphs = faceMorphs
        self.cloth = cloth
        pivotBoneIndex = animation.skeleton.boneNames
            .firstIndex(of: ResolvedActorVisual.orbitNodeName)
        face = faceMorphs.isEmpty ? nil : FaceMorphPlayback(
            actor: Self.actorFormID, bindings: faceMorphs, pairedPaths: [], misses: []
        )
        render = RenderScene(instances: assembly.renderPlacements(
            at: matrix_identity_float4x4,
            faceMorphs: faceMorphs.merging(cloth?.renderBinding ?? [:]) { face, _ in face },
            reference: Self.referenceFormID
        ))
    }

    /// The world transform of a body at `feetPosition` facing `yaw`. Meshes face +Y and
    /// walk-mode yaw counts from +X (docs/skyrim/world/coordinates.md), so the rotation is
    /// `yaw - pi/2`.
    public static func transform(
        feetPosition: SIMD3<Float>, yaw: Float, scale: Float = 1
    ) -> float4x4 {
        MatrixMath.translation(feetPosition) * MatrixMath.rotationZ(radians: yaw - .pi / 2)
            * MatrixMath.scale(uniform: scale)
    }

    /// The drawn size: the player's height times its race's height for its sex.
    public var scale: Float {
        assembly.visual.heightScale
    }

    /// The first-person skeleton's size, which never grows above 1
    /// (docs/skyrim/camera/first-person.md).
    public var firstPersonScale: Float {
        min(1, scale)
    }

    /// Moves the body. Draw groups are rebuilt only when the transform actually
    /// changed, so a standing player costs one matrix comparison per frame.
    public func place(feetPosition: SIMD3<Float>, yaw: Float) {
        place(at: Self.transform(feetPosition: feetPosition, yaw: yaw))
    }

    /// Puts the body's root at `root`, a pose without the body's own scale.
    public func place(at root: float4x4) {
        let wanted = root * MatrixMath.scale(uniform: scale)
        guard !Self.isEqual(wanted, transform) else { return }
        transform = wanted
        rebuildRender()
    }

    /// Shows `models` on the body, such as a lute, in place of those it showed.
    public func hold(_ models: [RenderModel]) {
        heldModels = models
        animation.setHeldModels(models)
        rebuildRender()
    }

    private func rebuildRender() {
        let held = heldModels.map {
            RenderPlacement(
                model: $0, transform: transform, referenceFormID: Self.referenceFormID,
                layer: .actors
            )
        }
        render = RenderScene(instances: assembly.renderPlacements(
            at: transform,
            faceMorphs: faceMorphs.merging(cloth?.renderBinding ?? [:]) { face, _ in face },
            reference: Self.referenceFormID
        ) + held)
    }

    /// GPU allocations the body keeps alive. Added to the renderer's residency
    /// set once, at attach, and never removed: unlike a cell's, they are live
    /// for the whole session.
    public var residencyAllocations: [any MTLAllocation] {
        render.residencyAllocations
    }

    /// Exact equality is what is wanted here: the transform is rebuilt from the
    /// same two inputs every frame, so bitwise-identical means "nothing moved"
    /// and anything else is a real move, however small.
    private static func isEqual(_ lhs: float4x4, _ rhs: float4x4) -> Bool {
        lhs.columns.0 == rhs.columns.0 && lhs.columns.1 == rhs.columns.1
            && lhs.columns.2 == rhs.columns.2 && lhs.columns.3 == rhs.columns.3
    }
}
