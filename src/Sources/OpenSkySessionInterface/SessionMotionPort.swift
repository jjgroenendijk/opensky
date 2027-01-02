import OpenSkyAudio
import OpenSkyBehavior
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// The ground, seat, package walk, and collision the player moves through. Part of
/// `GameSessionPort`.
public protocol SessionMotionPort: AnyObject {
    var actorWater: [ReferenceKey: ActorWaterBreath] { get }
    /// Which actors were in water when they last lived with a loaded body.
    var waterMarks: [ReferenceKey: ActorWaterMark] { get }
    var collisionQuery: CapsuleWorldCollider.CandidateQuery? { get }
    /// Where the drawn first-person eye is, less where the body puts it.
    var eyeSpringOffset: SIMD3<Float> { get }
    /// A cart passenger's look: the yaw offset from the eye node, positive left, and the
    /// look pitch, in radians; the cart view flag; and whether `ZeroOutCameraPitch` blends.
    var seatedYawOffset: Float { get set }
    var seatedLookPitch: Float { get }
    var isCartView: Bool { get set }
    var isSeatedPitchBlending: Bool { get }
    /// The yaw offset's limit either way while the player sits on a cart; nil otherwise.
    var seatedYawLimit: Float? { get }
    /// The pitch a rider's view was held to this frame, in radians; nil off a mount.
    var riderLookPitchRange: ClosedRange<Float>? { get }
    /// The third-person zoom the camera shows and the one it glides to, -0.2 to 1.
    var thirdPersonZoom: Float { get }
    var thirdPersonTargetZoom: Float { get }
    /// The zoom a tap of the Toggle POV key glides out to.
    var thirdPersonSavedZoom: Float { get }
    /// Sets both zooms, as a load and a new game do. The camera shows the target at once.
    func setThirdPersonZoom(target: Float, saved: Float)
    /// The third-person eye's offset on foot beside its orbit point, right, forward, and up:
    /// the one the camera shows, the one it glides to, and the view's own, a mount's included.
    var thirdPersonOffset: SIMD3<Float> { get }
    var thirdPersonTargetOffset: SIMD3<Float> { get }
    var thirdPersonViewOffset: SIMD3<Float> { get }
    /// Sets the offset, as a load and a new game do. The camera shows it at once.
    func setThirdPersonOffset(_ offset: SIMD3<Float>)
    var isPointOfViewHeld: Bool { get }
    /// The third-person camera's turn around the player that stands still.
    var freeTurn: FreeTurn { get set }
    /// The player's own camera while another picture is drawn in its place; else nil.
    var ownCamera: FreeFlyCamera? { get set }
    /// The camera goes from the mount back to the view before the ride.
    var isRideViewBlending: Bool { get }
    var magnetism: MeleeMagnetismTracker { get set }
    var playerSeat: float4x4? { get set }
    var playerWalkPath: [SIMD3<Float>] { get set }
    var terrainSampler: ((SIMD2<Float>) -> TerrainGroundSample?)? { get }
}
