// A long body, such as a horse, walks as three capsules that turn and tilt as one shape. Its
// end capsules stand on the ground. See docs/skyrim/physics/character-shapes.md#long-bodies.

public import OpenSkyPhysics
import OpenSkyRenderCore
public import OpenSkyWorldInterface
import simd

nonisolated extension WalkController {
    /// A walker of `shape` that stands at `feet`.
    init(
        feet: SIMD3<Float>, shape: ActorBodyShape, configuration: PlayerMovementConfiguration
    ) {
        self.init(
            cameraPosition: feet + SIMD3(0, 0, shape.capsule.eyeHeight), capsule: shape.capsule,
            longBody: shape.longBody, configuration: shape.configuration(from: configuration)
        )
    }

    /// The collision of this body, turned to walk yaw `yaw`.
    func collider(yaw: Float) -> CapsuleWorldCollider {
        guard let longBody else {
            return CapsuleWorldCollider(capsule: capsule, stepRule: configuration.stepRule)
        }
        let axes = GroundTilt.bodyAxes(yaw: yaw, tilt: tilt)
        return CapsuleWorldCollider(
            longBody: longBody, axes: BodyAxes(forward: axes.forward, right: axes.right),
            stepRule: configuration.stepRule
        )
    }

    /// Whether the body reaches into a shape that `query` finds.
    public func overlaps(yaw: Float, query: CollisionQuery) -> Bool {
        collider(yaw: yaw).overlaps(at: feetPosition, query: query)
    }

    /// Notes in `touched` what the body touches now.
    public func note(
        _ touched: inout TouchedBodies, yaw: Float, land: GroundSampler, query: CollisionQuery
    ) {
        let ground = land(SIMD2(feetPosition.x, feetPosition.y)).map {
            TouchedBodies.Land(height: $0.height, material: $0.material)
        }
        touched.update(
            collider(yaw: yaw),
            at: TouchedBodies.Place(
                feet: feetPosition, land: ground, stairs: configuration.stairMaterials
            ),
            query: query
        )
    }

    /// `land` as the feet meet it. For a long body the height is where the feet are while an
    /// end capsule rests on the land under it. The higher end wins, and two ends that rest at
    /// once share the support normal.
    static func supporting(
        _ parts: [BodyCapsule], on land: @escaping GroundSampler
    ) -> GroundSampler {
        // An upright body stands on the land under its axis.
        guard parts.count > 1 else { return land }
        // The body capsule is the last part; the ends below it carry the body.
        let spheres = parts.dropLast().flatMap { end in
            [end.first, end.second].map { (centre: $0, radius: end.radius) }
        }
        return { position in
            let rests = spheres.compactMap { sphere -> TerrainGroundSample? in
                guard
                    let ground = land(position + SIMD2(sphere.centre.x, sphere.centre.y)),
                    ground.normal.z > 0
                else { return nil }
                return TerrainGroundSample(
                    height: ground.height + sphere.radius / ground.normal.z - sphere.centre.z,
                    normal: ground.normal, material: ground.material, visibility: ground.visibility
                )
            }
            guard let highest = rests.max(by: { $0.height < $1.height }) else { return nil }
            let normals = rests.filter {
                highest.height - $0.height <= Self.terrainContactTolerance
            }.map(\.normal)
            return TerrainGroundSample(
                height: highest.height, normal: simd_normalize(normals.reduce(.zero, +)),
                material: highest.material, visibility: highest.visibility
            )
        }
    }
}

/// What a long body's four tilt probes look at.
nonisolated public struct GroundTiltProbes {
    /// The body's scale, which the height of the probes' start follows.
    let scale: Float
    let sampleGround: WalkController.GroundSampler
    let collisionQuery: WalkController.CollisionQuery

    public init(
        scale: Float, sampleGround: @escaping WalkController.GroundSampler,
        collisionQuery: @escaping WalkController.CollisionQuery
    ) {
        self.scale = scale
        self.sampleGround = sampleGround
        self.collisionQuery = collisionQuery
    }
}

nonisolated extension WalkController {
    /// The lean the ground under this body asks for: a long body measures it with four probes,
    /// an upright one takes its support normal (docs/skyrim/actors/actor-tilt.md).
    public func groundTilt(
        yaw: Float, flags: GroundTiltFlags, probes: GroundTiltProbes
    ) -> GroundTilt {
        guard let longBody else { return normalTilt(yaw: yaw, flags: flags) }
        let heights = probeHeights(longBody, yaw: yaw, probes: probes)
        return GroundTilt.target(
            probes: heights, span: 2 * longBody.bodyHalfLength,
            frontBack: flags.frontBack, leftRight: flags.leftRight
        )
    }

    public func normalTilt(yaw: Float, flags: GroundTiltFlags) -> GroundTilt {
        guard let normal = groundNormal else { return GroundTilt() }
        return GroundTilt.target(
            normal: normal, yaw: yaw, frontBack: flags.frontBack, leftRight: flags.leftRight
        )
    }

    /// The ground under the four probes, half a body segment ahead, behind, left, and right,
    /// turned and tilted with the body. A step contact sets the nearer front or back
    /// probe and the nearer left or right one. Each other probe casts a ray from
    /// `probeRise × scale` above it, `probeDepth` down; a miss gives the ray's end.
    func probeHeights(
        _ longBody: LongBodyShape, yaw: Float, probes: GroundTiltProbes
    ) -> LongBodyProbeHeights {
        let feet = feetPosition
        let axes = GroundTilt.bodyAxes(yaw: yaw, tilt: tilt)
        let collider = CapsuleWorldCollider(capsule: capsule)
        let rise = GroundTilt.probeRise * probes.scale
        func height(_ axis: SIMD3<Float>) -> Float {
            let probe = feet + axis * longBody.bodyHalfLength
            let top = probe.z + rise
            let bottom = top - GroundTilt.probeDepth
            let spot = SIMD2(probe.x, probe.y)
            let terrain = probes.sampleGround(spot)?.height
            let support = collider.stepSupport(
                at: spot, minimumHeight: bottom, maximumHeight: top, query: probes.collisionQuery
            )?.height
            return [terrain, support].compactMap(\.self)
                .filter { $0 <= top && $0 >= bottom }.max() ?? bottom
        }
        var heights = LongBodyProbeHeights(
            front: height(axes.forward), back: height(-axes.forward),
            left: height(-axes.right), right: height(axes.right)
        )
        if let stepContact {
            heights.setStep(stepContact, feet: feet, axes: axes)
        }
        return heights
    }
}
