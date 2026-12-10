// ShoutPackageAim: the actor shouts once it faces the target within 5 degrees.

import OpenSkyAIPackages
import Testing

struct ShoutPackageAimTests {
    @Test func anActorFacingTheTargetWithinFiveDegreesShouts() {
        #expect(ShoutPackageAim.faces(yaw: 0, from: .zero, to: [100, 5, 0]))
        #expect(!ShoutPackageAim.faces(yaw: 0, from: .zero, to: [100, 20, 0]))
    }

    /// Hold When Blocked: a nearer actor within 10° of the body heading blocks; one off to
    /// the side, or beyond the target, does not.
    @Test func aNearerActorInTheLineBlocksTheShout() {
        let shouter = (feet: SIMD3<Float>(0, 0, 0), yaw: Float(0))
        let target = SIMD3<Float>(1000, 0, 0)
        #expect(ShoutPackageAim.isBlocked(shouter: shouter, target: target, others: [[500, 50, 0]]))
        #expect(!ShoutPackageAim.isBlocked(
            shouter: shouter, target: target, others: [[500, 200, 0]]
        ))
        #expect(!ShoutPackageAim.isBlocked(
            shouter: shouter, target: target, others: [[1500, 0, 0]]
        ))
    }

    @Test func theErrorWrapsAroundAFullTurn() {
        let error = ShoutPackageAim.facingError(yaw: 2 * .pi, from: .zero, to: [-100, 0, 0])
        #expect(abs(error - .pi) < 0.0001)
    }
}
