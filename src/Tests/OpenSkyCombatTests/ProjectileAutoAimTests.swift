// The auto-aim box and window, the pick, the view cone, and the largest turn of a launched
// projectile (docs/skyrim/combat/assist.md#projectile-auto-aim).

@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

struct ProjectileAutoAimTests {
    private let forward = SIMD3<Float>(1, 0, 0)
    /// A vertical field of view whose half has a tangent of 0.4.
    private let view = ProjectileAimView(fovYRadians: 2 * atan(0.4))

    private func candidate(
        _ id: UInt32, at centre: SIMD3<Float>, halfWidth: Float = 0, radius: Float = 0
    ) -> ProjectileAimCandidate {
        ProjectileAimCandidate(
            key: .plugin(name: "test.esm", objectID: id), centre: centre,
            halfWidth: halfWidth, radius: radius
        )
    }

    private func pick(_ candidates: [ProjectileAimCandidate]) -> ProjectileAimCandidate? {
        ProjectileAutoAim.pick(candidates, from: .zero, forward: forward, view: view)
    }

    /// 1000 units away the screen reaches 400 units from the centre.
    @Test func theBoxIsNarrowSidewaysAndTallUpAndDown() throws {
        let actor = candidate(1, at: SIMD3(1000, 0, 0), halfWidth: 20, radius: 60)
        let box = try #require(ProjectileAutoAim.screenBox(
            of: actor, from: .zero, forward: forward, view: view
        ))
        #expect(simd_distance(box.low, SIMD2(-0.05, -0.15)) < 0.0001)
        #expect(simd_distance(box.high, SIMD2(0.05, 0.15)) < 0.0001)
        let wide = try #require(ProjectileAutoAim.screenBox(
            of: actor, from: .zero, forward: forward,
            view: ProjectileAimView(fovYRadians: view.fovYRadians, aspect: 2)
        ))
        #expect(abs(wide.high.x - 0.025) < 0.0001)
    }

    /// The page's example: a radius of 64 and a tangent of 0.4 give 160 units.
    @Test func anActorThatFillsTheScreenOrStandsBehindIsLeftOut() {
        #expect(pick([candidate(1, at: SIMD3(159, 0, 0), radius: 64)]) == nil)
        #expect(pick([candidate(1, at: SIMD3(161, 0, 0), radius: 64)]) != nil)
        #expect(pick([candidate(1, at: SIMD3(-500, 0, 0), radius: 64)]) == nil)
    }

    @Test func theBoxOnlyHasToOverlapTheWindow() {
        // The window reaches 12 units to each side at this distance.
        let beside = SIMD3<Float>(1000, 30, 0)
        #expect(pick([candidate(1, at: beside, halfWidth: 17)]) == nil)
        #expect(pick([candidate(1, at: beside, halfWidth: 19)]) != nil)
        #expect(pick([candidate(1, at: SIMD3(2000, 0, 0), radius: 20)]) == nil, "out of range")
    }

    /// The page's example: A has the offsets 0.01 and 0.10, and B has 0.04 and 0.05.
    @Test func theLaterOfTwoThatEachWinOneDirectionIsPicked() {
        let first = candidate(1, at: SIMD3(1000, 4, 40), halfWidth: 20, radius: 60)
        let second = candidate(2, at: SIMD3(1000, 16, 20), halfWidth: 20, radius: 60)
        #expect(pick([first, second]) == second)
        #expect(pick([second, first]) == first)
        let better = candidate(3, at: SIMD3(1000, 2, 10), halfWidth: 20, radius: 60)
        #expect(pick([better, first, second]) == better)
    }

    @Test func theViewConeIsFlatAndReaches95DegreesToEachSide() {
        func sees(_ degrees: Float) -> Bool {
            let angle = degrees * .pi / 180
            return ProjectileAutoAim.isInCone(
                SIMD3(cos(angle), sin(angle), 900) * 100, eyes: .zero, yaw: 0
            )
        }
        #expect(sees(0) && sees(94) && sees(-94))
        #expect(!sees(96) && !sees(-96) && !sees(180))
    }

    @Test func theLargestTurnDependsOnTheCamera() {
        #expect(ProjectileAutoAim.largestTurn(firstPerson: false) == 2)
        #expect(ProjectileAutoAim.largestTurn(firstPerson: true) == 1)
    }

    /// Sideways and up or down each have their own limit.
    @Test func theDirectionTurnsAtMostTheLimitOnEachAxis() {
        let target = direction(right: -3, up: -3)
        let turned = ProjectileAutoAim.turned(forward, toward: target, atMost: 1)
        #expect(simd_distance(turned, direction(right: -1, up: -1)) < 0.0001)
        #expect(simd_distance(ProjectileAutoAim.turned(forward, toward: target, atMost: 90), target)
            < 0.0001)
        #expect(ProjectileAutoAim.turned(forward, toward: .zero, atMost: 1) == forward)
    }

    private func direction(right: Float, up: Float) -> SIMD3<Float> {
        let yaw = -right * .pi / 180
        let pitch = up * .pi / 180
        return SIMD3(cos(yaw) * cos(pitch), sin(yaw) * cos(pitch), sin(pitch))
    }
}
