// The values a cell build passes between its parts and returns to callers.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyRenderCore

/// The destination a random door's search tried last, stored after every search.
nonisolated public struct RandomDoorSearch: Equatable, Sendable {
    /// The base `DOOR` record.
    public let base: ReferenceKey
    public let lastIndex: Int

    public init(base: ReferenceKey, lastIndex: Int) {
        self.base = base
        self.lastIndex = lastIndex
    }
}

nonisolated public enum CellSceneError: Error, Equatable {
    /// No WRLD record carries the requested editor ID.
    case worldspaceNotFound(editorID: String)
    /// The worldspace holds no CELL at the requested grid slot.
    case cellNotFound(worldspaceEditorID: String, gridX: Int32, gridY: Int32)
    case interiorCellNotFound(formID: FormID)
    case doorReferenceNotFound(formID: FormID)
    case doorHasNoTeleport(formID: FormID)
    /// A random door found no free door in any of its destinations. `search` is what the
    /// base remembers of it, or nil when no destination was tried.
    case randomDoorLeadsNowhere(formID: FormID, search: RandomDoorSearch?)
    case teleportDestinationNotFound(formID: FormID)
    /// A record the build needs exists but its typed decode threw.
    case malformedRecord(type: FourCC, formID: FormID, reason: String)
}

/// Per-build skip accounting; folded into CellLoadSummary at the end.
nonisolated public struct BuildCounts: Sendable {
    public var totalRefs = 0
    public var malformedRefs = 0
    public var unsupportedBases = 0
    public var markers = 0
    var modelFailures = 0
    /// Present references of the default object "Complex Scene Object".
    var complexSceneObjects = 0
    /// Dropped like an initially-disabled record.
    public var runtimeDisabled = 0
    /// Not the header `deleted` flag, which never reaches a build.
    public var runtimeDeleted = 0
    /// Dropped by the initially-disabled flag or a disabled enable parent.
    public var baselineDisabled = 0
    /// `XESP` links whose parent is outside this build's references.
    public var unresolvedEnableParents = 0
    /// Kept apart from `totalRefs`, the plugin's own count.
    public var spawnedRefs = 0
    /// Spawns past the 24-bit object ID space. Zero in practice.
    public var unaddressableSpawns = 0
}

/// A STAT or ModelBase base resolved to its drawable model path.
nonisolated public struct ResolvedBase: Sendable {
    public let formID: FormID
    public let recordType: FourCC
    /// Nil = marker base (no MODL), nothing to draw.
    public let modelPath: String?
    /// The base is flagged as a marker, so its model is not drawn either.
    public let isEditorMarker: Bool
    /// MODS: the texture sets that replace single shapes of the model.
    public let alternateTextures: [ModelData.AlternateTexture]
    /// STAT `DNAM`: the `MATO` laid over its upward faces.
    public var directionalMaterial: StaticObject.DirectionalMaterial?
    /// TREE `CNAM`: how the tree moves in the wind.
    public var treeData: ModelBaseDetails.TreeData?
    /// Header flag 0x02000000: the reference cuts the navmesh.
    public var isNavmeshObstacle: Bool
    /// ARMO `MOD4`, shown when the reference's owner is a female NPC.
    public var femaleModelPath: String?
    /// See `ModelBase.neverFadesFlag`.
    public var neverFades: Bool
    /// See `ModelBase.onlyFadesInFlag`.
    public var onlyFadesIn: Bool
    /// LIGH flag 0x002: the model fades as an item.
    public var fadesAsItem = false

    /// The multiplier goes by the type of the base, whether physics moves the object or not
    /// (docs/skyrim/rendering/object-fade.md#the-multiplier). An object that only fades in is
    /// whole at once here, because the fade jumps to its end for an object not drawn before.
    func fadeCategory(of reference: PlacedReference) -> ReferenceFadeCategory {
        let isTree = recordType == "TREE"
        guard isTree || !neverFades else { return .none }
        guard !onlyFadesIn, !reference.onlyFadesIn else { return .visibleWhenDistant }
        guard !isTree else { return .tree }
        guard !reference.isFullLOD || recordType == "LIGH" else { return .distant }
        return fadesAsItem || Self.itemTypes.contains(recordType) ? .item : .object
    }

    private static let itemTypes: Set<FourCC> = [
        "SCRL", "ARMO", "BOOK", "INGR", "MISC", "WEAP", "AMMO", "KEYM", "ALCH", "HAZD", "SLGM"
    ]
}

/// A located CELL and its cell-children group; nil children means no references.
nonisolated public struct FoundCell: Sendable {
    public let cell: Cell
    public let formID: UInt32
    public let children: ESMGroup?
}

/// The world-children group and its WRLD; DNAM feeds the LAND-less terrain fallback.
nonisolated public struct FoundWorld: Sendable {
    /// The first plugin's world children group; nil for a worldspace only a
    /// later plugin defines.
    public let children: ESMGroup?
    public let worldspace: Worldspace?
    /// The WRLD's load-order FormID.
    public let formID: FormID
}
