// ShoutPackageAim: the actor shouts once it faces the target within 5 degrees.

import OpenSkyAIPackages
import Testing

struct ShoutPackageAimTests {
    @Test func anActorFacingTheTargetWithinFiveDegreesShouts() {
        #expect(ShoutPackageAim.faces(yaw: 0, from: .zero, to: [100, 5, 0]))
        #expect(!ShoutPackageAim.faces(yaw: 0, from: .zero, to: [100, 20, 0]))
    }

    @Test func theErrorWrapsAroundAFullTurn() {
        let error = ShoutPackageAim.facingError(yaw: 2 * .pi, from: .zero, to: [-100, 0, 0])
        #expect(abs(error - .pi) < 0.0001)
    }
}
