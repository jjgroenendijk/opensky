// The shader values of one posed model copy while a sequence runs and after a reset.

import OpenSkyFormatsCore
import OpenSkyRenderResources
import simd
import Testing

struct SequenceMaterialDriveTests {
    /// A copy that a new effect takes over must not keep the glow of the last one.
    @Test func aResetForgetsTheRunningValues() throws {
        let clock = ControllerClock(
            cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
        )
        let glow = SequenceMaterialTrack(sequence: "Glow", slot: 2, track: MaterialAnimation.Track(
            target: .emissiveMultiple, clock: clock,
            times: [0, 1], values: [SIMD3(1, 0, 0), SIMD3(3, 0, 0)]
        ))
        let drive = try #require(SequenceMaterialDrive(tracks: [glow]))
        drive.play([RunningSequence(name: "Glow", seconds: 0.5, weight: 1)])
        #expect(drive.values(ofSlot: 2)[.emissiveMultiple]?.x == 2)
        drive.reset()
        #expect(drive.values(ofSlot: 2).isEmpty)
    }
}
