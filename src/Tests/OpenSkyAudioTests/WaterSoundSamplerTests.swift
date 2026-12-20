// The water sound's grid sampling and copy levels (docs/skyrim/formats/water.md#water-sound).

import Foundation
@testable import OpenSkyAudio
import simd
import Testing

struct WaterSoundSamplerTests {
    @Test func oneGridPointIsTestedPerFrameAcrossTheSquare() {
        var sampler = WaterSoundSampler()
        var tested: [SIMD2<Float>] = []
        for _ in 0 ..< 64 {
            _ = sampler.step(listener: .zero, radius: 3500) { point in
                tested.append(point)
                return nil
            }
        }
        #expect(tested.count == 64)
        #expect(tested.first == SIMD2(-3500, -3500))
        #expect(tested[1] == SIMD2(-2500, -3500))
        #expect(tested.last == SIMD2(3500, 3500))
    }

    @Test func wetPointsInReachPlaceTheSoundHalfWayToTheirAverage() throws {
        var sampler = WaterSoundSampler()
        // Every point is wet at height 0; only those within the radius stay.
        var counts: [Int] = []
        for _ in 0 ..< 64 {
            counts.append(sampler.step(listener: .zero, radius: 3500) { _ in 0 })
        }
        #expect(counts.max() == WaterSoundSampler.maximumPoints)
        #expect(sampler.points.allSatisfy { simd_length($0) <= 3500 })
        let position = try #require(sampler.position)
        #expect(position.z == 0)
    }

    @Test func noWetPointLeavesNoPlace() {
        var sampler = WaterSoundSampler()
        let count = sampler.step(listener: .zero, radius: 4000) { _ in nil }
        #expect(count == 0)
        #expect(sampler.position == nil)
    }

    @Test func theCopiesPlayAtTheirShareOfSixteen() {
        let single = WaterSoundSampler.levels(count: 4, hasFirstCopy: false)
        #expect(single.first == nil)
        #expect(single.second == 0.25)
        let both = WaterSoundSampler.levels(count: 4, hasFirstCopy: true)
        #expect(both.first == 0.75)
        #expect(abs(both.second - 0.25 * pow(10, -22 / 20)) < 0.0001)
    }
}
