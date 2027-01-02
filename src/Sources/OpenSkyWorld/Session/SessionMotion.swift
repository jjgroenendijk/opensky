// Part of the `GameSession` state, held in one object so the session port can name it.

import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
public import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWeather
public import OpenSkyWorldInterface
public import simd

/// What moves the player besides the walk controller: ground, seat, mount, package walk, and carry.
public final class SessionMotion {
    /// Resident static collision broadphase, wired beside terrain by
    /// GameViewController. Empty in renderer-only paths. Walk mode, the
    /// cameras and precipitation all query it.
    public var collisionQuery: CapsuleWorldCollider.CandidateQuery?
    /// The other characters' bodies the player's own walk meets, for the player's feet:
    /// their controllers as walls and the solid hit bodies. The cameras do not meet them.
    /// Read once for a whole walk update, because no other character moves within it.
    public var characterBodies: ((SIMD3<Float>) -> [StaticCollisionShape])?
    /// The velocity a heavy moving body gives the player's capsule at its feet.
    public var characterCarry: ((PlayerCapsule, SIMD3<Float>) -> SIMD3<Float>)?
    /// Current resident terrain lookup, wired by GameViewController. nil in
    /// renderer-only tests/offscreen paths -> walk mode has no ground.
    public var terrainSampler: WalkController.GroundSampler?
    /// The land height a player that fell under the land is put back on, nil indoors.
    public var landHeight: ((SIMD2<Float>) -> Float?)?
    /// The border regions of the loaded worldspace; nil when it has none.
    public var border: BorderHold?
    /// Shows the line for a player outside the border regions.
    public var onBorderReached: (@MainActor () -> Void)?
    /// The player's breath under water (docs/skyrim/world/walk-mode.md).
    public var breath = PlayerBreath()
    /// Each actor's breath and water timers while it is wet; the player's gasp timer too.
    public var actorWater: [ReferenceKey: ActorWaterBreath] = [:]
    public var waterMarks: [ReferenceKey: ActorWaterMark] = [:]
    /// The player's speed adjustments this frame; nil moves at full speed.
    public var playerMovement: (@MainActor () -> ActorMovementSpeeds)?
    /// Which parts of the player's shape grow with its scale; nil counts as a person.
    public var playerBodySizing: (@MainActor () -> ActorBodySizing)?
    /// The shape the walk controller has now; nil until the player's body has loaded.
    var playerShape: ActorBodyShape?
    /// The vehicle pose the player rides at, where the body's root goes; nil on foot.
    public var playerSeat: float4x4? {
        didSet {
            if playerSeat == nil {
                seatedHead = nil
            }
        }
    }

    /// The seat idle's last `head` bone, in the seat's space. A seat idle that ended, or
    /// one still loading, keeps the head there.
    var seatedHead: SIMD3<Float>?

    /// The seated player's head in the world; nil on foot.
    var seatedHeadInWorld: SIMD3<Float>? {
        guard let seat = playerSeat else { return nil }
        let head = seat * SIMD4(seatedHead ?? SIMD3(0, 0, PlayerCapsule.standard.eyeHeight), 1)
        return SIMD3(head.x, head.y, head.z)
    }

    /// The look of a player seated in a cart (docs/skyrim/camera/vehicle-camera.md).
    public var seatedLook = SeatedLook()
    /// The cart seat's rules this frame; nil off a vehicle link, where the free look applies.
    public var seatedLookRules: (@MainActor () -> SeatedLookRules?)?
    public var seatedYawOffset: Float {
        get { seatedLook.yawOffset }
        set { seatedLook.yawOffset = newValue }
    }

    public var seatedLookPitch: Float {
        seatedLook.lookPitch
    }

    public var isCartView: Bool {
        get { seatedLook.isCartView }
        set { seatedLook.isCartView = newValue }
    }

    public var isSeatedPitchBlending: Bool {
        seatedLook.pitchBlend != nil
    }

    public var seatedYawLimit: Float? {
        seatedLookRules?().map { SeatedLook.yawLimit(sittingAngleLimit: $0.sittingAngleLimit) }
    }

    /// The Toggle POV key's tap and hold, and the third-person zoom.
    public var pointOfView = PointOfViewToggle()
    public var thirdPersonZoom: Float {
        pointOfView.zoom
    }

    public var isPointOfViewHeld: Bool {
        pointOfView.isHeld
    }

    public var thirdPersonTargetZoom: Float {
        pointOfView.targetZoom
    }

    public var thirdPersonSavedZoom: Float {
        pointOfView.savedZoom
    }

    public func setThirdPersonZoom(target: Float, saved: Float) {
        pointOfView = PointOfViewToggle(targetZoom: target, savedZoom: saved)
    }

    /// The third-person eye's offset beside its orbit point.
    var framing = ThirdPersonFraming()
    /// The view of a rider, and the way back from it.
    public var rideView = RideView()
    /// The turn of the third-person camera around a player that stands still.
    public var freeTurn = FreeTurn()
    /// The player's own camera while a blended or freely turned picture is drawn in its place.
    public var ownCamera: FreeFlyCamera?
    public var isRideViewBlending: Bool {
        rideView.isBlending
    }

    /// Whether the player is in a beast form.
    public var isPlayerBeast: (@MainActor () -> Bool)?
    /// Whether packages move the player, as after `SetPlayerAIDriven(true)`.
    public var isPlayerAIDriven: (@MainActor () -> Bool)?
    /// Whether something else than the player's own controls drives the body.
    var isEyeSpringFading: Bool {
        (playerSeat != nil && seatedLookRules?() != nil)
            || playerMount?.isMountActive == true
            || isPlayerAIDriven?() == true
    }

    /// The first-person eye's trail behind the body; it fades out with `isEyeSpringFading`.
    public var eyeSpring = FirstPersonEyeSpring()
    public var eyeSpringOffset: SIMD3<Float> {
        eyeSpring.offset
    }

    /// The pitch a rider's view was held to this frame, in radians; nil off a mount.
    public var riderLookPitchRange: ClosedRange<Float>?

    /// The player's mount; while one is under the player it moves instead of the
    /// player (docs/skyrim/world/riding.md).
    public weak var playerMount: (any PlayerMountDriving)?
    /// The furniture the player sits in; a move key asks it to stand the player up.
    public weak var playerFurniture: (any PlayerFurnitureDriving)?
    /// The waypoints a package walks the player along, empty without a walk
    /// (`PlayerPackageWalk`).
    public var playerWalkPath: [SIMD3<Float>] = []
    /// Called once when the player reaches the last waypoint of `playerWalkPath`.
    public var onPlayerWalkArrived: (() -> Void)?
    /// Melee magnetism, and the object under the crosshair it turns with
    /// (docs/skyrim/combat/assist.md#melee-magnetism).
    public var magnetism = MeleeMagnetismTracker()
    public var magnetismSighting: (@MainActor (InteractionRay) -> MeleeMagnetism.Sighting?)?
    /// Paralysis: the player can look around but not move, jump, or attack.
    public var isPlayerParalysed = false

    public init() {}
}
