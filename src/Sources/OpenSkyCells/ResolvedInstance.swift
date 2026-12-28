// One placed model the cell builder resolved, before it becomes a render placement.

public import OpenSkyBehavior
public import OpenSkyFormatsCore
import OpenSkyFormatsMesh
public import OpenSkyObjectAnimation
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyWorldInterface
public import simd

/// One resolved placement, sortable into instancing-ready order.
nonisolated public struct ResolvedInstance {
    /// Normalized mesh path — primary grouping key.
    public let sortKey: String
    /// REFR FormID — deterministic tie-break within one model.
    public let formID: UInt32
    /// Raw MODL path, for the bounds lookup in MeshLibrary.
    let modelPath: String
    let model: RenderModel
    /// The base's MODS texture sets; empty for a model drawn as authored.
    let surface: ModelSurfaceOverride
    let transform: float4x4
    /// The behaviour set when `model` is this reference's own node-skinned copy.
    var animated: BehaviorProjectAsset?
    /// The reference's `XEMI`, for external-emittance shapes.
    var emittance: EmittanceSource?
    /// An `ADDN` with `DNAM` 0x1: its node index, the shared particle system it emits for.
    var masterParticleGroup: UInt32?
    /// The node of the reference's own mesh that this add-on model stands at.
    var addOnNode: NIFAddOnNode?
    /// A door whose `Open` and `Close` sequences move its leaves.
    public var isSequenceDoor = false
    /// What drives the sequence door's open state.
    public var sequenceDoorKind = CellSequenceDoor.Kind.door
    /// A TREE's wind motion; nil for every other base.
    public var treeMotion: TreeMotion?
    /// The rain ripple mesh of a water activator, drawn as strong as the rain.
    public var isRainRipple = false
    /// The base is in a weather's `TNAM` list, so the weather fades this reference.
    var isSkyStatic = false
    /// The marker in the reference's `XMBR`, which can be a room; zero for none.
    var boundMarker: UInt32 = 0
    /// Which fade distance multiplier the reference follows.
    var fadeCategory = ReferenceFadeCategory.object
    /// False for the add-on model of a light that is off.
    var drawsParticles = true
}
