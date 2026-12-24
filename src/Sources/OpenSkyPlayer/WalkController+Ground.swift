// Ground contact: gravity by phase, the ground search under the feet, walking along the
// ground plane, and the slide off a surface too steep to stand on. Terrain and meshes are
// one kind of ground. See docs/skyrim/physics/ground-and-water-contact.md.

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyRenderCore
import simd

nonisolated extension WalkController {
    /// Gravity on supported ground and while rising is 1; these scale it otherwise.
    static let fallingGravityScale: Float = 1.35
    static let groundedGravityScale: Float = 4
    static let terrainContactTolerance: Float = 0.05

    /// The world one step's vertical move touches.
    struct ContactWorld {
        let collider: CapsuleWorldCollider
        /// Where the feet are while the body rests on the land, and the land itself.
        let sampleGround: GroundSampler
        let sampleLand: GroundSampler
        let collisionQuery: CollisionQuery
    }

    /// A walkable surface the feet stand on or found below.
    struct GroundContact {
        let normal: SIMD3<Float>
        let material: FormID?
    }

    func gravityScale(wasGrounded: Bool) -> Float {
        if wasGrounded {
            return isGroundedByProbe ? Self.groundedGravityScale : 1
        }
        return verticalVelocity > 0 ? 1 : Self.fallingGravityScale
    }

    /// The drop that turns this step's level move along the ground plane, so the feet
    /// follow a downhill slope instead of stepping off into the air. Never upward:
    /// collision and the terrain already lift the feet going uphill.
    func groundSlopeDrop(moved: SIMD3<Float>) -> Float {
        guard isGrounded, activeStepSupport == nil, let normal = groundNormal, normal.z > 0 else {
            return 0
        }
        return min(-(moved.x * normal.x + moved.y * normal.y) / normal.z, 0)
    }

    mutating func resolveVerticalMovement(dt: Float, slopeDrop: Float, world: ContactWorld) {
        if let support = activeStepSupport {
            verticalVelocity = 0
            isGroundedByProbe = false
            land(
                on: touchTerrain(world, isSupported: true)
                    ?? GroundContact(normal: SIMD3(0, 0, 1), material: support.material)
            )
            return
        }
        if holdWedged(dt: dt) {
            return
        }
        let wasGrounded = isGrounded
        verticalVelocity -= gravityScale(wasGrounded: wasGrounded) * Self.gravity * dt
        let fall = verticalVelocity * dt
        let result = world.collider.move(
            from: feetPosition,
            displacement: SIMD3<Float>(0, 0, fall + slopeDrop),
            query: world.collisionQuery
        )
        let achieved = result.position.z - feetPosition.z - slopeDrop
        feetPosition = result.position
        hasUnresolvedPenetration = hasUnresolvedPenetration || result.hasUnresolvedPenetration
        stopFall(requested: fall, achieved: achieved, dt: dt)
        var ground = walkableGround(result.contacts) ?? stepGround(result.contacts)
        let hitCeiling = result.contacts.contains { $0.normal.z < -0.1 }
        if ground != nil, verticalVelocity <= 0 {
            verticalVelocity = 0
        } else if verticalVelocity > 0, hitCeiling {
            verticalVelocity = 0
        }
        if let terrain = touchTerrain(world, isSupported: ground != nil) {
            ground = terrain
        }
        isGroundedByProbe = false
        if ground == nil, wasGrounded, verticalVelocity <= 0 {
            ground = probeGround(world)
            isGroundedByProbe = ground != nil
            if ground == nil {
                // A fall off a ledge starts from rest.
                verticalVelocity = 0
            }
        }
        land(on: ground)
    }

    mutating func land(on ground: GroundContact?) {
        isGrounded = ground != nil
        groundNormal = ground?.normal
        groundMaterial = ground?.material
    }

    /// The flattest walkable contact, which is the one the weight is on.
    func walkableGround(_ contacts: [CapsuleCollisionContact]) -> GroundContact? {
        guard
            let flattest = contacts.filter({ isWalkable($0.normal) })
                .max(by: { $0.normal.z < $1.normal.z })
        else { return nil }
        return GroundContact(normal: flattest.normal, material: walkableMaterial(contacts))
    }

    /// The step a body that does not rise comes to rest on.
    private func stepGround(_ contacts: [CapsuleCollisionContact]) -> GroundContact? {
        guard verticalVelocity <= 0 else { return nil }
        return CapsuleCollisionContact.steps(among: contacts).first.map {
            GroundContact(normal: SIMD3(0, 0, 1), material: $0.material)
        }
    }

    /// Keeps the feet out of the terrain. Walkable terrain under the feet holds them up;
    /// a steeper face pushes them out along its normal, so gravity slides them down it.
    /// A body that something holds far below the terrain, as on a cave floor, stays there.
    mutating func touchTerrain(_ world: ContactWorld, isSupported: Bool) -> GroundContact? {
        let spot = SIMD2(feetPosition.x, feetPosition.y)
        guard let terrain = world.sampleGround(spot) else { return nil }
        let depth = terrain.height - feetPosition.z
        // A mesh resting the feet a hair above the terrain still leaves them on the terrain.
        guard depth >= -Self.terrainContactTolerance else { return nil }
        let land = world.sampleLand(spot)?.height ?? terrain.height
        let isDeep = land - feetPosition.z > Self.landRaiseDepth
        guard !isDeep || !(isSupported || isGrounded && probeGround(world) != nil)
        else { return nil }
        let walkable = isWalkable(terrain.normal)
        guard walkable || isDeep else {
            slide(off: terrain, depth: max(depth, 0), world: world)
            return nil
        }
        feetPosition.z = walkable ? terrain.height : land
        guard walkable, verticalVelocity <= 0 else { return nil }
        verticalVelocity = 0
        return GroundContact(normal: terrain.normal, material: terrain.material)
    }

    private mutating func slide(
        off terrain: TerrainGroundSample,
        depth: Float,
        world: ContactWorld
    ) {
        let normal = simd_normalize(terrain.normal)
        let result = world.collider.move(
            from: feetPosition,
            displacement: normal * (depth * normal.z),
            query: world.collisionQuery
        )
        feetPosition = result.position
        hasUnresolvedPenetration = hasUnresolvedPenetration || result.hasUnresolvedPenetration
    }

    /// The ground search: the highest walkable surface, terrain or mesh, within
    /// `groundProbeDepth` below the feet. It finds ground; it does not move the feet.
    func probeGround(_ world: ContactWorld) -> GroundContact? {
        var found: GroundContact?
        var foundHeight = -Float.greatestFiniteMagnitude
        if
            let terrain = world.sampleGround(SIMD2(feetPosition.x, feetPosition.y)),
            -Self.landRaiseDepth ... Self.groundProbeDepth ~= feetPosition.z - terrain.height,
            isWalkable(terrain.normal)
        {
            found = GroundContact(normal: terrain.normal, material: terrain.material)
            foundHeight = terrain.height
        }
        // The whole capsule first; then a thin one down the body's axis, because the
        // capsule's round bottom stops on a ledge's edge that the ground below clears.
        var colliders = [world.collider]
        if longBody == nil {
            colliders.append(CapsuleWorldCollider(capsule: PlayerCapsule(
                radius: 1, height: capsule.height, eyeHeight: capsule.eyeHeight
            )))
        }
        for collider in colliders {
            let sweep = collider.move(
                from: feetPosition,
                displacement: SIMD3<Float>(0, 0, -Self.groundProbeDepth),
                query: world.collisionQuery
            )
            if let mesh = walkableGround(sweep.contacts), sweep.position.z > foundHeight {
                return mesh
            }
        }
        return found
    }

    /// A steep terrain face the feet would end up under acts as a wall: the part of the
    /// move into it is removed. Gravity, not the walk, then decides how the feet slide.
    func wallOffSteepTerrain(
        _ candidate: inout SIMD2<Float>,
        from current: SIMD3<Float>,
        world: ContactWorld
    ) {
        let currentXY = SIMD2(current.x, current.y)
        guard
            candidate != currentXY,
            let terrain = world.sampleGround(candidate),
            terrain.height > current.z,
            !isWalkable(terrain.normal),
            // Far below the land, as in a cave, the land above is no wall.
            (world.sampleLand(currentXY)?.height ?? current.z) - current.z <= Self.landRaiseDepth
        else { return }
        let outward = SIMD2(terrain.normal.x, terrain.normal.y)
        guard simd_length_squared(outward) > .ulpOfOne else { return }
        let away = simd_normalize(outward)
        let move = candidate - currentXY
        let into = simd_dot(move, away)
        if into < 0 {
            candidate = currentXY + move - into * away
        }
    }
}
