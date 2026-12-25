// Per-reference draw-list extraction for exterior dynamic-body handoff.

import OpenSkyRenderCore
import simd

nonisolated extension RenderScene {
    /// The ordinary scene with selected simulated references removed. Their
    /// instances are handed to the occupied cell separately, while terrain,
    /// lighting, animation, and every untagged placement stay cell-owned.
    public func excludingDynamicReferences(_ references: Set<UInt32>) -> RenderScene {
        replacingDrawGroups(
            opaque: Self.filter(opaque) { !references.contains($0.referenceFormID) },
            alphaTested: Self.filter(alphaTested) {
                !references.contains($0.referenceFormID)
            },
            keepsAncillaryContent: true,
            placements: referencePlacements.filter { !references.contains($0.key) }
        )
    }

    /// Only one simulated reference's draw instances, with no cell-wide
    /// terrain or environment content. This is the unit of draw handoff across
    /// an exterior boundary.
    public func dynamicReferenceScene(_ reference: UInt32) -> RenderScene {
        replacingDrawGroups(
            opaque: Self.filter(opaque) { $0.referenceFormID == reference },
            alphaTested: Self.filter(alphaTested) { $0.referenceFormID == reference },
            keepsAncillaryContent: false,
            placements: referencePlacements.filter { $0.key == reference }
        )
    }

    private static func filter(
        _ groups: [DrawGroup],
        keeping predicate: (DrawInstance) -> Bool
    ) -> [DrawGroup] {
        groups.compactMap { group in
            let instances = group.instances.filter(predicate)
            guard !instances.isEmpty else { return nil }
            return DrawGroup(
                mesh: group.mesh,
                material: group.material,
                faceMorph: group.faceMorph,
                instances: instances
            )
        }
    }

    private func replacingDrawGroups(
        opaque: [DrawGroup],
        alphaTested: [DrawGroup],
        keepsAncillaryContent: Bool,
        placements: [UInt32: float4x4]
    ) -> RenderScene {
        RenderScene(
            opaque: opaque,
            alphaTested: alphaTested,
            terrain: keepsAncillaryContent ? terrain : [],
            water: keepsAncillaryContent ? water : [],
            sky: keepsAncillaryContent ? sky : nil,
            lighting: keepsAncillaryContent ? lighting : nil,
            pointLights: keepsAncillaryContent ? pointLights : [],
            grass: keepsAncillaryContent ? grass : [],
            particles: keepsAncillaryContent ? particles : [],
            animations: keepsAncillaryContent ? animations : [],
            rooms: keepsAncillaryContent ? rooms : nil,
            referencePlacements: placements
        )
    }

    private init(
        opaque: [DrawGroup],
        alphaTested: [DrawGroup],
        terrain: [TerrainDrawItem],
        water: [WaterDrawItem],
        sky: SkyParameters?,
        lighting: RenderLighting?,
        pointLights: [RenderPointLight],
        grass: [GrassDrawGroup],
        particles: [ParticlePlayback],
        animations: [any RenderAnimation],
        rooms: RoomPortalGraph?,
        referencePlacements: [UInt32: float4x4]
    ) {
        self.opaque = opaque
        self.alphaTested = alphaTested
        self.terrain = terrain
        self.water = water
        self.sky = sky
        self.lighting = lighting
        lights = SceneLights(pointLights)
        self.grass = grass
        self.particles = particles
        self.animations = animations
        self.rooms = rooms
        self.referencePlacements = referencePlacements
    }
}
