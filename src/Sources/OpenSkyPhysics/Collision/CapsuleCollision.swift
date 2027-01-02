// Character-capsule narrowphase + iterative collide-and-slide response.
// Shapes are engine-facing values from StaticCollisionWorld; no NIF disk
// layout leaks into movement.

public import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import simd

nonisolated private func capsuleResponseNormal(
    _ normal: SIMD3<Float>,
    motion: SIMD3<Float>
) -> SIMD3<Float> {
    let minimumUp = cosf(MatrixMath.radians(fromDegrees: PhysicsStep.maximumSlopeDegrees))
    let isVertical = simd_length_squared(SIMD2(motion.x, motion.y)) <= Float.ulpOfOne
    // A floor pushes a vertical move straight back up, scaled to clear the same depth;
    // the slope normal would add a small downhill step every frame.
    if isVertical, normal.z >= minimumUp {
        return SIMD3(0, 0, 1 / normal.z)
    }
    guard
        normal.z > 0,
        normal.z < minimumUp,
        !isVertical || motion.z == 0
    else { return normal }
    let horizontal = SIMD3<Float>(normal.x, normal.y, 0)
    let length = simd_length(horizontal)
    return length > Float.ulpOfOne ? horizontal / length : normal
}

nonisolated extension CapsuleWorldCollider {
    /// Whether the body at `feet` reaches into a shape by more than a resting contact does.
    public func overlaps(at feet: SIMD3<Float>, query: CandidateQuery) -> Bool {
        let shapes = query(contactBounds(at: feet))
        guard !shapes.isEmpty else { return false }
        return contacts(at: feet, motion: .zero, shapes: shapes)
            .contains { $0.depth > Self.contactTolerance }
    }
}

nonisolated public struct CapsuleWorldCollider: Sendable {
    public typealias CandidateQuery = (ModelBounds) -> [StaticCollisionShape]

    static let contactTolerance: Float = 0.02
    private static let separationSlop: Float = 0.002
    private static let maximumIterations = 8

    /// The character's shape: one capsule, or a long body's three.
    public let parts: [BodyCapsule]
    /// Where the step rule's probe starts, from the feet.
    let probe: StepProbeOrigin
    /// Tells the steps among the steep contacts; nil finds walls only.
    public let stepRule: CapsuleStepRule?

    public func move(
        from start: SIMD3<Float>,
        displacement: SIMD3<Float>,
        query: CandidateQuery
    ) -> CapsuleMoveResult {
        let distance = simd_length(displacement)
        let thinnest = parts.map(\.radius).min() ?? 0
        let maximumSubmove = max(thinnest * 0.5, 1)
        let submoveCount = max(1, Int(ceilf(distance / maximumSubmove)))
        let submove = displacement / Float(submoveCount)
        var position = start
        var unresolved = false
        var last: SubmoveEnd?
        for _ in 0 ..< submoveCount {
            let destination = position + submove
            let bounds = contactBounds(at: position).union(contactBounds(at: destination))
            let shapes = query(bounds)
            var candidate = destination
            let end = solvePenetrations(position: &candidate, motion: submove, shapes: shapes)
            unresolved = end.isUnresolved || unresolved
            // The candidates cover the destination, not a place the response moved it to.
            last = candidate == destination ? end : nil
            position = candidate
        }
        let contacts = (last?.contacts ?? contacts(
            at: position,
            motion: displacement,
            shapes: query(contactBounds(at: position))
        )).filter { $0.depth >= -Self.contactTolerance }
        return CapsuleMoveResult(
            position: position,
            contacts: contacts,
            hasUnresolvedPenetration: unresolved
        )
    }

    func contacts(
        at feet: SIMD3<Float>,
        motion: SIMD3<Float>,
        shapes: [StaticCollisionShape]
    ) -> [CapsuleCollisionContact] {
        parts.flatMap { part in
            let placed = part.placed(at: feet)
            return shapes.flatMap { shape in
                contacts(part: placed, motion: motion, shape: shape).map { contact in
                    var named = contact.naming(shape)
                    named.isStep = stepRule?.isStep(
                        named, on: shape, feet: feet, probe: probe
                    ) ?? false
                    return named
                }
            }
        }
    }

    private func contacts(
        part: BodyCapsule,
        motion: SIMD3<Float>,
        shape: StaticCollisionShape
    ) -> [CapsuleCollisionContact] {
        switch shape.geometry {
        case let .triangleSoup(vertices, indices):
            return triangleContacts(
                part: part,
                motion: motion,
                mesh: (vertices, indices),
                transform: shape.transform,
                welding: shape.welding
            )
        case let .convexVertices(vertices, hullIndices):
            if let exit = ConvexExit.contact(
                of: part,
                in: (vertices, hullIndices),
                at: shape.transform
            ) {
                return [exit]
            }
            return triangleContacts(
                part: part,
                motion: motion,
                mesh: (vertices, hullIndices),
                transform: shape.transform
            )
        case let .box(halfExtents):
            let mesh = (CollisionBox.vertices(halfExtents), CollisionBox.indices)
            if let exit = ConvexExit.contact(of: part, in: mesh, at: shape.transform) {
                return [exit]
            }
            return triangleContacts(
                part: part,
                motion: motion,
                mesh: mesh,
                transform: shape.transform
            )
        case let .sphere(radius):
            let center = DynamicCollisionMath.transform(.zero, by: shape.transform)
            let scaledRadius = radius * DynamicCollisionMath.maximumScale(of: shape.transform)
            return sphereContact(
                part: part,
                motion: motion,
                center: center,
                radius: scaledRadius
            ).map { [$0] } ?? []
        case let .capsule(first, second, radius):
            let obstacle = (
                DynamicCollisionMath.transform(first, by: shape.transform),
                DynamicCollisionMath.transform(second, by: shape.transform)
            )
            return capsuleContact(
                part: part,
                motion: motion,
                obstacle: obstacle,
                radius: radius * DynamicCollisionMath.maximumScale(of: shape.transform)
            ).map { [$0] } ?? []
        }
    }

    private func triangleContacts(
        part: BodyCapsule,
        motion: SIMD3<Float>,
        mesh: (vertices: [SIMD3<Float>], indices: [UInt32]),
        transform: float4x4,
        welding: [NIFTriangleWelding] = []
    ) -> [CapsuleCollisionContact] {
        let (vertices, indices) = mesh
        var result: [CapsuleCollisionContact] = []
        // A triangle outside the segment's box grown by the contact reach cannot touch,
        // so the box test skips the exact test without changing any result.
        let reach = SIMD3<Float>(repeating: part.radius + Self.contactTolerance)
        let low = simd_min(part.first, part.second) - reach
        let high = simd_max(part.first, part.second) + reach
        for offset in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let first = DynamicCollisionMath.transform(
                vertices[Int(indices[offset])],
                by: transform
            )
            let second = DynamicCollisionMath.transform(
                vertices[Int(indices[offset + 1])],
                by: transform
            )
            let third = DynamicCollisionMath.transform(
                vertices[Int(indices[offset + 2])],
                by: transform
            )
            let lowest = simd_min(simd_min(first, second), third)
            let highest = simd_max(simd_max(first, second), third)
            guard all(lowest .<= high), all(highest .>= low) else { continue }
            let triangle = CollisionTriangle(first: first, second: second, third: third)
            guard
                let contact = triangleContact(
                    part: part,
                    motion: motion,
                    triangle: triangle,
                    welding: welding.isEmpty ? nil : welding[offset / 3]
                ) else { continue }
            result.append(contact)
        }
        return result
    }

    private func triangleContact(
        part: BodyCapsule,
        motion: SIMD3<Float>,
        triangle: CollisionTriangle,
        welding: NIFTriangleWelding?
    ) -> CapsuleCollisionContact? {
        let closest = Self.closestSegmentTriangle(part.segment, triangle)
        let delta = closest.segment - closest.surface
        let distance = simd_length(delta)
        guard distance <= part.radius + Self.contactTolerance else { return nil }
        if let welding, distance > Float.ulpOfOne {
            return Self.weldedContact(
                part: part, closest: closest, triangle: triangle, welding: welding
            )
        }
        let normal: SIMD3<Float>
        if distance > Float.ulpOfOne {
            normal = delta / distance
        } else {
            let raw = simd_cross(
                triangle.second - triangle.first,
                triangle.third - triangle.first
            )
            guard simd_length_squared(raw) > Float.ulpOfOne else { return nil }
            var oriented = simd_normalize(raw)
            let midpoint = (part.first + part.second) * 0.5
            let side = simd_dot(oriented, midpoint - triangle.first)
            if side < 0 || (abs(side) <= Self.contactTolerance && simd_dot(oriented, motion) > 0) {
                oriented = -oriented
            }
            normal = oriented
        }
        return CapsuleCollisionContact(normal: normal, depth: part.radius - distance)
            .touching(closest.surface, triangle: triangle)
    }

    private func sphereContact(
        part: BodyCapsule,
        motion: SIMD3<Float>,
        center: SIMD3<Float>,
        radius: Float
    ) -> CapsuleCollisionContact? {
        let point = Self.closestPoint(on: part.segment, to: center)
        return radialContact(
            capsulePoint: point,
            obstaclePoint: center,
            radii: (part.radius, radius),
            motion: motion
        )
    }

    private func capsuleContact(
        part: BodyCapsule,
        motion: SIMD3<Float>,
        obstacle: (SIMD3<Float>, SIMD3<Float>),
        radius: Float
    ) -> CapsuleCollisionContact? {
        let closest = Self.closestSegments(part.segment, obstacle)
        return radialContact(
            capsulePoint: closest.first,
            obstaclePoint: closest.second,
            radii: (part.radius, radius),
            motion: motion
        )
    }

    private func radialContact(
        capsulePoint: SIMD3<Float>,
        obstaclePoint: SIMD3<Float>,
        radii: (body: Float, obstacle: Float),
        motion: SIMD3<Float>
    ) -> CapsuleCollisionContact? {
        let combinedRadius = radii.body + radii.obstacle
        let delta = capsulePoint - obstaclePoint
        let distance = simd_length(delta)
        guard distance <= combinedRadius + Self.contactTolerance else { return nil }
        let normal: SIMD3<Float>
        if distance > Float.ulpOfOne {
            normal = delta / distance
        } else {
            let motionLength = simd_length(motion)
            normal = motionLength > Float.ulpOfOne ? -motion / motionLength : SIMD3(0, 0, 1)
        }
        return CapsuleCollisionContact(normal: normal, depth: combinedRadius - distance)
            .touching(obstaclePoint + normal * radii.obstacle)
    }
}

nonisolated extension CapsuleWorldCollider {
    init(parts: [BodyCapsule], probe: StepProbeOrigin) {
        self.parts = parts
        self.probe = probe
        stepRule = nil
    }

    public init(capsule: PlayerCapsule, stepRule: CapsuleStepRule? = nil) {
        parts = [BodyCapsule(capsule)]
        probe = StepProbeOrigin(capsule)
        self.stepRule = stepRule
    }

    /// A long body turned and tilted to `axes`, as one rigid shape.
    public init(longBody: LongBodyShape, axes: BodyAxes, stepRule: CapsuleStepRule? = nil) {
        parts = longBody.capsules(axes: axes)
        probe = longBody.probe(axes: axes)
        self.stepRule = stepRule
    }
}

nonisolated extension CapsuleWorldCollider {
    /// What a submove left: whether a body still overlaps, and the contacts at its end.
    private struct SubmoveEnd {
        let isUnresolved: Bool
        let contacts: [CapsuleCollisionContact]
    }

    private func solvePenetrations(
        position: inout SIMD3<Float>,
        motion: SIMD3<Float>,
        shapes: [StaticCollisionShape]
    ) -> SubmoveEnd {
        for _ in 0 ..< Self.maximumIterations {
            let allContacts = contacts(at: position, motion: motion, shapes: shapes)
            let eligible = allContacts.filter { $0.depth > Self.separationSlop }
            guard let contact = eligible.max(by: { $0.depth < $1.depth }) else {
                return SubmoveEnd(isUnresolved: false, contacts: allContacts)
            }
            position += capsuleResponseNormal(contact.normal, motion: motion)
                * (contact.depth + Self.separationSlop)
        }
        let left = contacts(at: position, motion: motion, shapes: shapes)
        return SubmoveEnd(
            isUnresolved: left.contains { $0.depth > Self.contactTolerance }, contacts: left
        )
    }

    func contactBounds(at feet: SIMD3<Float>) -> ModelBounds {
        let tolerance = SIMD3<Float>(repeating: Self.contactTolerance)
        let boxes = parts.map { $0.placed(at: feet).bounds }
        let bounds = boxes.dropFirst().reduce(boxes.first ?? ModelBounds(min: feet, max: feet)) {
            $0.union($1)
        }
        return ModelBounds(min: bounds.min - tolerance, max: bounds.max + tolerance)
    }

    /// Whether a thin capsule from `start` to `end` touches `triangle`.
    static func touches(
        _ triangle: CollisionTriangle, from start: SIMD3<Float>, to end: SIMD3<Float>,
        radius: Float
    ) -> Bool {
        let closest = closestSegmentTriangle((start, end), triangle)
        return simd_distance(closest.segment, closest.surface) <= radius
    }

    /// Whether a ray from `start` to `end` touches `shape`.
    static func touches(
        _ shape: StaticCollisionShape, from start: SIMD3<Float>, to end: SIMD3<Float>
    ) -> Bool {
        let line = CapsuleWorldCollider(capsule: .ball(radius: 0))
        let ray = BodyCapsule(first: start, second: end, radius: 0)
        return !line.contacts(part: ray, motion: end - start, shape: shape).isEmpty
    }

    static func closestSegmentTriangle(
        _ segment: (SIMD3<Float>, SIMD3<Float>),
        _ triangle: CollisionTriangle
    ) -> (segment: SIMD3<Float>, surface: SIMD3<Float>) {
        let direction = segment.1 - segment.0
        let normal = simd_cross(
            triangle.second - triangle.first,
            triangle.third - triangle.first
        )
        let denominator = simd_dot(normal, direction)
        if abs(denominator) > Float.ulpOfOne {
            let time = simd_dot(normal, triangle.first - segment.0) / denominator
            if time >= 0, time <= 1 {
                let point = segment.0 + direction * time
                if pointInTriangle(point, triangle) {
                    return (point, point)
                }
            }
        }

        var best = (segment.0, closestPoint(on: triangle, to: segment.0))
        var bestDistance = simd_distance_squared(best.0, best.1)
        let endpoint = closestPoint(on: triangle, to: segment.1)
        let endpointDistance = simd_distance_squared(segment.1, endpoint)
        if endpointDistance < bestDistance {
            best = (segment.1, endpoint)
            bestDistance = endpointDistance
        }
        let edges = [
            (triangle.first, triangle.second),
            (triangle.second, triangle.third),
            (triangle.third, triangle.first)
        ]
        for edge in edges {
            let pair = closestSegments(segment, edge)
            let distance = simd_distance_squared(pair.first, pair.second)
            if distance < bestDistance {
                best = pair
                bestDistance = distance
            }
        }
        return best
    }

    fileprivate static func pointInTriangle(
        _ point: SIMD3<Float>,
        _ triangle: CollisionTriangle
    ) -> Bool {
        let first = triangle.second - triangle.first
        let second = triangle.third - triangle.first
        let relative = point - triangle.first
        let firstFirst = simd_dot(first, first)
        let firstSecond = simd_dot(first, second)
        let secondSecond = simd_dot(second, second)
        let relativeFirst = simd_dot(relative, first)
        let relativeSecond = simd_dot(relative, second)
        let denominator = firstFirst * secondSecond - firstSecond * firstSecond
        guard abs(denominator) > Float.ulpOfOne else { return false }
        let u = (secondSecond * relativeFirst - firstSecond * relativeSecond) / denominator
        let v = (firstFirst * relativeSecond - firstSecond * relativeFirst) / denominator
        return u >= 0 && v >= 0 && u + v <= 1
    }

    public static func closestPoint(
        on triangle: CollisionTriangle,
        to point: SIMD3<Float>
    ) -> SIMD3<Float> {
        let vertexA = triangle.first
        let vertexB = triangle.second
        let vertexC = triangle.third
        let edgeAB = vertexB - vertexA
        let edgeAC = vertexC - vertexA
        let offsetA = point - vertexA
        let dotABOffsetA = simd_dot(edgeAB, offsetA)
        let dotACOffsetA = simd_dot(edgeAC, offsetA)
        if dotABOffsetA <= 0, dotACOffsetA <= 0 {
            return vertexA
        }
        let offsetB = point - vertexB
        let dotABOffsetB = simd_dot(edgeAB, offsetB)
        let dotACOffsetB = simd_dot(edgeAC, offsetB)
        if dotABOffsetB >= 0, dotACOffsetB <= dotABOffsetB {
            return vertexB
        }
        let vertexRegionC = dotABOffsetA * dotACOffsetB - dotABOffsetB * dotACOffsetA
        if vertexRegionC <= 0, dotABOffsetA >= 0, dotABOffsetB <= 0 {
            return vertexA + edgeAB * (dotABOffsetA / (dotABOffsetA - dotABOffsetB))
        }
        let offsetC = point - vertexC
        let dotABOffsetC = simd_dot(edgeAB, offsetC)
        let dotACOffsetC = simd_dot(edgeAC, offsetC)
        if dotACOffsetC >= 0, dotABOffsetC <= dotACOffsetC {
            return vertexC
        }
        let vertexRegionB = dotABOffsetC * dotACOffsetA - dotABOffsetA * dotACOffsetC
        if vertexRegionB <= 0, dotACOffsetA >= 0, dotACOffsetC <= 0 {
            return vertexA + edgeAC * (dotACOffsetA / (dotACOffsetA - dotACOffsetC))
        }
        let vertexRegionA = dotABOffsetB * dotACOffsetC - dotABOffsetC * dotACOffsetB
        let insideEdgeBC = vertexRegionA <= 0
            && dotACOffsetB - dotABOffsetB >= 0
            && dotABOffsetC - dotACOffsetC >= 0
        if insideEdgeBC {
            let edgeBC = vertexC - vertexB
            let weight = (dotACOffsetB - dotABOffsetB)
                / ((dotACOffsetB - dotABOffsetB) + (dotABOffsetC - dotACOffsetC))
            return vertexB + edgeBC * weight
        }
        let denominator = 1 / (vertexRegionA + vertexRegionB + vertexRegionC)
        return vertexA
            + edgeAB * (vertexRegionB * denominator)
            + edgeAC * (vertexRegionC * denominator)
    }

    fileprivate static func closestPoint(
        on segment: (SIMD3<Float>, SIMD3<Float>),
        to point: SIMD3<Float>
    ) -> SIMD3<Float> {
        let delta = segment.1 - segment.0
        let lengthSquared = simd_length_squared(delta)
        guard lengthSquared > Float.ulpOfOne else { return segment.0 }
        let time = max(0, min(1, simd_dot(point - segment.0, delta) / lengthSquared))
        return segment.0 + delta * time
    }

    fileprivate static func closestSegments(
        _ first: (SIMD3<Float>, SIMD3<Float>),
        _ second: (SIMD3<Float>, SIMD3<Float>)
    ) -> (first: SIMD3<Float>, second: SIMD3<Float>) {
        let d1 = first.1 - first.0
        let d2 = second.1 - second.0
        let offset = first.0 - second.0
        let firstLengthSquared = simd_dot(d1, d1)
        let secondLengthSquared = simd_dot(d2, d2)
        let secondOffsetDot = simd_dot(d2, offset)
        var firstTime: Float = 0
        var secondTime: Float = 0
        if firstLengthSquared <= Float.ulpOfOne {
            secondTime = secondLengthSquared > Float.ulpOfOne
                ? max(0, min(1, secondOffsetDot / secondLengthSquared)) : 0
        } else {
            let firstOffsetDot = simd_dot(d1, offset)
            if secondLengthSquared <= Float.ulpOfOne {
                firstTime = max(0, min(1, -firstOffsetDot / firstLengthSquared))
            } else {
                let directionsDot = simd_dot(d1, d2)
                let denominator = firstLengthSquared * secondLengthSquared
                    - directionsDot * directionsDot
                if abs(denominator) > Float.ulpOfOne {
                    firstTime = max(0, min(1, (
                        directionsDot * secondOffsetDot
                            - firstOffsetDot * secondLengthSquared
                    ) / denominator))
                }
                secondTime = (directionsDot * firstTime + secondOffsetDot)
                    / secondLengthSquared
                if secondTime < 0 {
                    secondTime = 0
                    firstTime = max(0, min(1, -firstOffsetDot / firstLengthSquared))
                } else if secondTime > 1 {
                    secondTime = 1
                    firstTime = max(0, min(1, (
                        directionsDot - firstOffsetDot
                    ) / firstLengthSquared))
                }
            }
        }
        return (first.0 + d1 * firstTime, second.0 + d2 * secondTime)
    }
}
