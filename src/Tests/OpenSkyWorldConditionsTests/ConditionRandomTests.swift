// The random stream conditions and package procedures draw from.

import OpenSkyConditions
import Testing

struct ConditionRandomTests {
    /// The top 24 bits of each draw, so a unit is in `0..<1` and a seed repeats it.
    @Test func aUnitDrawStaysBelowOneAndRepeatsForASeed() {
        var first = ConditionRandom(seed: 9)
        var second = ConditionRandom(seed: 9)
        let draws = (0 ..< 100).map { _ in first.unit() }
        #expect(draws.allSatisfy { $0 >= 0 && $0 < 1 })
        #expect(Set(draws).count > 90)
        #expect((0 ..< 100).map { _ in second.unit() } == draws)
    }
}
