// ShoutPackageAim: how well the actor must face the target, by the weapon in its hand.

import OpenSkyAIPackages
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
import OpenSkyGameData
import simd
import Testing

struct ShoutPackageAimTests {
    private static func stance(
        weapon: SIMD3<Float>? = nil, isFlying: Bool = false
    ) -> ShoutStance {
        ShoutStance(feet: .zero, yaw: 0, height: 128, isFlying: isFlying, aimedWeapon: weapon)
    }

    private static func target(
        degrees: Float, height: Float = 0, isDead: Bool = false
    ) -> ShoutTarget {
        let angle = degrees * .pi / 180
        let position = SIMD3(cos(angle), sin(angle), 0) * 1000
        return ShoutTarget(
            position: position, aim: position + SIMD3(0, 0, height), isDeadActor: isDead
        )
    }

    @Test func withoutAnAimedWeaponOnlyTheYawCounts() {
        let stance = Self.stance()
        #expect(ShoutPackageAim.faces(stance, target: Self.target(degrees: 34, height: 900)))
        #expect(!ShoutPackageAim.faces(stance, target: Self.target(degrees: 36)))
        #expect(ShoutPackageAim.faces(stance, target: Self.target(degrees: 69, isDead: true)))
        #expect(!ShoutPackageAim.faces(stance, target: Self.target(degrees: 71, isDead: true)))
    }

    /// The pitch turns about a point 96 units up, so a weapon at that height always agrees.
    @Test func anAimedWeaponNeedsBothAnglesWithinHalfTheTolerance() {
        let stance = Self.stance(weapon: SIMD3(0, 0, 96))
        #expect(ShoutPackageAim.faces(stance, target: Self.target(degrees: 2, height: 500)))
        #expect(!ShoutPackageAim.faces(stance, target: Self.target(degrees: 3)))
        #expect(ShoutPackageAim.faces(
            stance, target: Self.target(degrees: 3), toleranceDegrees: 8
        ))
        let low = Self.stance(weapon: SIMD3(0, 0, 20))
        #expect(!ShoutPackageAim.faces(low, target: Self.target(degrees: 0, height: 96)))
    }

    @Test func aFlyingBodyStaysLevel() {
        let above = Self.target(degrees: 0, height: 500)
        #expect(Self.stance(isFlying: true).pitch(toward: above.aim) == 0)
        #expect(!ShoutPackageAim.faces(
            Self.stance(weapon: SIMD3(0, 0, 96), isFlying: true), target: above
        ))
    }

    @Test func theToleranceIsASetting() throws {
        let store = try GameSettingFixture.store(["fAIShoutToleranceDegrees": .float(8)])
        #expect(ShoutPackageAim.toleranceDegrees(store: store) == 8)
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
