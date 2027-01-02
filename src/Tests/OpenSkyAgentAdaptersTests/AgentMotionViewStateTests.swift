// The third-person camera values `state player` shows.

@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct AgentMotionViewStateTests {
    @Test func theViewStateShowsTheZoomAndTheOffset() {
        let motion = FakeSessionMotionPort()
        motion.thirdPersonZoom = 0.5
        motion.thirdPersonTargetZoom = 1
        motion.thirdPersonViewOffset = SIMD3(0, -300, 0)
        motion.thirdPersonTargetOffset = SIMD3(30, 0, -10)
        motion.freeTurn = FreeTurn(yaw: -.pi / 2)
        let state = AgentMotionAdapter.viewState(of: motion)
        #expect(state["pointOfView"] == [
            "keyHeld": .bool(false), "zoom": .init(Float(0.5)), "targetZoom": .init(Float(1)),
            "offset": .init(SIMD3<Float>(0, -300, 0)),
            "targetOffset": .init(SIMD3<Float>(30, 0, -10)),
            "freeTurn": ["yawDegrees": .init(Float(90)), "pitchDegrees": .init(Float(0))]
        ])
        #expect(state["riderLookLimits"] == .null)
    }
}
