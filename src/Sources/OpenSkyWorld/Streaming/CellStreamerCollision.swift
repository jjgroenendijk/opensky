// Ground, water, and collision queries against the resident cells.

import OpenSkyActorPresentation
import OpenSkyCells
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRenderCore
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.CollisionSteps {
    public func sampleTerrain(at position: SIMD2<Float>) -> TerrainGroundSample? {
        guard streamer.interiorScene == nil else { return nil }
        return streamer.composition.sampleTerrain(at: position)
    }

    /// The land height an actor under the land is put back on. Nil indoors.
    public func landHeight(at position: SIMD2<Float>) -> Float? {
        guard streamer.interiorScene == nil else { return nil }
        return streamer.composition.landHeight(at: position)
    }

    /// Water-surface height for the locomotion bridge's swim test.
    public func sampleWaterHeight(at position: SIMD2<Float>) -> Float? {
        if let interiorScene = streamer.interiorScene {
            return [interiorScene.waterVolumes].water(at: SIMD3(
                position,
                CellSceneComposition.anyHeight
            ))?.surface
        }
        return streamer.composition.sampleWaterHeight(at: position)
    }

    /// The water at a point: its surface, its current, and its type.
    public func water(at point: SIMD3<Float>) -> WaterReading? {
        if let interiorScene = streamer.interiorScene {
            return [interiorScene.waterVolumes].water(at: point)
        }
        return streamer.composition.water(at: point)
    }

    /// Every collision candidate overlapping `bounds`: the per-cell static geometry
    /// plus the simulated bodies at their current pose, as ordinary placed shapes.
    /// Static shapes come first, for deterministic tie-breaks.
    public func collisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        staticCollisionCandidates(overlapping: bounds)
            + streamer.dynamicBodies.placedShapes(overlapping: bounds)
    }

    /// The trigger volumes whose bounds overlap `bounds`. A loaded interior answers alone.
    public func triggerCandidates(overlapping bounds: ModelBounds) -> [TriggerVolume] {
        if let interior = streamer.interiorScene {
            return interior.triggerVolumes.candidates(overlapping: bounds)
        }
        return streamer.composition.triggerCandidates(overlapping: bounds)
    }

    /// What a character's capsule collides with: the same, without the light clutter
    /// a character walks through.
    public func characterCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        staticCollisionCandidates(overlapping: bounds)
            + streamer.dynamicBodies.characterShapes(overlapping: bounds)
    }

    /// The immutable half alone, which is what the dynamic solver collides its
    /// bodies against — a body must not be handed itself as an obstacle.
    public func staticCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        fixedCollisionCandidates(overlapping: bounds)
            + vehicleCollisionCandidates(overlapping: bounds)
            + doorCollisionCandidates(overlapping: bounds)
    }

    /// The terrain quads under `bounds`, which the loose body and ragdoll steps collide with.
    /// A character's capsule stands on the terrain through `sampleTerrain` instead.
    public func terrainCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        guard streamer.interiorScene == nil else { return [] }
        return streamer.composition.terrainCollisionCandidates(overlapping: bounds)
    }

    /// A character's candidates but the moving collision of `own`, the carts an actor
    /// rides or pulls, by FormID.
    func collisionCandidates(
        overlapping bounds: ModelBounds,
        ignoringVehicles own: Set<UInt32>
    ) -> [StaticCollisionShape] {
        fixedCollisionCandidates(overlapping: bounds)
            + vehicleCollisionCandidates(overlapping: bounds, excluding: own)
            + doorCollisionCandidates(overlapping: bounds)
            + streamer.dynamicBodies.characterShapes(overlapping: bounds)
    }

    /// The nearest hit over every collision candidate, the per-cell trees walked
    /// along the ray. The same hit as `collisionCandidates(overlapping: ray.bounds)`.
    public func nearestCollisionHit(ray: InteractionRay) -> InteractionRayHit? {
        nearestCollisionHit(ray: ray) { _ in false }
    }

    /// The nearest hit on a reference that is not in `ignored`.
    public func nearestHitPastBodies(
        ray: InteractionRay, ignoring ignored: Set<FormID>
    ) -> InteractionRayHit? {
        nearestCollisionHit(ray: ray) { ignored.contains($0) }
    }

    /// The nearest hit on a reference that `skipping` does not name.
    func nearestCollisionHit(
        ray: InteractionRay, skipping: (FormID) -> Bool
    ) -> InteractionRayHit? {
        InteractionRaycaster.nearestHit(
            ray: ray,
            sets: fixedCollisionSets,
            shapes: movedCollisionCandidates(overlapping: ray.bounds)
                + vehicleCollisionCandidates(overlapping: ray.bounds)
                + doorCollisionCandidates(overlapping: ray.bounds)
                + streamer.dynamicBodies.placedShapes(overlapping: ray.bounds)
        ) { !leftItsPlace($0) && !skipping($0.reference) }
    }

    /// What the use key's pick can meet: the collision on its layers and the clickable volumes.
    func pickCandidates(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        (collisionCandidates(overlapping: bounds)
            + pickVolumeSets.flatMap { $0.candidates(overlapping: bounds) })
            .filter { StaticCollisionShape.isPicked(layer: $0.layer) }
    }

    /// The nearest thing on the line of sight of the use key's pick. The line leaves a solid
    /// that it starts in without a hit.
    func pickSightHit(ray: InteractionRay) -> InteractionRayHit? {
        InteractionRaycaster.nearestHit(
            ray: ray,
            sets: fixedCollisionSets + pickVolumeSets,
            shapes: movedCollisionCandidates(overlapping: ray.bounds)
                + vehicleCollisionCandidates(overlapping: ray.bounds)
                + doorCollisionCandidates(overlapping: ray.bounds)
                + streamer.dynamicBodies.placedShapes(overlapping: ray.bounds)
        ) {
            !leftItsPlace($0) && StaticCollisionShape.isPicked(layer: $0.layer)
                && !$0.holds(ray.origin)
        }
    }

    private var pickVolumeSets: [StaticCollisionSet] {
        streamer.interiorScene.map { [$0.pickVolumes] } ?? streamer.composition.residentPickVolumes
    }

    /// The meshes of a reference that the ray may meet, where they are drawn now. Nil for a
    /// reference no loaded cell built.
    func drawnShapes(of reference: FormID, along ray: InteractionRay) -> [DrawnPickShape]? {
        guard let models = drawnModels(of: reference) else { return nil }
        let move = streamer.drawnMove?(reference) ?? matrix_identity_float4x4
        let segment = RaySegment(
            origin: ray.origin, direction: ray.direction, maximumDistance: ray.maximumDistance
        )
        return models.flatMap { $0.pickShapes(movedBy: move, along: segment) }
    }

    func drawnModels(of reference: FormID) -> [DrawnReference]? {
        if let interior = streamer.interiorScene {
            return interior.drawnReferences[reference.rawValue]
        }
        return streamer.composition.drawnModels(of: reference)
    }

    public func sightHit(ray: InteractionRay) -> InteractionRayHit? {
        InteractionRaycaster.nearestHit(
            ray: ray,
            sets: fixedCollisionSets,
            shapes: movedCollisionCandidates(overlapping: ray.bounds)
                + vehicleCollisionCandidates(overlapping: ray.bounds)
                + doorCollisionCandidates(overlapping: ray.bounds)
                + streamer.dynamicBodies.placedShapes(overlapping: ray.bounds)
        ) { !leftItsPlace($0) && $0.stopsSight }
    }

    /// Where a ground ray of a path first hits a collision shape on one of its layers, the
    /// terrain, or the water; nil when nothing is in the way.
    func pathGroundHit(from start: SIMD3<Float>, to end: SIMD3<Float>) -> SIMD3<Float>? {
        let length = simd_distance(start, end)
        guard
            let ray = InteractionRay(
                origin: start, direction: end - start, maximumDistance: length
            )
        else { return nil }
        let shapes = (
            staticCollisionCandidates(overlapping: ray.bounds)
                + terrainCollisionCandidates(overlapping: ray.bounds)
                + streamer.dynamicBodies.placedShapes(overlapping: ray.bounds)
        ).filter(\.stopsPathRays)
        let hit = InteractionRaycaster.nearestHit(ray: ray, shapes: shapes)?.position
        guard let water = waterHit(from: start, to: end) else { return hit }
        guard let hit else { return water }
        return simd_distance(water, start) < simd_distance(hit, start) ? water : hit
    }

    public func ashPileGround(from start: SIMD3<Float>, to end: SIMD3<Float>) -> SurfaceHit? {
        guard
            let ray = InteractionRay(
                origin: start, direction: end - start, maximumDistance: simd_distance(start, end)
            )
        else { return nil }
        let shapes = staticCollisionCandidates(overlapping: ray.bounds)
            .filter(\.holdsAshPiles) + terrainCollisionCandidates(overlapping: ray.bounds)
        let solids = shapes.compactMap { shape -> SurfaceHit? in
            guard
                let hit = InteractionRaycaster.nearestHit(ray: ray, shapes: [shape]),
                let normal = shape.surfaceNormal(at: hit.position, facing: ray.direction)
            else { return nil }
            return SurfaceHit(position: hit.position, normal: normal)
        }
        let water = waterHit(from: start, to: end).map {
            SurfaceHit(position: $0, normal: SIMD3(0, 0, 1))
        }
        return (solids + [water].compactMap(\.self)).min {
            simd_distance(start, $0.position) < simd_distance(start, $1.position)
        }
    }

    private func waterHit(from start: SIMD3<Float>, to end: SIMD3<Float>) -> SIMD3<Float>? {
        guard
            start.z > end.z, let height = sampleWaterHeight(at: SIMD2(start.x, start.y)),
            height <= start.z, height >= end.z
        else { return nil }
        return start + (end - start) * ((start.z - height) / (start.z - end.z))
    }

    /// Where a straight-down ray first meets fixed or door collision, for ground the
    /// terrain does not cover, such as a city cell that hides its terrain quadrants.
    public func topCollisionSurface(at position: SIMD2<Float>) -> SIMD3<Float>? {
        let column = ModelBounds(
            min: SIMD3(position - 0.01, -InteractionRaycaster.surfaceCeiling),
            max: SIMD3(position + 0.01, InteractionRaycaster.surfaceCeiling)
        )
        return InteractionRaycaster.topSurface(
            at: position,
            sets: fixedCollisionSets,
            shapes: movedCollisionCandidates(overlapping: column)
                + doorCollisionCandidates(overlapping: column)
        ) { !leftItsPlace($0) }
    }

    /// Whether the static half, as `staticCollisionCandidates` holds it, blocks the ray.
    public func staticCollisionBlocks(ray: InteractionRay) -> Bool {
        InteractionRaycaster.hasHit(
            ray: ray,
            sets: fixedCollisionSets,
            shapes: movedCollisionCandidates(overlapping: ray.bounds)
                + vehicleCollisionCandidates(overlapping: ray.bounds)
                + doorCollisionCandidates(overlapping: ray.bounds)
        ) { !leftItsPlace($0) }
    }

    var fixedCollisionSets: [StaticCollisionSet] {
        streamer.interiorScene.map { [$0.staticCollision] } ?? streamer.composition
            .residentCollisionSets
    }

    func fixedCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        let built = streamer.interiorScene?.staticCollision.candidates(overlapping: bounds)
            ?? streamer.composition.collisionCandidates(overlapping: bounds)
        guard !streamer.npcMovementState.scriptedMoves.isEmpty else { return built }
        return built.filter { !leftItsPlace($0) } + movedCollisionCandidates(overlapping: bounds)
    }

    /// Whether a script moved the body of a built shape, so the shape counts elsewhere.
    private func leftItsPlace(_ shape: StaticCollisionShape) -> Bool {
        shape.keyframed != nil
            && streamer.npcMovementState.scriptedMoves[shape.reference] != nil
    }

    /// The shapes that follow a scripted move, where it has brought them.
    private func movedCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        guard !streamer.npcMovementState.scriptedMoves.isEmpty else { return [] }
        return movedShapes().filter { $0.bounds.overlaps(bounds) }
    }

    private func movedShapes() -> [StaticCollisionShape] {
        let sets = fixedCollisionSets
        return streamer.npcMovementState.scriptedMoves
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .flatMap { reference, move in
                sets.flatMap { $0.keyframedShapes(of: reference) }.map(move.moved)
            }
    }

    /// Where scripts have brought their moving objects. The loose bodies near one wake.
    public func setScriptedMoves(_ moves: [FormID: ScriptedCollisionMove]) {
        streamer.npcMovementState.scriptedMoves = moves
        guard !moves.isEmpty, streamer.dynamicBodies.bodyCount > 0 else { return }
        for shape in movedShapes() {
            streamer.dynamicBodies.wakeBodies(near: shape)
        }
    }

    /// Each vehicle follower's collision where its bodies are, else at its live pose; at the
    /// build's pose until the vehicle pass first moves it.
    public func vehicleCollisionCandidates(
        overlapping bounds: ModelBounds,
        excluding own: Set<UInt32> = []
    ) -> [StaticCollisionShape] {
        let vehicles = streamer.interiorScene.map(\.vehicleCollision)
            ?? streamer.composition.cells.values.flatMap(\.vehicleCollision)
        return vehicles.filter { !own.contains($0.reference.rawValue) }.flatMap { vehicle in
            if let live = streamer.npcMovementState.vehicleShapes[vehicle.reference] {
                return live.filter { $0.bounds.overlaps(bounds) }
            }
            return vehicle.shapes(
                at: streamer.npcMovementState.vehiclePoses[vehicle.reference] ?? vehicle.placement,
                overlapping: bounds
            )
        }
    }

    /// Each sequence door's collision with its leaves where the door coordinator put them.
    public func doorCollisionCandidates(
        overlapping bounds: ModelBounds
    ) -> [StaticCollisionShape] {
        let doors = streamer.interiorScene.map(\.doorCollision)
            ?? streamer.composition.cells.values.flatMap(\.doorCollision)
        return doors.flatMap { door in
            door.shapes(
                leafDeltas: streamer.sequenceDoorLeaves[door.reference.rawValue],
                overlapping: bounds
            )
        }
    }
}
