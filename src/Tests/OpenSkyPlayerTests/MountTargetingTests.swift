// Which actors a dragon rider can lock: the range and the order.

import OpenSkyPlayer
import Testing

struct MountTargetingTests {
    @Test
    func theRangeIsFlatAndTheOrderCountsTheHeight() {
        let actors: [(key: Int, feet: SIMD3<Float>)] = [
            (1, SIMD3(7000, 0, 0)), (2, SIMD3(0, 100, 9000)), (3, SIMD3(0, 7600, 0)),
            (4, SIMD3(-3000, 0, 0))
        ]
        #expect(MountTargeting.lockOrder(of: actors, around: .zero) == [4, 1, 2])
        #expect(MountTargeting.lockOrder(of: actors, around: SIMD3(0, 7600, 0)) == [3, 2])
    }
}
