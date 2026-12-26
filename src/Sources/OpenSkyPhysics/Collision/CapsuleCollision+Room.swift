// Whether a body has room at a place, and whether anything stops it on a straight way. It moves
// nothing.

import OpenSkyFormatsCore
import simd

nonisolated extension CapsuleWorldCollider {
    /// The same body, wider by `reach` on every side.
    func grown(by reach: Float) -> CapsuleWorldCollider {
        CapsuleWorldCollider(
            parts: parts.map {
                BodyCapsule(first: $0.first, second: $0.second, radius: $0.radius + reach)
            },
            probe: probe
        )
    }

    /// How deep the body reaches into the shape it overlaps most, with its feet at `feet`.
    /// 0 when it touches nothing.
    public func deepestOverlap(at feet: SIMD3<Float>, query: CandidateQuery) -> Float {
        contacts(at: feet, motion: .zero, shapes: query(contactBounds(at: feet)))
            .map(\.depth).reduce(0, max)
    }

    /// Whether a surface against the direction of travel stops the body on the straight way.
    /// One that it slides along or moves away from does not.
    public func isStopped(
        from start: SIMD3<Float>, displacement: SIMD3<Float>, query: CandidateQuery
    ) -> Bool {
        let distance = simd_length(displacement)
        guard distance > Float.ulpOfOne else { return false }
        let direction = displacement / distance
        let shapes = query(contactBounds(at: start).union(contactBounds(at: start + displacement)))
        guard !shapes.isEmpty else { return false }
        let thinnest = parts.map(\.radius).min() ?? 0
        let steps = max(1, Int(ceilf(distance / max(thinnest * 0.5, 1))))
        return (0 ... steps).contains { step in
            let feet = start + displacement * (Float(step) / Float(steps))
            return contacts(at: feet, motion: displacement, shapes: shapes).contains {
                $0.depth > Self.contactTolerance
                    && simd_dot($0.normal, direction) < -Self.contactTolerance
            }
        }
    }
}
