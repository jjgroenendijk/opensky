@testable import OpenSkyRendering
import Testing

struct MasterParticleEmittersTests {
    private static func emitters(
        _ group: UInt32, at distances: [Float], limit: Int?
    ) -> [MasterParticleEmitters.Emitter] {
        distances.map { .init(group: group, position: SIMD3($0, 0, 0), stepLimit: limit) }
    }

    /// Four spark nodes and a limit of three: the nearest three give three quarters each.
    @Test func overTheStepLimitTheNearestShareTheBirths() {
        let shares = MasterParticleEmitters.shares(
            Self.emitters(5, at: [300, 100, 400, 200], limit: 3), viewer: .zero
        )
        #expect(shares == [0.75, 0.75, 0, 0.75])
    }

    @Test func withinTheLimitEveryEmitterGivesAll() {
        let emitters = Self.emitters(5, at: [1, 2, 3], limit: 3)
            + Self.emitters(34, at: [1, 2, 3], limit: 8)
            + [.init(group: nil, position: .zero)]
        let shares = MasterParticleEmitters.shares(emitters, viewer: .zero)
        #expect(shares == Array(repeating: 1, count: 7), "each group has its own limit")
    }

    @Test func atMostTwentyAreActive() {
        let shares = MasterParticleEmitters.shares(
            Self.emitters(1, at: (0 ..< 25).map(Float.init), limit: nil), viewer: .zero
        )
        #expect(shares.count { $0 == 1 } == MasterParticleEmitters.activeLimit)
        #expect(shares.suffix(5) == [0, 0, 0, 0, 0])
    }

    /// The particle limit counts for the whole world, not per node.
    @Test func aFullGroupGivesNoBirths() {
        var emitters = Self.emitters(5, at: [1, 2], limit: 3)
        for index in emitters.indices {
            emitters[index].live = 20
            emitters[index].capacity = 40
        }
        #expect(MasterParticleEmitters.shares(emitters, viewer: .zero) == [0, 0])
        emitters[0].live = 19
        #expect(MasterParticleEmitters.shares(emitters, viewer: .zero) == [1, 1])
    }
}
