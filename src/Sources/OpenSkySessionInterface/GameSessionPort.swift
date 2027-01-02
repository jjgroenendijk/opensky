public import OpenSkyAudio
public import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// What the world adapters use of `GameSession`.
public protocol GameSessionPort: AnyObject {
    associatedtype Audio: SessionAudioPort
    var audio: Audio { get }
    associatedtype Sky: SessionSkyPort
    var sky: Sky { get }
    associatedtype Rigs: SessionRigsPort
    var rigs: Rigs { get }
    associatedtype Motion: SessionMotionPort
    var motion: Motion { get }
    func knockPlayer(_ velocity: SIMD3<Float>)
    associatedtype WalkController: WalkPort
    associatedtype CellResetCoordinator: CellResetPort
    associatedtype LocomotionBridge: LocomotionBridgePort
    associatedtype WeatherSystem: WeatherSystemPort
    func applyGraphicsSettings(_ store: PlayerSettingsStore)
    var cellReset: CellResetCoordinator? { get }
    func clearScriptScreenEffects()
    /// Fades the engine's overlay to black, then runs `action` once it is black.
    func fadeToBlack(hold: Float, length: Float, then action: (@MainActor () -> Void)?)
    /// Clears the engine's overlay and closes it; a closed overlay stays closed.
    func fadeFromBlack(hold: Float, length: Float)
    func cutToBlack()
    /// A loading cover took over the black.
    func closeTransitionFade()
    /// A fade overlay is open and the player has no vehicle link, so input is dropped.
    var fadeHoldsPlayerInput: Bool { get }
    var currentTimescale: Float { get }
    /// The player view a dialogue camera override stands in for, if one is held.
    var dialogueRestorePose: FreeFlyCamera? { get }
    var frameSteps: FrameSchedule<FrameStep, SIMD3<Float>> { get }
    /// This frame's seconds, smoothed and then slowed as the world is.
    var frameSeconds: Float { get }
    /// Whether this frame's count of complex scene objects is not 0.
    var isSceneComplex: Bool { get }
    /// The console's change of that count in the next frame.
    func changeComplexScene(_ argument: Int)
    /// Whether the main camera's view volume holds `point`. Walls do not count.
    func viewHolds(_ point: SIMD3<Float>) -> Bool
    /// What the main camera shows of a reference that is drawn under its own FormID.
    func drawing(of reference: UInt32) -> ActorCameraFade.Drawing
    var freeFlyCamera: FreeFlyCamera { get set }
    var gameClock: GameClock { get set }
    var gameTime: RendererGameTime { get set }
    var imageSpace: ImageSpaceState { get set }
    var instancePoses: RenderInstancePoses { get set }
    var actorCameraBodies: [ActorCameraFade.Candidate] { get set }
    var actorLooks: [UInt32: ActorCameraFade.Look] { get set }
    var actorRefractions: [ReferenceKey: InvisibilityRefraction] { get set }
    var lastScriptUpdateMS: Double { get set }
    var lastSimulationMS: Double { get set }
    var locomotion: LocomotionBridge { get }
    var movementMode: CameraMovementMode { get set }
    func placePlayerFeet(at feet: SIMD3<Float>)
    /// How often the player was put somewhere: a door, a travel, or a move by console or script.
    var playerPlacements: Int { get }
    /// How many of them a load made.
    var loadPlacements: Int { get }
    /// True while a load puts the player back.
    var isPlacedByLoad: Bool { get set }
    var playerEyePosition: SIMD3<Float> { get }
    var renderer: Renderer { get }
    func reseedMovement(camera newCamera: SceneCamera)
    func seatPlayer(at root: float4x4, head: SIMD3<Float>?)
    var sessionFOVYRadians: Float { get }
    func setCinematicCamera(_ pose: CinematicCameraPose?, shakeOffset: SIMD3<Float>)
    func setDialogueCameraFocus(_ focus: DialogueCameraFocus?)
    /// The camera on a player in bleedout or death.
    func setDownedView(_ change: DownedViewChange)
    /// The speaker a conversation looks at, or nil when none is open.
    func setDialogueSpeakerAim(_ aim: SIMD3<Float>?)
    /// How far the turn to the speaker has come, 0 to 1, or nil when no turn runs.
    var dialogueTurnProgress: Float? { get }
    var dialogueSpeakerAim: SIMD3<Float>? { get }
    func setDialoguePointer(_ location: SIMD2<Float>?, viewSize: SIMD2<Float>)
    func setFirstPersonFOVY(radians: Float)
    func setMovementMode(_ mode: CameraMovementMode)
    @discardableResult func settlePlayerOnGround() -> Bool
    var timeOfDay: Float { get set }
    var uiScene: UIScene { get set }
    /// A menu's turn and wider view over the player's camera, such as the Tween menu's.
    var menuViewOffset: MenuViewOffset { get set }
    /// The local map's grey edge look and fog; nil draws the scene as it is.
    var localMapLook: LocalMapLook? { get set }
    var mapHidesDistantWater: Bool { get set }
    /// The world map's weather, full sky, and hidden sun and tree LOD.
    var showsWorldMapSky: Bool { get set }
    /// The cloud model the world map draws, relative to `meshes\`.
    var worldMapCloudModel: String? { get set }
    func updateWeather(deltaTime: Float)
    var viewFOVYRadians: Float { get }
    var walkController: WalkController { get }
    var weather: WeatherSystem? { get }
    var worldTimeScale: Float { get set }

    var bowZoomTimeScale: Float { get }
    var bowZoomWeight: Float { get }
    var worldSimPaused: Bool { get set }
}

/// The default arguments a protocol requirement cannot carry.
extension GameSessionPort {
    public func setCinematicCamera(_ pose: CinematicCameraPose?) {
        setCinematicCamera(pose, shakeOffset: .zero)
    }
}

extension GameSessionPort {
    /// The player's own view. While the drawn picture differs, as in the free turn, this
    /// is the camera behind it (docs/skyrim/camera/player-camera.md#the-free-turn).
    public var playerCamera: FreeFlyCamera {
        get { motion.ownCamera ?? freeFlyCamera }
        set {
            if motion.ownCamera == nil {
                freeFlyCamera = newValue
            } else {
                motion.ownCamera = newValue
            }
        }
    }

    /// The way the player's body faces, which the drawn camera may not.
    public var playerYaw: Float {
        get { playerCamera.yaw }
        set { playerCamera.yaw = newValue }
    }
}

extension GameSessionPort {
    public var playerGraph: BehaviorGraphInstance? {
        locomotion.graph
    }

    /// The player's graph of the view in use, first or third person.
    public var viewedPlayerGraph: BehaviorGraphInstance? {
        movementMode == .walk ? locomotion.firstPersonGraph ?? locomotion.graph : locomotion.graph
    }

    public var playerAnimation: Rigs.PlayerBody.SkinnedPosePlayback? {
        rigs.playerBody?.animation
    }

    public var playerBody: Rigs.PlayerBody? {
        rigs.playerBody
    }

    public var soundDirector: Audio.WorldAudioSoundDirector? {
        get { audio.soundDirector }
        set { audio.soundDirector = newValue }
    }

    public var animationEvents: Audio.AnimationEventCoordinator? {
        audio.animationEvents
    }

    public var worldAudio: WorldAudioEngine? {
        get { audio.worldAudio }
        set { audio.worldAudio = newValue }
    }
}
