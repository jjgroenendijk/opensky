// Ground, water, and collision queries against the resident cells.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyPhysics
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// Ground, water, and collision queries against the resident cells. Part of `CellStreamerPort`.
public protocol CellStreamerCollisionPort {
    /// The first ground between two points that an ash pile can lie on.
    func ashPileGround(from start: SIMD3<Float>, to end: SIMD3<Float>) -> SurfaceHit?
    func collisionCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape]
    func triggerCandidates(overlapping bounds: ModelBounds) -> [TriggerVolume]
    func nearestCollisionHit(ray: InteractionRay) -> InteractionRayHit?
    /// The nearest hit on a reference that is not in `ignored`.
    func nearestHitPastBodies(
        ray: InteractionRay, ignoring ignored: Set<FormID>
    ) -> InteractionRayHit?
    /// The nearest hit that stops a ray of a script's sight check.
    func sightHit(ray: InteractionRay) -> InteractionRayHit?
    func sampleTerrain(at position: SIMD2<Float>) -> TerrainGroundSample?
    func sampleWaterHeight(at position: SIMD2<Float>) -> Float?
    func staticCollisionBlocks(ray: InteractionRay) -> Bool
    func staticCollisionCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape]
    func terrainCollisionCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape]
    func topCollisionSurface(at position: SIMD2<Float>) -> SIMD3<Float>?
    func landHeight(at position: SIMD2<Float>) -> Float?
    /// The moving part of `reference` nearest `point`, such as one leaf of a door.
    func movingPart(of reference: FormID, near point: SIMD3<Float>) -> Int?
    /// Where a moving part of `reference`, or a cart, is now. Nil for any other object.
    func movingPose(of reference: FormID, part: Int?) -> float4x4?
    /// The references whose bodies can hit as a trap, in order.
    var trapReferences: [FormID] { get }
    /// The bodies of `reference` that can hit as a trap, where they are now.
    func trapBodies(of reference: FormID) -> [Int: TrapBody]
    func water(at point: SIMD3<Float>) -> WaterReading?
    /// Where scripts have brought their moving objects.
    func setScriptedMoves(_ moves: [FormID: ScriptedCollisionMove])
}
