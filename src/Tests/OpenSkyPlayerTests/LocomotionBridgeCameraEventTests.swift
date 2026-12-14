// The seated look's graph events and the water walking speed read through the bridge.
// No game assets.

import OpenSkyGameData
@testable import OpenSkyPlayer
import Testing

struct LocomotionBridgeCameraEventTests {
    /// Only the seated look's events are kept, each handed over once.
    @Test
    func theBridgeKeepsOnlyTheSeatedLookEvents() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.noteCameraEvents(["FootLeft", "ZeroOutCameraPitch", "exitcartend"])
        #expect(bridge.drainCameraEvents() == ["ZeroOutCameraPitch", "exitcartend"])
        #expect(bridge.drainCameraEvents().isEmpty)
    }

    @Test
    func waterWalkingComesFromTheMovementSpeeds() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        #expect(!bridge.walksOnWater)
        bridge.movement.walksOnWater = true
        #expect(bridge.walksOnWater)
    }
}
