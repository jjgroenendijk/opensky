// The session's side of the camera on a player that is down: what it looks at and what is in
// its way (docs/skyrim/physics/bleedout.md#the-bleedout-camera).

import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

extension GameSession {
    public func setDownedView(_ change: DownedViewChange) {
        rigs.downedView.apply(change)
    }
}

extension GameSession.DialogueCameraSteps {
    private static let pelvisBone = "NPC Pelvis [Pelv]"

    /// True while the camera of a downed player, or its way back, is drawn.
    var isDownedViewShown: Bool {
        session.rigs.downedView.phase != .off && session.movementMode.isPlayerControlled
    }

    func downedPicture(over live: FreeFlyCamera) -> FreeFlyCamera? {
        guard isDownedViewShown else { return nil }
        let focus = downedFocus
        return session.rigs.downedView.picture(live: live, focus: focus) { offset in
            let eye = focus + offset
            let distance = clearWay(from: focus, along: offset)
            let isInActor = session.actorCameraBodies.contains { $0.holds(eye) }
            return (distance, distance >= DownedView.distance && !isInActor)
        }
    }

    private var downedFocus: SIMD3<Float> {
        if
            let body = session.rigs.playerBody,
            let pelvis = body.animation.drawnBone(Self.pelvisBone)
        {
            let place = (body.transform * pelvis).columns.3
            return SIMD3(place.x, place.y, place.z)
        }
        return session.walkController.feetPosition
            + SIMD3(0, 0, session.walkController.capsule.height)
    }

    /// How far the camera's ball gets. A pelvis on the floor starts in touch with it, so the
    /// ball then starts one diameter on.
    private func clearWay(from focus: SIMD3<Float>, along offset: SIMD3<Float>) -> Float {
        guard let query = session.motion.collisionQuery else { return DownedView.distance }
        func hit(after start: Float) -> ShapeSweepHit? {
            let sweep = ShapeSweepQuery.sphere(
                center: focus + simd_normalize(offset) * start, radius: DownedView.probeRadius,
                direction: offset, maximumDistance: DownedView.distance - start
            )
            return ShapeSweeper.firstHit(query: sweep, shapes: query(sweep.bounds))
        }
        guard let first = hit(after: 0) else { return DownedView.distance }
        guard first.startsOverlapping else { return first.distance }
        let start = 2 * DownedView.probeRadius
        return hit(after: start).map { start + $0.distance } ?? DownedView.distance
    }
}
