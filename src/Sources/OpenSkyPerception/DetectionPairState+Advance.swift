import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

extension DetectionPairState {
    /// The pair after a new check, `seconds` after the last one. The value is worked out
    /// from `inputs` alone; only the times and the last known position carry over.
    func checked(
        inputs: DetectionInputs,
        targetPosition: SIMD3<Float>,
        after seconds: Float,
        settings: DetectionSettings
    ) -> DetectionPairState {
        var updated = self
        updated.breakdown = DetectionFormula.breakdown(inputs: inputs, settings: settings)
        updated.distance = inputs.distance
        updated.hasLineOfSight = inputs.hasLineOfSight
        updated.isInViewCone = inputs.isInViewCone
        updated.state = updated.noticed
        if updated.isDetected {
            updated.secondsSinceDetected = 0
            updated.secondsSinceNoticed = 0
            updated.lastKnownPosition = targetPosition
            return updated
        }
        return updated.aged(by: seconds)
    }

    /// The pair after a check that found its two actors too far apart.
    func checkedOutOfRange(after seconds: Float) -> DetectionPairState {
        var updated = DetectionPairState()
        updated.secondsSinceDetected = secondsSinceDetected
        updated.secondsSinceNoticed = secondsSinceNoticed
        updated.lastKnownPosition = lastKnownPosition
        return updated.aged(by: seconds)
    }

    /// The pair with `seconds` more since its target was noticed.
    private func aged(by seconds: Float) -> DetectionPairState {
        var updated = self
        let passed = seconds.isFinite ? max(0, seconds) : 0
        updated.secondsSinceDetected += passed
        updated.secondsSinceNoticed += passed
        if updated.secondsSinceNoticed >= PerceptionRuntime.expireSeconds {
            updated.lastKnownPosition = nil
            updated.secondsSinceDetected = .infinity
            updated.secondsSinceNoticed = .infinity
        }
        return updated
    }

    /// The pair with a sound event or a projectile noticed at `place`: the value is 0.
    func hearing(at place: SIMD3<Float>) -> DetectionPairState {
        var pair = self
        pair.breakdown = DetectionBreakdown(
            soundFactor: breakdown.soundFactor, visualFactor: breakdown.visualFactor, value: 0
        )
        pair.state = .suspicious
        pair.secondsSinceNoticed = 0
        pair.lastKnownPosition = place
        return pair
    }

    /// The pair with its target detected outright and in line of sight, at `feet` if it is
    /// known.
    func revealed(at feet: SIMD3<Float>?) -> DetectionPairState {
        var pair = self
        pair.breakdown = DetectionBreakdown(
            soundFactor: breakdown.soundFactor, visualFactor: breakdown.visualFactor,
            value: PerceptionRuntime.revealedValue
        )
        pair.state = .detected
        pair.hasLineOfSight = true
        pair.secondsSinceDetected = 0
        pair.secondsSinceNoticed = 0
        pair.lastKnownPosition = feet ?? lastKnownPosition
        return pair
    }
}
