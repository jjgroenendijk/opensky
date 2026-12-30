// One look of a script's line of sight registration: the player through the camera's view, an
// NPC through the detection records.
// See docs/skyrim/scripting/papyrus-registrations.md#line-of-sight.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

struct ScriptSightCheck {
    let game: any ScriptNodeBindingsHost
    let state: ScriptPartState
    let bridge: PapyrusWorldStateBridge

    /// The ball of a target without a model.
    private static let bareRadius: Float = 1

    /// What the rays need of a target.
    private struct Target {
        let key: ReferenceKey
        let formID: FormID?
        let isActor: Bool
        let position: SIMD3<Float>
        let height: Float
        let ball: BoundingSphere
    }

    func look(from viewer: ReferenceKey, at target: ReferenceKey) -> LineOfSightWatch.Answer {
        guard isInMemory(viewer), isInMemory(target) else { return .unavailable }
        guard viewer == .player else { return npcLook(from: viewer, at: target) }
        guard isLoaded(target) else { return .refused }
        guard
            let target = self.target(target),
            let camera = game.gameSession?.freeFlyCamera,
            let view = view(of: camera)
        else { return .unavailable }
        let offset = target.ball.center - camera.position
        guard view.touches(ballAt: offset, radius: target.ball.radius) else { return .refused }
        let isSeen = LineOfSightWatch.rayHeights.contains { share in
            let point = target.position + SIMD3(0, 0, target.height * share)
            return isClear(from: camera.position, to: point, of: target)
        }
        return .checked(isSeen || target.isActor && isDetectedByPlayer(target.key))
    }

    /// The view angle and the clear line of the pair's last detection check.
    private func npcLook(
        from viewer: ReferenceKey, at target: ReferenceKey
    ) -> LineOfSightWatch.Answer {
        guard let perception = game.perception.runtime, isActor(target)
        else { return .unavailable }
        guard isLoaded(viewer), isLoaded(target) else { return .refused }
        return .checked(perception.hasInSight(target, by: viewer))
    }

    private func isDetectedByPlayer(_ actor: ReferenceKey) -> Bool {
        game.perception.runtime?.detects(actor, by: .player) == true
    }

    private func view(of camera: FreeFlyCamera) -> LineOfSightWatch.View? {
        guard
            let projection = game.renderer?.projectionMatrix,
            projection.columns.0.x > 0, projection.columns.1.y > 0
        else { return nil }
        return LineOfSightWatch.View(
            forward: camera.forward, right: camera.right,
            up: simd_normalize(simd_cross(camera.right, camera.forward)),
            tanHalfWidth: 1 / projection.columns.0.x, tanHalfHeight: 1 / projection.columns.1.y
        )
    }

    /// Nothing is in the way, or the target itself is the first thing.
    private func isClear(
        from eye: SIMD3<Float>, to point: SIMD3<Float>, of target: Target
    ) -> Bool {
        let offset = point - eye
        guard
            let ray = InteractionRay(
                origin: eye, direction: offset, maximumDistance: simd_length(offset)
            ),
            let hit = game.streamer.collision.sightHit(ray: ray)
        else { return true }
        return hit.reference == target.formID
    }

    private func isActor(_ key: ReferenceKey) -> Bool {
        key == .player || bridge.isNonPlayerActor(key)
    }

    /// A persistent reference always is, and a deleted one as long as something holds it.
    private func isInMemory(_ key: ReferenceKey) -> Bool {
        if
            isLoaded(key) || bridge.worldState
                .component(ReferenceDeletionState.self, for: key)?.isDeleted == true
        {
            return true
        }
        let references = bridge.ports.references
        let entry = references?.referenceEntry(key: key)
            ?? references?.pluginPlacement(of: key)?.entry
        return entry?.isPersistent == true
    }

    private func isLoaded(_ key: ReferenceKey) -> Bool {
        key == .player || game.streamer.referenceEntry(key: key) != nil
    }

    /// Nil for a target that is not loaded.
    private func target(_ key: ReferenceKey) -> Target? {
        guard isLoaded(key), let stored = bridge.placement(of: key)?.state.transform
        else { return nil }
        let position = bridge.natives.perception.livePosition?(key) ?? stored.position
        let bounds = objectBounds(of: key)
        let height = bounds.map { Float($0.maximum.z) - Float($0.minimum.z) } ?? 0
        return Target(
            key: key, formID: game.streamer.referenceEntry(key: key)?.formID,
            isActor: isActor(key), position: position, height: height * stored.scale,
            ball: ball(of: key, bounds: bounds).transformed(by: MatrixMath.placement(
                position: position, rotation: stored.rotation, scale: stored.scale
            ))
        )
    }

    /// The sphere around the model, and the one around the record's box until it loads.
    private func ball(of key: ReferenceKey, bounds: ObjectBounds?) -> BoundingSphere {
        if
            let path = game.streamer.placedRecords?.baseModelPath(for: key),
            case let .ready(sphere?)? = state.modelBalls?.state(of: path)
        {
            return sphere
        }
        guard let bounds, !bounds.isEmpty else {
            return BoundingSphere(center: .zero, radius: Self.bareRadius)
        }
        return BoundingSphere(center: bounds.centre, radius: bounds.radius3D)
    }

    private func objectBounds(of key: ReferenceKey) -> ObjectBounds? {
        guard
            let keywords = game.worldRecords?.locationKeywords,
            let base = bridge.baseObject(of: key),
            let id = keywords.resolvedID(base, fromPlugin: FormIDResolver.loadOrderSpaceName)
        else { return nil }
        return keywords.bounds(of: id)
            ?? game.worldRecords?.presentationRecords?.bounds(ofStatic: id)
    }
}
