// The bodies near a character, in the order they came near, and whether the last one it
// touches is stairs (docs/skyrim/ai/failed-paths.md#on-stairs-material).

public import OpenSkyFormatsESM
import simd

nonisolated public struct TouchedBodies: Equatable, Sendable {
    /// Contact points count up to this far away: 0.1 Havok units.
    static let reach: Float = 7

    private enum Body: Hashable {
        case land
        case placed(FormID)
        /// Every other character near, as one body: none of them has a material.
        case characters

        init(_ shape: StaticCollisionShape) {
            self = shape.isCharacterController ? .characters : .placed(shape.reference)
        }
    }

    /// The land under a character's feet.
    public struct Land {
        let height: Float
        let material: FormID?

        public init(height: Float, material: FormID?) {
            self.height = height
            self.material = material
        }
    }

    /// Where a character stands, and which materials are stairs.
    public struct Place {
        let feet: SIMD3<Float>
        let land: Land?
        let stairs: Set<FormID>

        public init(feet: SIMD3<Float>, land: Land?, stairs: Set<FormID>) {
            self.feet = feet
            self.land = land
            self.stairs = stairs
        }
    }

    private var bodies: [Body] = []
    /// The last touched body has a stairs material.
    public private(set) var isOnStairs = false

    public init() {}

    /// Reads the world around `collider` once, after its step to `place`.
    public mutating func update(
        _ collider: CapsuleWorldCollider, at place: Place,
        query: CapsuleWorldCollider.CandidateQuery
    ) {
        let (feet, stairs) = (place.feet, place.stairs)
        let near = collider.grown(by: Self.reach)
        let shapes = query(near.contactBounds(at: feet))
        let landNear = place.land.flatMap { feet.z - $0.height <= Self.reach ? $0 : nil }
        keepOrder(of: (landNear == nil ? [] : [.land]) + shapes.map(Body.init))
        // Without stairs near there is nothing to find, except how a character leaves them.
        guard isOnStairs || shapes.contains(where: { isStairs($0.material, stairs) }) else {
            return
        }
        for body in bodies {
            if body == .land {
                isOnStairs = isStairs(landNear?.material, stairs)
                continue
            }
            let contacts = near.contacts(
                at: feet, motion: .zero, shapes: shapes.filter { Body($0) == body }
            )
            // A body that only comes near keeps what the body before it left.
            guard !contacts.isEmpty else { continue }
            let first = contacts.first { $0.normal.z >= 0 && $0.material != nil }
            isOnStairs = isStairs(first?.material, stairs)
        }
    }

    /// A new body goes to the end. When one leaves, the last body takes its place.
    private mutating func keepOrder(of present: [Body]) {
        let known = Set(present)
        var index = 0
        while index < bodies.count {
            if known.contains(bodies[index]) {
                index += 1
            } else {
                bodies.swapAt(index, bodies.count - 1)
                bodies.removeLast()
            }
        }
        for body in present where !bodies.contains(body) {
            bodies.append(body)
        }
    }

    private func isStairs(_ material: FormID?, _ stairs: Set<FormID>) -> Bool {
        material.map(stairs.contains) ?? false
    }
}
