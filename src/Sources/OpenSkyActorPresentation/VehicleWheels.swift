// Where a towed cart's wheels touch the ground, and how the cart rests on them.
// See docs/skyrim/world/vehicles.md.

public import OpenSkyFormatsMesh
public import OpenSkyWorldInterface
public import simd

nonisolated public enum VehicleWheels {
    /// The model-frame x and y of each wheel node. A wheel touches the ground below
    /// its centre.
    public static func contacts(in file: NIFFile) throws -> [SIMD2<Float>] {
        try nodes(in: file).map { SIMD2($0.transform.columns.3.x, $0.transform.columns.3.y) }
    }

    /// The contacts, and how each wheel lifts its axle as it rolls: a wheel without a
    /// collision hull rolls round.
    public static func wheelSet(in file: NIFFile) throws -> VehicleWheelSet {
        let wheels = try nodes(in: file)
        let hulls = hulls(in: file)
        let bumps = wheels.map { wheel in
            let origin = wheel.transform.columns.3
            let centre = SIMD3(origin.x, origin.y, origin.z)
            return hulls[wheel.name.lowercased()].flatMap { bump(hull: $0, centre: centre) }
                ?? VehicleWheelBump(radius: 0, offCentre: .zero)
        }
        return VehicleWheelSet(
            contacts: wheels.map { SIMD2($0.transform.columns.3.x, $0.transform.columns.3.y) },
            bumps: bumps.contains { $0.radius > 0 } ? bumps : []
        )
    }

    static func bump(hull: [SIMD3<Float>], centre: SIMD3<Float>) -> VehicleWheelBump? {
        guard let radius = rollingRadius(hull: hull, centre: centre) else { return nil }
        let mean = hull.reduce(SIMD3<Float>.zero, +) / Float(hull.count)
        return VehicleWheelBump(
            radius: radius, offCentre: SIMD2(mean.y - centre.y, mean.z - centre.z)
        )
    }

    /// The radius a wheel rolls on: the mean distance of its collision hull from the hinge,
    /// the model's X axis through `centre`. The decoded hull already holds the convex shell,
    /// and the mean cancels a hull centre a little off the hinge.
    static func rollingRadius(hull: [SIMD3<Float>], centre: SIMD3<Float>) -> Float? {
        guard !hull.isEmpty else { return nil }
        let total = hull.reduce(Float(0)) { sum, point in
            sum + simd_length(SIMD2(point.y - centre.y, point.z - centre.z))
        }
        let radius = total / Float(hull.count)
        return radius > 1 ? radius : nil
    }

    /// The model-frame points of each convex hull, keyed by the lowercased name of the node
    /// its body hangs on.
    static func hulls(in file: NIFFile) -> [String: [SIMD3<Float>]] {
        var hulls: [String: [SIMD3<Float>]] = [:]
        for body in file.collisionModel().bodies {
            guard
                let name = body.targetName?.lowercased(),
                name.hasPrefix("wheel") else { continue }
            for shape in body.shapes {
                guard case let .convexVertices(vertices, _) = shape.geometry else { continue }
                let toModel = body.transform * shape.transform
                hulls[name, default: []] += vertices.map {
                    let point = toModel * SIMD4($0, 1)
                    return SIMD3(point.x, point.y, point.z)
                }
            }
        }
        return hulls
    }

    /// Each node named `Wheel...`, such as the prisoner carriage's `WheelBackLeft`,
    /// with its model-frame transform, in file order.
    static func nodes(
        in file: NIFFile, prefix: String = "wheel"
    ) throws -> [(name: String, transform: float4x4)] {
        let hierarchy = try file.nodeHierarchy()
        return hierarchy.names.sorted { $0.key < $1.key }.compactMap { index, name in
            guard
                name.lowercased().hasPrefix(prefix),
                let transform = hierarchy.worldTransforms[index]
            else { return nil }
            return (name, transform)
        }
    }

    /// How a cart rests on the ground under its wheels.
    struct Rest: Equatable {
        /// The height of the cart's origin.
        let height: Float
        /// The ground plane's normal.
        let up: SIMD3<Float>
        /// Turns the level cart's up axis onto the ground plane's normal.
        let tilt: float4x4
    }

    /// How far above last frame's ground plane a wheel looks for ground. A wheel pushed
    /// into a post or a wall is blocked by it and cannot jump onto its top.
    static let maximumClimb: Float = 64

    /// Fits a plane to the ground under the wheels, then lifts it until no wheel is
    /// below the ground. `orientation` is the level cart's rotation; nil with fewer
    /// than three wheels on ground, or wheels on one line. With `previous`, last frame's
    /// origin height and ground normal, each wheel looks down from `maximumClimb` above
    /// that plane, and never from above `top`.
    static func rest(
        on wheels: [SIMD2<Float>],
        at place: (origin: SIMD2<Float>, orientation: float4x4),
        top: Float,
        previous: (height: Float, up: SIMD3<Float>)? = nil,
        lifts: [Float] = [],
        ground: (SIMD3<Float>) -> Float?
    ) -> Rest? {
        let (origin, orientation) = place
        var points: [SIMD3<Float>] = []
        for (index, wheel) in wheels.enumerated() {
            let offset = orientation * SIMD4(wheel.x, wheel.y, 0, 0)
            let spot = origin + SIMD2(offset.x, offset.y)
            let lift = index < lifts.count ? lifts[index] : 0
            var probe = top
            if let previous, previous.up.z > 0.1 {
                let up = previous.up
                let planeHeight = previous.height - (up.x * offset.x + up.y * offset.y) / up.z
                probe = min(top, planeHeight + Self.maximumClimb)
            }
            if let height = ground(SIMD3(spot.x, spot.y, probe)) {
                points.append(SIMD3(offset.x, offset.y, height + lift))
            }
        }
        guard points.count >= 3, let plane = Plane(fitting: points) else { return nil }
        let lift = points.map { $0.z - plane.height(at: $0) }.max() ?? 0
        let normal = simd_normalize(SIMD3(-plane.slope.x, -plane.slope.y, 1))
        return Rest(
            height: plane.origin + lift,
            up: normal,
            tilt: float4x4(simd_quatf(from: SIMD3(0, 0, 1), to: normal))
        )
    }

    /// `orientation` with its up axis turned straight up, keeping its heading.
    static func levelled(_ orientation: float3x3) -> float4x4 {
        let rotation = float4x4(
            SIMD4(orientation.columns.0, 0), SIMD4(orientation.columns.1, 0),
            SIMD4(orientation.columns.2, 0), SIMD4(0, 0, 0, 1)
        )
        let up = simd_normalize(orientation.columns.2)
        guard up.z > 0.01 else { return rotation }
        return float4x4(simd_quatf(from: up, to: SIMD3(0, 0, 1))) * rotation
    }

    /// The least-squares plane `z = origin + slope.x * x + slope.y * y`.
    private struct Plane {
        let origin: Float
        let slope: SIMD2<Float>

        init?(fitting points: [SIMD3<Float>]) {
            let count = Float(points.count)
            let mean = points.reduce(SIMD3<Float>.zero, +) / count
            var xx: Float = 0, xy: Float = 0, yy: Float = 0, xz: Float = 0, yz: Float = 0
            for point in points {
                let delta = point - mean
                xx += delta.x * delta.x
                xy += delta.x * delta.y
                yy += delta.y * delta.y
                xz += delta.x * delta.z
                yz += delta.y * delta.z
            }
            let determinant = xx * yy - xy * xy
            // Zero when the wheels are on one line, so the roll is unknown.
            guard determinant > 1e-6 * (xx + yy) * (xx + yy) else { return nil }
            slope = SIMD2((xz * yy - yz * xy) / determinant, (yz * xx - xz * xy) / determinant)
            origin = mean.z - slope.x * mean.x - slope.y * mean.y
        }

        func height(at point: SIMD3<Float>) -> Float {
            origin + slope.x * point.x + slope.y * point.y
        }
    }
}

/// A cart model's wheel contacts, with the bump of each wheel in the same order.
nonisolated public struct VehicleWheelSet: Equatable, Sendable {
    public let contacts: [SIMD2<Float>]
    public let bumps: [VehicleWheelBump]

    public init(contacts: [SIMD2<Float>], bumps: [VehicleWheelBump] = []) {
        self.contacts = contacts
        self.bumps = bumps
    }
}
