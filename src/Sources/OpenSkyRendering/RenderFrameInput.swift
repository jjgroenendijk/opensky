// Everything the renderer reads from the game for one frame, in one value. The
// simulation fills it once per frame, after every system has run, and the renderer
// reads only it, so no game value can change half way through an encode.

import Foundation
public import OpenSkyRenderCore
public import simd

public struct RenderFrameInput {
    /// The pose every pass draws from: the player's view, or an override standing in for it.
    public var view: FreeFlyCamera
    public var movementMode = CameraMovementMode.fly
    /// The player's feet; nil in free flight, where the view stands in for the player.
    public var playerPosition: SIMD3<Float>?
    /// What the actor camera fade tests this frame; nil holds every fade as it is.
    public var actorCameraScene: ActorCameraFade.Scene?
    /// The actors whose magic or scripts change how solid they draw, by their reference.
    public var actorLooks: [UInt32: ActorCameraFade.Look] = [:]
    public var fovYRadians = FirstPersonCamera.defaultFOVYRadians
    /// A camera mesh's horizontal view; the renderer turns it into `fovYRadians`
    /// for the drawable's aspect. Nil keeps `fovYRadians`.
    public var horizontalFOVRadians: Float?
    /// Widens the horizontal view by this much at the drawable's aspect, as a menu's
    /// camera does.
    public var extraHorizontalFOVRadians: Float = 0
    /// No tree moves in a complex scene (docs/skyrim/world/trees.md#bones).
    public var isSceneComplex = false
    /// A straight-down view's width in units, drawn without perspective, fog, or
    /// shadows, as the local map is. Nil keeps the perspective view.
    public var orthographicWidth: Float?
    /// The local map's grey edge pass and fog, drawn over the scene without perspective.
    public var localMapLook: LocalMapLook?
    /// The world map of a small world (`WRLD DATA 0x01`) draws no distant water.
    public var hidesDistantWater = false
    /// The world map camera is in use: the weather lights every scene, and tree LOD hides.
    public var showsWorldMapSky = false
    /// The world map's cloud model, relative to `meshes\`, held while the map is closed too.
    public var worldMapCloudModel: String?
    /// Fractional hour of day in [0, 24).
    public var timeOfDay = RenderFrameInput.defaultTimeOfDay
    /// Wind for precipitation, grass and particles. Calm when no weather is active.
    public var wind = WindState.calm
    /// This frame's resolved weather (exterior only); nil keeps the procedural sky.
    public var weather: ResolvedWeather?
    /// The sun path, moons, stars, and aurora; nil keeps the fixed camera sun.
    public var celestial: CelestialSky?
    /// The weather's rain and snow records; nil keeps the current ones.
    public var precipitationDraws: [PrecipitationDraw]?
    /// How strong the water activators' rain ripples show, 0 to 1.
    public var rainRippleStrength: Float = 0
    /// A script's fog for the loaded interior; ignored once the scene's lighting changes.
    public var interiorFog: InteriorFogOverride?
    /// The camera room's lighting, mid-blend too; nil keeps the scene's.
    public var roomLighting: RenderLighting?
    /// The post-process values and running modifiers the composite pass applies.
    public var imageSpace = ImageSpaceState()
    public var instancePoses = RenderInstancePoses()
    public var rigs = RenderRigs()
    /// Resolved to a draw list against the framebuffer size each frame.
    public var ui = UIScene.empty
    /// Menu mode: the frame and UI still draw, but no clock advances.
    public var isPaused = false
    /// Slows animation, particles, and the world sim, not the camera. A kill cam sets it below 1.
    public var timeScale: Float = 1
    /// Whether a roof covers a point, for precipitation under roofs. nil outside a world.
    public var roofAbove: PrecipitationRoofCheck?

    /// The hour of day a frame without a game session is lit at.
    public static let defaultTimeOfDay: Float = 13

    public init(view: FreeFlyCamera) {
        self.view = view
    }
}

/// The player rigs the renderer draws outside the scene, because they survive scene swaps.
public struct RenderRigs {
    public var body: (any RenderRig)?
    public var arms: (any RenderRig)?
    public var visibility = PlayerRigVisibility.resolve(
        mode: .fly, hasBody: false, hasArms: false, armsEnabled: false, dialogueCamera: false
    )

    public init() {}

    public init(body: (any RenderRig)?, arms: (any RenderRig)?, visibility: PlayerRigVisibility) {
        (self.body, self.arms, self.visibility) = (body, arms, visibility)
    }

    var all: [any RenderRig] {
        [body, arms].compactMap(\.self)
    }
}

/// Where moved references are drawn, by REFR FormID. Each change takes a new
/// `revision`, so the renderer merges the maps only on a frame that changed them.
public struct RenderInstancePoses {
    /// How far simulated bodies moved since their cells were built.
    public var dynamicDeltas: [UInt32: float4x4] = [:] {
        didSet { revision = revisions.next() }
    }

    public var npcDeltas: [UInt32: float4x4] = [:] {
        didSet { revision = revisions.next() }
    }

    /// Where carts and their riders are now, as placements without scale.
    public var vehiclePoses: [UInt32: float4x4] = [:] {
        didSet { revision = revisions.next() }
    }

    /// Where scripted moves (`TranslateTo`) have carried references, as placements without scale.
    /// Riders in `vehiclePoses` that draw at scale 1, not at their built scale.
    public var unscaledVehicleRiders: Set<UInt32> = [] {
        didSet { revision = revisions.next() }
    }

    public var scriptedPoses: [UInt32: float4x4] = [:] {
        didSet { revision = revisions.next() }
    }

    /// How far attached references (`XATR`) moved with their parent's node, and which
    /// parent each follows, so the parent's own move carries the child as well.
    public var attachedMoves: [UInt32: (parent: UInt32, delta: float4x4)] = [:] {
        didSet { revision = revisions.next() }
    }

    /// How far each reference has faded out, 0 to 1. Read every frame, so it takes no revision.
    public var fades: [UInt32: Float] = [:]
    /// The same for the weather's sky statics, kept apart so neither writer clears the other.
    public var skyStaticFades: [UInt32: Float] = [:]
    /// The same for dead bodies a script moves.
    public var bodyFades: [UInt32: Float] = [:]

    private(set) var revision = PoseRevision.unchanged

    /// Shared by the copies of one value, so a change in any copy takes a new count.
    private let revisions = PoseRevisionSource()

    public init() {}
}

/// One state of a `RenderInstancePoses`. Its source belongs to the value and its copies,
/// so two values never share a revision after a change, with no process-wide counter.
public struct PoseRevision: Equatable {
    fileprivate let source: PoseRevisionSource?
    fileprivate let count: Int

    /// A value nothing changed yet.
    static let unchanged = PoseRevision(source: nil, count: 0)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.source === rhs.source && lhs.count == rhs.count
    }
}

private final class PoseRevisionSource {
    private var last = 0

    func next() -> PoseRevision {
        last += 1
        return PoseRevision(source: self, count: last)
    }
}

extension RenderFrameInput {
    /// The vertical view after the horizontal view at `aspect` widens by `extra`.
    nonisolated static func widened(
        fovY: Float,
        byHorizontal extra: Float,
        aspect: Float
    ) -> Float {
        guard extra != 0, aspect > 0 else { return fovY }
        let horizontal = 2 * atan(tan(fovY / 2) * aspect) + extra
        return 2 * atan(tan(horizontal / 2) / aspect)
    }
}
