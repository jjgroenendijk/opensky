// The camera's graph events and the water walking speed read through the bridge.
// No game assets.

import OpenSkyGameData
@testable import OpenSkyPlayer
import Testing

struct LocomotionBridgeCameraEventTests {
    /// Only the camera's events are kept, each handed over once.
    @Test
    func theBridgeKeepsOnlyTheCameraEvents() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.noteCameraEvents([
            "FootLeft", "ZeroOutCameraPitch", "exitcartend", "BeginWeaponSheathe", "weaponDraw"
        ])
        #expect(bridge.drainCameraEvents()
            == ["ZeroOutCameraPitch", "exitcartend", "weaponDraw"])
        #expect(bridge.drainCameraEvents().isEmpty)
    }

    @Test
    func waterWalkingComesFromTheMovementSpeeds() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        #expect(!bridge.walksOnWater)
        bridge.movement.walksOnWater = true
        #expect(bridge.walksOnWater)
    }

    /// A mod's response files can give the pitch action to another event.
    @Test
    func aRenamedSeatEventReachesTheSeatedLook() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        bridge.graphEvents.changes = ["mypitch": "ZeroOutCameraPitch", "exitcartend": nil]
        bridge.noteCameraEvents(["MyPitch", "ExitCartEnd"])
        #expect(bridge.drainCameraEvents() == ["ZeroOutCameraPitch"])
    }
}
