// Quadratic keys play as a cubic curve through their tangents
// (docs/skyrim/formats/nif-sequences.md#interpolators).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFQuadraticKeyTests {
    private typealias Key = NIFKey<Float>

    private static func key(
        _ time: Float, _ value: Float, arriving: Float = 0, leaving: Float = 0
    ) -> Key {
        Key(
            time: time, value: value,
            tangents: NIFKeyTangents(arriving: arriving, leaving: leaving)
        )
    }

    private static func isClose(_ value: Float?, _ expected: Float) -> Bool {
        value.map { abs($0 - expected) < 1e-4 } ?? false
    }

    @Test func aFlatTangentEasesInAndOut() {
        let keys = [Self.key(0, 0), Self.key(1, 10)]
        #expect(Self.isClose(NIFKeySampler.float(keys, at: 0.25), 1.5625))
        #expect(Self.isClose(NIFKeySampler.float(keys, at: 0.5), 5))
        #expect(NIFKeySampler.float(keys, at: 0) == 0)
        #expect(NIFKeySampler.float(keys, at: 2) == 10)
    }

    /// Tangents equal to the span's change give a straight line, whatever its length in time.
    @Test func aTangentIsTheChangeOverItsSpan() {
        let keys = [Self.key(0, 0, leaving: 10), Self.key(4, 10, arriving: 10)]
        #expect(Self.isClose(NIFKeySampler.float(keys, at: 1), 2.5))
        let steep = [Self.key(0, 0, leaving: 8), Self.key(4, 0)]
        #expect(Self.isClose(NIFKeySampler.float(steep, at: 2), 1))
        let falling = [Self.key(0, 0), Self.key(4, 0, arriving: 8)]
        #expect(Self.isClose(NIFKeySampler.float(falling, at: 2), -1))
    }

    @Test func keysWithoutTangentsStayStraight() {
        let keys = [Key(time: 0, value: 0), Key(time: 1, value: 10)]
        #expect(NIFKeySampler.float(keys, at: 0.25) == 2.5)
        #expect(NIFKeySampler.float([keys[0], Self.key(1, 10)], at: 0.25) == 2.5)
    }

    /// The first tangent on disk is the arriving one.
    @Test func theFileGivesTheArrivingTangentFirst() throws {
        var reader = BinaryReader(NIFBlockFixture.quadraticKeyGroup([
            .init(time: 0, value: [1], arriving: [2], leaving: [3]),
            .init(time: 1, value: [4], arriving: [5], leaving: [6])
        ]))
        let keys = try NIFTransformData.keyGroup(&reader) { try $0.readFloat32() }
        #expect(keys == [
            Self.key(0, 1, arriving: 2, leaving: 3), Self.key(1, 4, arriving: 5, leaving: 6)
        ])
        #expect(reader.bytesRemaining == 0)
    }

    /// The points stand still on the x axis at both ends, so the path bows along y.
    @Test(arguments: [UInt16(0), UInt16(0x10)])
    func aCameraPathCurvesBetweenItsPoints(flags: UInt16) throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiPathInterpolator", NIFBlockFixture.pathInterpolator(
                flags: flags, pathData: 1, percentData: 2
            )),
            .init("NiPosData", NIFBlockFixture.quadraticKeyGroup([
                .init(time: 0, value: [0, 0, 0], arriving: [0, 0, 0], leaving: [10, 8, 0]),
                .init(time: 1, value: [10, 0, 0], arriving: [10, -8, 0], leaving: [0, 0, 0])
            ])),
            .init("NiFloatData", NIFBlockFixture.keyGroup([(0, [0]), (2, [1])]))
        ]))
        let decoded = try NIFPath(interpolatorRef: 0, file: file)
        let position = try #require(decoded?.position(at: 1))
        #expect(simd_distance(position, SIMD3(5, 2, 0)) < 1e-4)
    }

    private static func point(
        _ time: Float, _ value: SIMD3<Float>, _ tangent: SIMD3<Float>? = nil
    ) -> NIFKey<SIMD3<Float>> {
        NIFKey(
            time: time, value: value,
            tangents: tangent.map { NIFKeyTangents(arriving: $0, leaving: $0) }
        )
    }

    /// A Hermite span between two points of a circle, whose arc is close to a quarter circle.
    @Test func aCurvedSegmentIsAsLongAsItsArc() {
        let turn = Float(4 * (2.0.squareRoot() - 1))
        let lengths = NIFPathLengths(points: [
            Self.point(0, [1, 0, 0], [0, turn, 0]), Self.point(1, [0, 1, 0], [-turn, 0, 0]),
            Self.point(2, [0, 4, 0])
        ])
        #expect(abs(lengths.length(of: 0) - .pi / 2) < 0.001)
        #expect(Self.isClose(lengths.length(of: 1), 3))
        #expect(Self.isClose(lengths.total, lengths.length(of: 0) + 3))
    }

    /// Both ends stand still, so the curve moves fastest in its middle. A quarter of the
    /// length is reached later than a quarter of the curve.
    @Test func equalFractionsCoverEqualDistances() throws {
        let points = [Self.point(0, .zero, .zero), Self.point(9, [100, 0, 0], .zero)]
        let lengths = NIFPathLengths(points: points)
        #expect(abs(lengths.total - 100) < 0.01)
        for fraction in [Float(0), 0.1, 0.25, 0.5, 0.9, 1] {
            let place = try #require(lengths.place(atFraction: fraction, of: points))
            let reached = NIFKeySampler.between(points[0], points[1], place.local)
            #expect(abs(reached.x - 100 * fraction) < 0.2)
        }
        let quarter = try #require(lengths.place(atFraction: 0.25, of: points))
        #expect(quarter.local > 0.3)
    }

    @Test func aPathWithoutLengthOrSegmentsStaysAtItsFirstPoint() {
        let still = [Self.point(0, .one), Self.point(1, .one)]
        #expect(NIFPathLengths(points: still).place(atFraction: 0.5, of: still)?.local == 0)
        #expect(NIFPathLengths(points: [still[0]]).place(atFraction: 0.5, of: still) == nil)
    }

    @Test(arguments: [
        (Float(0), Float(0)), (0.4, 0.4), (1, 1), (1.25, 0.25), (2, 0), (-0.25, 0.75), (-1, 1)
    ])
    func aPercentOutsideThePathWraps(percent: Float, expected: Float) {
        #expect(Self.isClose(NIFPath.wrapped(percent), expected))
    }

    /// Without constant velocity the percent is a point time, held at the last point.
    @Test func thePercentIsAPointTimeWithoutConstantVelocity() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiPathInterpolator", NIFBlockFixture.pathInterpolator(
                flags: 0, pathData: 1, percentData: 2
            )),
            .init("NiPosData", NIFBlockFixture.keyGroup([(1, [0, 0, 0]), (3, [10, 0, 0])])),
            .init("NiFloatData", NIFBlockFixture.keyGroup([(0, [0]), (5, [5])]))
        ]))
        let decoded = try NIFPath(interpolatorRef: 0, file: file)
        let path = try #require(decoded)
        #expect(path.position(at: 0.5) == .zero)
        #expect(Self.isClose(path.position(at: 2)?.x, 5))
        #expect(path.position(at: 4) == SIMD3(10, 0, 0))
    }

    @Test func aStraightenedCurveKeepsItsShapeForALinearSampler() {
        let zero = SIMD3<Float>.zero
        let flat = NIFKeyTangents(arriving: zero, leaving: zero)
        let keys = [
            NIFKey(time: 0, value: zero, tangents: flat),
            NIFKey(time: 1, value: SIMD3<Float>(10, 0, 0), tangents: flat)
        ]
        let straight = NIFKeySampler.straightened(keys)
        #expect(straight.count == NIFKeySampler.curvePieces + 1)
        #expect(straight.allSatisfy { $0.tangents == nil })
        #expect(Self.isClose(NIFKeySampler.vector(straight, at: 0.25)?.x, 1.5625))
        let linear = keys.map { NIFKey(time: $0.time, value: $0.value) }
        #expect(NIFKeySampler.straightened(linear) == linear)
    }
}
