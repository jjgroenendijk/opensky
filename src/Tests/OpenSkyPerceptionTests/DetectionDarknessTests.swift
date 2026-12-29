// When it is dark enough for a torch or a light spell
// (docs/skyrim/combat/equipment.md#scores).

import OpenSkyPerception
import simd
import Testing

struct DetectionDarknessTests {
    @Test func theNightLimitIsTwiceTheDayLimit() {
        func isDark(_ channel: Float, hour: Float, eye: Bool = false) -> Bool {
            DetectionDarkness.isDarkOutdoors(
                ambient: SIMD3(repeating: channel), hour: hour, hasNightEye: eye
            )
        }
        #expect(isDark(0.3, hour: 21))
        #expect(isDark(0.3, hour: 5))
        #expect(!isDark(0.3, hour: 12))
        #expect(!isDark(0.3, hour: 20), "the night starts after 20")
        #expect(isDark(0.1, hour: 12))
        #expect(!isDark(0.5, hour: 21))
        #expect(isDark(1, hour: 12, eye: true))
    }

    @Test func aRoomIsDarkBelowFortyPoints() {
        #expect(DetectionDarkness.isDarkIndoors(level: 39, hasNightEye: false))
        #expect(!DetectionDarkness.isDarkIndoors(level: 40, hasNightEye: false))
        #expect(DetectionDarkness.isDarkIndoors(level: 42, hasNightEye: true))
        #expect(!DetectionDarkness.isDarkIndoors(level: 500, hasNightEye: true))
    }
}
