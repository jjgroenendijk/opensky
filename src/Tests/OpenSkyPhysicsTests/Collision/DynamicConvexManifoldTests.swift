// Body against body contacts: two hulls meet by face clipping or at crossed edges,
// two capsules at their closest points, and a tall stack rests still.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct DynamicConvexManifoldTests {
    private static func pair(_ first: DynamicBody, _ second: DynamicBody) -> [DynamicContact] {
        DynamicBodyContacts.pairContacts(
            first: DynamicPairBody(body: first, index: 0),
            second: DynamicPairBody(body: second, index: 1)
        )
    }

    @Test
    func aBoxOnABoxTouchesAtTheFourCornersOfTheSmallerFace() {
        let lower = DynamicBodyScene.cube(key: .generated(1), center: .zero, half: 20)
        let upper = DynamicBodyScene.cube(
            key: .generated(2), center: SIMD3(3, -2, 29.5), half: 10
        )
        let contacts = Self.pair(lower, upper)
        #expect(contacts.count == 4)
        for contact in contacts {
            #expect(contact.normal.z > 0.99, "the lower box's top face gives the normal")
            #expect(contact.body == 1, "the upper box is pushed")
            #expect(abs(contact.point.z - 20) < 0.01, "points lie on the top face")
            #expect(abs(contact.depth - (DynamicBody.contactMargin + 0.5)) < 0.01)
        }
        let xs = Set(contacts.map { Int($0.point.x.rounded()) })
        #expect(xs == [-7, 13], "the upper box's corners, clipped to nothing")
    }

    /// Seen along one of its edges a box shows four corners, and those four reach as
    /// far as all eight along any axis square to that edge.
    @Test
    func aBoxOutlineAlongAnEdgeReachesAsFarAsTheWholeBox() throws {
        let box = DynamicBodyScene.cube(key: .generated(1), center: SIMD3(4, 5, 6), half: 10)
        let topology = try #require(box.definition.hullTopologies[0])
        guard case let .hull(points, planes) = box.definition.volumes[0] else {
            Issue.record("the cube is a hull")
            return
        }
        let hull = DynamicPosedHull(
            points: points, planes: planes, topology: topology,
            position: box.position, orientation: simd_quatf(angle: 0.7, axis: SIMD3(0, 0, 1))
        )
        #expect(topology.edgeDirections.count == 3)
        for (edge, direction) in hull.edgeDirections.enumerated() {
            #expect(topology.outlines[edge].count == 4)
            for other in [SIMD3<Float>(1, 0.3, 0.2), SIMD3(-0.4, 1, 0.1), SIMD3(0.2, -0.5, 1)] {
                let cross = simd_cross(direction, other)
                guard simd_length(cross) > 1e-3 else { continue }
                let axis = simd_normalize(cross)
                let high = hull.farthest(along: axis, outlineOf: edge).height
                let low = -hull.farthest(along: -axis, outlineOf: edge).height
                #expect(abs(high - hull.highest(along: axis)) < 1e-3)
                #expect(abs(low - hull.lowest(along: axis)) < 1e-3)
            }
        }
    }

    /// The manifold skips edge axes that cannot win, so it is checked against a search
    /// that measures every axis over every point.
    @Test
    func turnedBoxesMeetOnTheAxisThatSeparatesMost() throws {
        var random = SplitMix64(seed: 11)
        var counts = (apart: 0, faces: 0, edges: 0)
        for _ in 0 ..< 400 {
            let first = try Self.turnedHull(at: .zero, using: &random)
            let offset = SIMD3<Float>.random(in: -24 ... 24, using: &random)
            let second = try Self.turnedHull(at: offset, using: &random)
            let margin: Float = 0.5
            let face = max(
                Self.separation(along: first.planes.map(\.normal), from: first, to: second),
                Self.separation(along: second.planes.map { -$0.normal }, from: first, to: second)
            )
            let crossed = first.edgeDirections.flatMap { edge in
                second.edgeDirections.map { simd_cross(edge, $0) }
            }
            .filter { simd_length($0) > 1e-3 }.map { simd_normalize($0) }
            .map { simd_dot($0, second.centre - first.centre) < 0 ? -$0 : $0 }
            let edge = Self.separation(along: crossed, from: first, to: second)
            let manifold = DynamicConvexManifold.manifold(
                first: first, second: second, margin: margin
            )
            let winner = edge > face + DynamicConvexManifold.edgePreference ? edge : face
            // Rounding decides a tie, so near ties are left out.
            guard
                abs(max(edge, face) - margin) > 0.01,
                abs(edge - face - DynamicConvexManifold.edgePreference) > 0.01
            else { continue }
            if max(edge, face) > margin {
                #expect(manifold == nil)
                counts.apart += 1
            } else if winner == edge {
                let point = try #require(manifold?.points.first)
                #expect(abs(point.separation - edge) < 0.01)
                counts.edges += 1
            } else {
                #expect(manifold?.points.allSatisfy { $0.separation >= face - 0.01 } ?? true)
                counts.faces += 1
            }
        }
        #expect(counts.apart > 20 && counts.faces > 20 && counts.edges > 20)
    }

    private static func separation(
        along axes: [SIMD3<Float>], from first: DynamicPosedHull, to second: DynamicPosedHull
    ) -> Float {
        axes.map { second.lowest(along: $0) - first.highest(along: $0) }
            .max() ?? -.greatestFiniteMagnitude
    }

    private static func turnedHull(
        at position: SIMD3<Float>, using random: inout SplitMix64
    ) throws -> DynamicPosedHull {
        let box = DynamicBodyScene.cube(key: .generated(1), center: .zero, half: 10)
        let topology = try #require(box.definition.hullTopologies[0])
        guard case let .hull(points, planes) = box.definition.volumes[0] else {
            throw CancellationError()
        }
        let axis = SIMD3<Float>.random(in: -1 ... 1, using: &random) + SIMD3(0, 0, 1.01)
        return DynamicPosedHull(
            points: points, planes: planes, topology: topology, position: position,
            orientation: simd_quatf(
                angle: .random(in: 0 ... 3, using: &random), axis: simd_normalize(axis)
            )
        )
    }

    @Test
    func aBoxHangingOverAnEdgeIsClippedToTheLowerFace() {
        let lower = DynamicBodyScene.cube(key: .generated(1), center: .zero, half: 20)
        let upper = DynamicBodyScene.cube(
            key: .generated(2), center: SIMD3(25, 0, 29.5), half: 10
        )
        let contacts = Self.pair(lower, upper)
        #expect(contacts.count == 4)
        #expect(contacts.allSatisfy { $0.point.x <= 20.001 && $0.point.x >= 14.999 })
    }

    @Test
    func crossedEdgesTouchAtOnePoint() throws {
        let tilt = simd_quatf(angle: .pi / 4, axis: SIMD3(1, 0, 0))
        let lower = DynamicBodyScene.cube(
            key: .generated(1), center: .zero, half: 10, orientation: tilt
        )
        let spin = simd_quatf(angle: .pi / 4, axis: SIMD3(0, 1, 0))
        let edgeHeight = 10 * Float(2).squareRoot()
        let upper = DynamicBodyScene.cube(
            key: .generated(2), center: SIMD3(0, 0, 2 * edgeHeight - 0.5), half: 10,
            orientation: spin
        )
        let contacts = Self.pair(lower, upper)
        let contact = try #require(contacts.first)
        #expect(contacts.count == 1)
        #expect(contact.normal.z > 0.99)
        #expect(simd_length(contact.point - SIMD3(0, 0, edgeHeight)) < 0.5)
    }

    @Test
    func separatedBoxesDoNotTouch() {
        let lower = DynamicBodyScene.cube(key: .generated(1), center: .zero, half: 10)
        let upper = DynamicBodyScene.cube(key: .generated(2), center: SIMD3(0, 0, 25), half: 10)
        #expect(Self.pair(lower, upper).isEmpty)
    }

    @Test
    func crossedCapsulesTouchAtTheirClosestPoints() throws {
        let definition = { (axis: SIMD3<Float>) in
            DynamicBodyDefinition(
                volumes: [.radial(first: -axis * 20, second: axis * 20, radius: 3)], mass: 5
            )
        }
        let lower = DynamicBody(
            key: .generated(1), reference: FormID(0x100), cell: .interior(FormID(0x10)),
            definition: definition(SIMD3(1, 0, 0)), originPosition: .zero,
            orientation: .identityRotation
        )
        let upper = DynamicBody(
            key: .generated(2), reference: FormID(0x101), cell: .interior(FormID(0x10)),
            definition: definition(SIMD3(0, 1, 0)), originPosition: SIMD3(5, 3, 5.5),
            orientation: .identityRotation
        )
        let contacts = Self.pair(lower, upper)
        let contact = try #require(contacts.first)
        #expect(contacts.count == 1)
        #expect(contact.normal.z < -0.99, "the lower capsule is pushed down")
        #expect(simd_length(contact.point - SIMD3(5, 0, 2.5)) < 0.01)
    }

    @Test
    func aStackOfFiveBoxesRestsStill() {
        let world = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        var bodies: [DynamicBody] = []
        for level in 0 ..< 5 {
            let height: Float = 10 + Float(level) * 20.5
            bodies.append(DynamicBodyScene.cube(
                key: .generated(UInt64(level + 1)), center: SIMD3(0, 0, height),
                half: 10, mass: 10
            ))
        }
        DynamicBodyScene.run(bodies: &bodies, world: world, steps: 600)
        // A resting contact keeps the margin less the slop between the boxes. The first
        // substep has no impulses to start from, so the top box may shift a little.
        let gap = DynamicBody.contactMargin - DynamicBodySolver.penetrationSlop
        for (level, body) in bodies.enumerated() {
            let expected = 10 + Float(level) * (20 + gap)
            #expect(abs(body.position.z - expected) < 1, "level \(level) at \(body.position)")
            #expect(simd_length(body.position.xy) < 2, "level \(level) slid to \(body.position)")
        }
        let resting = bodies.allSatisfy(\.isSleeping)
        #expect(resting, "the stack never came to rest")
    }
}

extension SIMD3 where Scalar == Float {
    fileprivate var xy: SIMD2<Float> {
        SIMD2(x, y)
    }
}
