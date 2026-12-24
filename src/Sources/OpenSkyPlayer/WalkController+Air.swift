// In the air: the share of control a character keeps, the speed its contacts take away,
// and the rule that stands a wedged character on the ground.
// See docs/skyrim/world/walk-mode.md and docs/skyrim/physics/ground-and-water-contact.md.

import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

nonisolated extension WalkController {
    /// The share of the gap to the wanted velocity closed per controller update in the
    /// air: `fJumpMoveMult` × 1 + `fJumpMoveBase`, built-in 0.3 and 0.
    static let airControlShare: Float = 0.3
    /// A frame longer than this counts as two controller updates for a moving character.
    static let singleUpdateSeconds: Float = 0.05
    /// The ground speed, in units a second, below which a long frame stays one update.
    static let splitUpdateSpeed: Float = 25
    /// Seconds in the air, still at the highest point, before a wedged character stands.
    static let wedgedSeconds: Float = 1
    /// How far below its highest point a wedged character may be and still stand.
    static let wedgedDrop: Float = 0.1
    /// A wedged character falls again after moving this far: 0.9144 Havok units.
    static let wedgedRelease: Float = 0.9144 * PhysicsStep.havokToGameUnits

    /// Counts the controller updates of one frame, which the next step's air control takes.
    /// The game updates a character once a frame, not once a physics step.
    mutating func countAirUpdates(frameTime: Float) {
        guard frameTime > 0 else { return }
        let isSplit = frameTime > Self.singleUpdateSeconds
            && simd_length(airVelocity) >= Self.splitUpdateSpeed
        pendingAirUpdates += isSplit ? 2 : 1
    }

    /// This step's own horizontal velocity. On the ground it is the wanted velocity; in
    /// the air it closes 30 % of the gap per controller update, so a jump keeps its run speed.
    mutating func airControlled(_ plan: LocomotionStepPlan, dt: Float) -> SIMD2<Float> {
        defer { pendingAirUpdates = 0 }
        let wanted = dt > 0 ? plan.horizontalDisplacement / dt : SIMD2<Float>()
        guard !isGrounded, !plan.isSwimming, activeStepSupport == nil else {
            airVelocity = wanted
            return wanted
        }
        let share = 1 - powf(1 - Self.airControlShare, Float(pendingAirUpdates))
        airVelocity += (wanted - airVelocity) * share
        return airVelocity
    }

    /// Removes the part of the air velocity that went into a wall this step.
    mutating func stopAirVelocity(against contacts: [CapsuleCollisionContact]) {
        guard !isGrounded else { return }
        for contact in contacts where abs(contact.normal.z) < 0.7 && !contact.isStep {
            let wall = SIMD2(contact.normal.x, contact.normal.y)
            let length = simd_length(wall)
            guard length > .ulpOfOne else { continue }
            let into = simd_dot(airVelocity, wall / length)
            if into < 0 {
                airVelocity -= into * wall / length
            }
        }
    }

    /// Keeps only the fall the contacts let through when they stop most of it, so a
    /// character wedged between two steep faces gains no downward speed. A slide down
    /// one steep face goes through more than half of its fall and keeps its speed.
    mutating func stopFall(requested: Float, achieved: Float, dt: Float) {
        guard verticalVelocity < 0, requested < 0, dt > 0, achieved > requested / 2 else {
            return
        }
        verticalVelocity = min(achieved, 0) / dt
    }

    /// A character in the air for over a second that never dropped below its highest
    /// point stands where it is, until it jumps or moves 64 units away.
    mutating func holdWedged(dt: Float) -> Bool {
        if let anchor = wedgedAt {
            let moved = simd_length(feetPosition - anchor)
            guard verticalVelocity <= 0, moved <= Self.wedgedRelease else {
                wedgedAt = nil
                return false
            }
            verticalVelocity = 0
            isGrounded = true
            groundNormal = SIMD3(0, 0, 1)
            return true
        }
        guard
            !isGrounded, verticalVelocity <= 0,
            let peak = fallPeakZ, peak - feetPosition.z < Self.wedgedDrop
        else {
            secondsWedged = 0
            return false
        }
        secondsWedged += dt
        guard secondsWedged > Self.wedgedSeconds else { return false }
        secondsWedged = 0
        wedgedAt = feetPosition
        verticalVelocity = 0
        isGrounded = true
        groundNormal = SIMD3(0, 0, 1)
        return true
    }
}
