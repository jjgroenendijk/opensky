@testable import OpenSkyRendering
import Testing

struct MasterParticleEmittersTests {
    @Test func onlyTheNearestGroupedEmittersStayActive() {
        let groups: [UInt32?] = [7, nil, 7, 9, 7]
        let positions: [SIMD3<Float>] = [
            [300, 0, 0],
            [900, 0, 0],
            [100, 0, 0],
            [200, 0, 0],
            [400, 0, 0]
        ]
        let quiet = MasterParticleEmitters.quiet(
            groups: groups, positions: positions, viewer: .zero, limit: 2
        )
        #expect(quiet == [0, 4])
    }

    @Test func allEmitWithinTheLimit() {
        let quiet = MasterParticleEmitters.quiet(
            groups: Array(repeating: 1, count: 20),
            positions: Array(repeating: .zero, count: 20),
            viewer: .zero
        )
        #expect(quiet.isEmpty)
    }
}
