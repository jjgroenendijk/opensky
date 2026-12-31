// Shortcuts from the streamer port to the calls of its parts, so a caller writes
// `streamer.actors.moveActor(...)` and does not depend on which part answers it.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

extension CellStreamerPort {
    @discardableResult public func faceActor(
        _ actor: ReferenceKey,
        towards point: SIMD3<Float>
    ) -> Bool {
        actors.faceActor(actor, towards: point)
    }

    @discardableResult public func faceActor(
        _ actor: ReferenceKey,
        towards point: SIMD3<Float>,
        toleranceDegrees: Float?
    ) -> Bool {
        actors.faceActor(actor, towards: point, toleranceDegrees: toleranceDegrees)
    }

    public func moveStandingActor(
        _ actor: ReferenceKey,
        by displacement: SIMD2<Float>,
        turning headingTurn: Float
    ) {
        actors.moveStandingActor(actor, by: displacement, turning: headingTurn)
    }

    public var npcBodyHalfExtents: ((ReferenceKey) -> SIMD3<Float>?)? {
        actors.npcBodyHalfExtents
    }

    public var npcHeightScale: ((ReferenceKey) -> Float)? {
        actors.npcHeightScale
    }

    public var npcMovement: Actors.NPCMovementRuntime {
        actors.npcMovement
    }

    public func npcMovementReadouts() -> [NPCMovementReadout] {
        actors.npcMovementReadouts()
    }

    public func publishCarriedPoses(_ poses: [ReferenceKey: ReferenceTransformOverride]) {
        actors.publishCarriedPoses(poses)
    }

    public func publishVehicleLinks(_ linked: [ReferenceKey: Set<UInt32>]) {
        actors.publishVehicleLinks(linked)
    }

    public func setVehiclePose(_ pose: float4x4, for formID: FormID) {
        actors.setVehiclePose(pose, for: formID)
    }

    public func npcTransform(for actor: ReferenceKey) -> ReferenceTransformOverride? {
        actors.npcTransform(for: actor)
    }

    public func persistNPCMovementForSave() {
        actors.persistNPCMovementForSave()
    }

    public func dropNPCMovement() {
        actors.dropNPCMovement()
    }

    public func placeStandingActor(
        _ actor: ReferenceKey,
        at transform: ReferenceTransformOverride
    ) {
        actors.placeStandingActor(actor, at: transform)
    }

    @discardableResult public func releaseActorFacing(_ actor: ReferenceKey) -> Bool {
        actors.releaseActorFacing(actor)
    }

    @discardableResult public func releaseRiddenActor(_ actor: ReferenceKey) -> Bool {
        actors.releaseRiddenActor(actor)
    }

    public func restActor(_ actor: ReferenceKey, at transform: ReferenceTransformOverride) {
        actors.restActor(actor, at: transform)
    }

    public func steerRiddenActor(
        _ actor: ReferenceKey, to feet: SIMD3<Float>, yaw: Float,
        flightAngles: SIMD2<Float>? = nil
    ) {
        actors.steerRiddenActor(actor, to: feet, yaw: yaw, flightAngles: flightAngles)
    }

    @discardableResult public func stopActor(_ actor: ReferenceKey) -> Bool {
        actors.stopActor(actor)
    }

    public func takeRiddenActor(_ actor: ReferenceKey) -> NPCRiddenHold? {
        actors.takeRiddenActor(actor)
    }

    public func turnActor(
        _ actor: ReferenceKey,
        toHeading heading: Float,
        within tolerance: Float,
        pace: NPCTurnPace = .package
    ) -> Float? {
        actors.turnActor(actor, toHeading: heading, within: tolerance, pace: pace)
    }

    public func isActorTurning(_ actor: ReferenceKey) -> Bool {
        actors.isActorTurning(actor)
    }

    public func isActorWalking(_ actor: ReferenceKey) -> Bool {
        actors.isActorWalking(actor)
    }

    public func activate(_ target: InteractionTarget, offeringPerkChoices: Bool) {
        residents.activate(target, offeringPerkChoices: offeringPerkChoices)
    }

    public func scriptActivate(
        _ target: InteractionTarget, defaultProcessingOnly: Bool
    ) -> Bool {
        residents.scriptActivate(target, defaultProcessingOnly: defaultProcessingOnly)
    }

    public func scriptUse(actor: ReferenceKey, defaultProcessingOnly: Bool) -> Bool? {
        residents.scriptUse(actor: actor, defaultProcessingOnly: defaultProcessingOnly)
    }

    public func appearanceSkipReasons(forActor formID: FormID) -> [String] {
        residents.appearanceSkipReasons(forActor: formID)
    }

    public func interactionName(reference: FormID) -> String? {
        residents.interactionName(reference: reference)
    }

    public func interactionVoiceType(reference: FormID) -> FormID? {
        residents.interactionVoiceType(reference: reference)
    }

    public func inventoryHolder(of key: ReferenceKey) -> InventoryHolder? {
        residents.inventoryHolder(of: key)
    }

    public func nearestActorEntry(to position: SIMD3<Float>) -> RuntimeReferenceEntry? {
        residents.nearestActorEntry(to: position)
    }

    public func residentActorEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        residents.residentActorEntry(key: key)
    }

    public func residentActorPlacement(key: ReferenceKey) -> ResidentActorPlacement? {
        residents.residentActorPlacement(key: key)
    }

    public func residentInteraction(reference: FormID) -> PlacedInteraction? {
        residents.residentInteraction(reference: reference)
    }

    public var residentInteractions: [PlacedInteraction] {
        residents.residentInteractions
    }

    public func residentReferenceIndex() -> RuntimeReferenceIndex {
        residents.residentReferenceIndex()
    }

    public func residentReferencePlaces(location: (CellLocationKey) -> ResolvedFormID?)
        -> ReferencePlaces
    {
        residents.residentReferencePlaces(location: location)
    }

    public func residentScene(at location: CellSceneLocation) -> Residents.CellScene? {
        residents.residentScene(at: location)
    }

    public func collisionCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        collision.collisionCandidates(overlapping: bounds)
    }

    public func nearestCollisionHit(ray: InteractionRay) -> InteractionRayHit? {
        collision.nearestCollisionHit(ray: ray)
    }

    public func sampleTerrain(at position: SIMD2<Float>) -> TerrainGroundSample? {
        collision.sampleTerrain(at: position)
    }

    public func staticCollisionBlocks(ray: InteractionRay) -> Bool {
        collision.staticCollisionBlocks(ray: ray)
    }

    public func staticCollisionCandidates(overlapping bounds: ModelBounds)
        -> [StaticCollisionShape]
    {
        collision.staticCollisionCandidates(overlapping: bounds)
    }

    public func terrainCollisionCandidates(overlapping bounds: ModelBounds)
        -> [StaticCollisionShape]
    {
        collision.terrainCollisionCandidates(overlapping: bounds)
    }

    /// Runs `step` in its phase each time a cell joins the composition.
    public func registerCellAttached(
        _ phase: CellAttachStep, _ step: @escaping (Events.CellAttachment) -> Void
    ) {
        events.onCellAttached.register(phase, step)
    }

    public var onCellDetached: FrameSchedule<CellDetachStep, CellSceneLocation> {
        events.onCellDetached
    }

    public var onInteraction: FrameSchedule<InteractionStep, InteractionEvent> {
        events.onInteraction
    }
}
