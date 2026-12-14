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
    var collisionQuery: CapsuleWorldCollider.CandidateQuery? { get }
    /// Where the drawn first-person eye is, less where the body puts it.
    var eyeSpringOffset: SIMD3<Float> { get }
    var magnetism: MeleeMagnetismTracker { get set }
    var playerSeat: float4x4? { get set }
    var playerWalkPath: [SIMD3<Float>] { get set }
    var terrainSampler: ((SIMD2<Float>) -> TerrainGroundSample?)? { get }
}
