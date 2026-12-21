// A kneeling actor refills to its bleedout threshold over `fBleedoutRate` seconds.

import OpenSkyCombatInterface
import Testing

struct BleedoutRefillTests {
    /// A threshold of 30 points on 300 Health is a share of 0.1; at 15 s it comes back
    /// at 2 points, a share of 0.1 / 15, each second.
    @Test func theThresholdRefillsOverTheRate() {
        let settings = DeathSettings()
        #expect(abs(settings.bleedoutRefill(threshold: 0.1, delta: 1) - 0.1 / 15) < 1e-6)
        #expect(abs(settings.bleedoutRefill(threshold: 0.1, delta: 15) - 0.1) < 1e-6)
        #expect(settings.bleedoutRefill(threshold: 0.1, delta: 0) == 0)
        var instant = settings
        instant.bleedoutRefillSeconds = 0
        #expect(instant.bleedoutRefill(threshold: 0.1, delta: 1) == 0)
    }
}
