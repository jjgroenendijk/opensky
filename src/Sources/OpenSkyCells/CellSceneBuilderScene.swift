// Final CellScene assembly: placed models, environment draws, bounds, and one
// load summary.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyObjectAnimation
public import OpenSkyPhysics
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTerrain
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

nonisolated public struct CellGeometryBuild {
    public let location: CellSceneLocation
    public let doors: [PlacedDoor]
    public let interactions: [FormID: PlacedInteraction]
    public let terrain: TerrainBuild?
    public let grass: GrassBuild?
    public let water: WaterBuild?
    public let sky: SkyParameters?
    public let lighting: RenderLighting?
    public let pointLights: [RenderPointLight]
    public var skyMode: CellSkyMode
    public let staticCollision: StaticCollisionSet
    public var triggerVolumes: TriggerVolumeSet = .empty
    public var dynamicBodies: [DynamicBodyPlacement] = []
    /// Decoded NAVM records built beside the rest of the cell-owned geometry.
    public var navmeshes: [Navmesh] = []
    public let actors: CellActorBuild
    /// The cell's worldspace; the interior path has none and leaves it nil.
    public var world: FoundWorld?
    /// REFR entries only; actor entries travel inside `actors`.
    public var referenceEntries: [RuntimeReferenceEntry] = []
    /// The world-state snapshot sequence applied; 0 means none.
    public var stateSequence: UInt64 = 0
    /// References that ride a vehicle, drawn at their live pose like a body.
    public var vehicleFollowers: Set<UInt32> = []
    /// References that fade alone, so each is drawn under its own FormID.
    public let fadingReferences: Set<UInt32>
    /// An interior's rooms and portals, for occlusion culling.
    public var rooms: RoomPortalGraph?
    /// An exterior's light fade from its worldspace's lighting template.
    public var exteriorLightFade: SIMD2<Float>?
    public var waterVolumes: WaterVolumeSet = .empty
    /// The land of a cell that draws none, for collision only.
    public var hiddenLand: TerrainHeightField?

    public var referenceIndex: RuntimeReferenceIndex {
        RuntimeReferenceIndex(
            entries: referenceEntries + actors.entries,
            absentActors: actors.disabledKeys
        )
    }
}

/// Exterior environment trio built beside the placed models.
nonisolated public struct EnvironmentBuild {
    public let terrain: TerrainBuild?
    public let grass: GrassBuild?
    public let water: WaterBuild?
    public let sky: SkyParameters?
    public var skyMode = CellSkyMode.full
    /// The worldspace's `LTMP` light, for a worldspace with interior lighting.
    public var lighting: RenderLighting?
    public var hiddenLand: TerrainHeightField?
}

nonisolated extension CellSceneBuilder.CellSceneAssembler {
    /// Terrain + water + procedural sky (suppressed for noSky worldspaces).
    nonisolated func buildEnvironment(
        found: FoundCell,
        worldspace: Worldspace?
    ) -> EnvironmentBuild {
        let terrain = owner.terrainBuilder.buildTerrain(found: found, worldspace: worldspace)
        let water = owner.waterBuilder.buildWater(found: found, worldspace: worldspace)
        let template = worldspace?.details.interiorLighting
        let mode = CellSkyMode.exterior(
            in: worldspace.map(CellSkyMode.WorldSky.init(of:)) ?? CellSkyMode.WorldSky()
        )
        let drawsSky = template == nil
            ? worldspace
            .map { $0.drawsSky(in: owner.waterBuilder.worldspaceIndexBuildingIfNeeded()) }
            == true
            : mode != .none
        var environment = EnvironmentBuild(
            terrain: terrain,
            grass: owner.terrainBuilder.grass.buildGrass(
                found: found,
                worldspace: worldspace,
                terrain: terrain,
                waterHeight: water?.height
            ),
            water: water,
            sky: drawsSky ? SkyParameters() : nil
        )
        environment.skyMode = mode
        if terrain == nil {
            environment.hiddenLand = owner.terrainBuilder
                .hiddenLand(found: found, worldspace: worldspace)
        }
        environment.lighting = template.flatMap {
            CellSceneBuilder.CellInteriorLighting.renderLighting(
                cell: nil,
                template: owner.interiorLighting
                    .lightingTemplateIndexBuildingIfNeeded()[$0.rawValue]?
                    .values
            )
        }
        return environment
    }

    /// Every build path starts here, so `drainTouchedAssets` reports one cell's
    /// working set for streaming unload.
    nonisolated func resetTouchedAssets() {
        _ = renderParts.drainTouchedAssets()
    }

    /// The CELL's own identity, trespass and wait flags, and encounter zone.
    nonisolated static func applyCellRecord(
        _ found: FoundCell, geometry: CellGeometryBuild, to scene: inout CellScene
    ) {
        scene.cellFormID = FormID(found.formID)
        scene.waterVolumes = geometry.waterVolumes
        scene.trespass = CellTrespassFlags(
            isPublicArea: found.cell.flags.contains(.publicArea),
            isOffLimits: found.cell.isOffLimits
        )
        scene.forbidsWaiting = found.cell.isNoWait
            || geometry.world?.worldspace?.isNoWait == true
        let travelFlag = found.cell.flags.contains(.fastTravel)
        scene.forbidsFastTravel = found.cell.isInterior
            ? !travelFlag
            : travelFlag || geometry.world?.worldspace?.flags.contains(.noFastTravel) == true
        scene.encounterZone = encounterZone(of: found, in: geometry)
        scene.maxHeights = found.cell.extras.maxHeights
        scene.lodVisibility = found.cell.extras.occlusionData
        scene.skyMode = geometry.skyMode
        scene.imageSpace = found.cell.extras.imageSpace
        scene.skyRegion = found.cell.isInterior && geometry.skyMode != .none
            ? found.cell.extras.skyRegion : nil
        scene.worldMaxHeights = geometry.world?.worldspace?.details.maxHeights
        if geometry.world?.worldspace?.flags.contains(.noLandscape) == true {
            scene.heightWithoutLandscape = CellSceneBuilder.CellTerrainBuilder.noLandscapeHeight
        }
        scene.fixedAreaCentre = geometry.world?.worldspace?.fixedAreaCentre
        scene.cellName = found.cell.name
        scene.worldspaceName = geometry.world?.worldspace?.name
    }

    /// A cell without its own `XEZN` takes the worldspace's encounter zone.
    nonisolated static func encounterZone(of found: FoundCell, in geometry: CellGeometryBuild)
        -> FormID?
    {
        found.cell.encounterZone ?? geometry.world?.worldspace?.encounterZone
    }

    nonisolated private func applyRecords(
        _ found: FoundCell, geometry: CellGeometryBuild, drawing instances: [ResolvedInstance],
        to scene: inout CellScene
    ) {
        scene.drawnReferences = DrawnReference.index(instances)
        Self.applyCellRecord(found, geometry: geometry, to: &scene)
        if !found.cell.isInterior {
            scene.placeName = interactions.placeName(of: found.cell)
        }
        scene.skyStatics = owner.interiorLighting.skyStatics(in: scene.references)
        owner.recordLockZones(in: scene.references)
    }

    nonisolated private func makeRenderScene(
        cell: Cell,
        placed: [RenderPlacement],
        geometry: CellGeometryBuild,
        moving: MovingParts
    ) -> RenderScene {
        let water = waterParts(cell: cell, geometry: geometry)
        var scene = RenderScene(
            instances: placed + geometry.actors.placements,
            animations: geometry.actors.animations + moving.animations,
            terrain: geometry.terrain?.items ?? [],
            water: water.items,
            sky: geometry.sky,
            lighting: geometry.lighting,
            pointLights: moving.lights,
            grass: geometry.grass?.renderPlacements ?? [],
            particles: moving.particles,
            placedWaterLook: geometry.water?.item.look ?? .fallback,
            placedWaterEnvironmentMap: water.cubeMap,
            rooms: geometry.rooms
        )
        scene.exteriorLightFade = geometry.exteriorLightFade
        return scene
    }

    nonisolated func makeScene(
        cell: (found: FoundCell, grid: (x: Int32, y: Int32)),
        instances: [ResolvedInstance],
        geometry: CellGeometryBuild,
        counts: BuildCounts
    ) -> CellScene {
        var instances = instances + owner.objectBuilder.addOnInstances(for: instances)
        let vehicles = owner.objectBuilder
            .hazards.animatedVehicles(&instances, followers: geometry.vehicleFollowers)
        let props = owner.objectBuilder
            .hazards.jointedProps(&instances, bodies: geometry.dynamicBodies)
        let doors = owner.objectBuilder.animated.animatedDoors(&instances)
        var nodes = owner.objectBuilder.animated.animatedNodes(&instances)
        var objects = owner.objectBuilder.animated.animatedObjects(instances)
        let particles = renderParts.particlePlaybacks(
            instances: instances, nodes: &nodes, objects: &objects
        )
        let drawn = Set(objects.map(\.object.reference))
        let (attached, markerParents) = attachments(in: geometry, drawn: drawn)
        let placed = renderPlacements(instances, geometry: geometry, attached: attached)
        let bounds = renderParts
            .unionedBounds(placements: placed + geometry.actors.placements, geometry: geometry)
        let renderScene = makeRenderScene(
            cell: cell.found.cell, placed: placed, geometry: geometry,
            moving: MovingParts(
                animations: objects.map(\.playback) + vehicles.map(\.playback)
                    + props.map(\.playback) + doors.map(\.playback) + nodes.map(\.playback),
                particles: particles,
                lights: geometry.pointLights.hanging(on: nodes.map(\.mesh))
            )
        )
        var scene = CellScene(
            renderScene: renderScene,
            summary: renderParts.makeSummary(
                cell: cell, instanceCount: instances.count, geometry: geometry, counts: counts
            ),
            bounds: bounds.map { (min: $0.min, max: $0.max) },
            location: geometry.location,
            doors: geometry.doors,
            interactions: geometry.interactions,
            regions: cell.found.cell.regions,
            acousticSpace: cell.found.cell.acousticSpace,
            musicType: cell.found.cell.musicType,
            owner: RecordOwnership(cell: cell.found.cell),
            locationLink: cell.found.cell.location,
            ownerPluginName: owner.pluginName,
            worldspaceMusicType: geometry.world?.worldspace?.musicType,
            worldspace: geometry.world?.formID,
            terrainHeightField: geometry.terrain?.heightField ?? geometry.hiddenLand,
            waterHeight: geometry.water?.height,
            grassPlacements: geometry.grass?.placements ?? [],
            staticCollision: geometry.staticCollision,
            triggerVolumes: geometry.triggerVolumes,
            dynamicBodies: geometry.dynamicBodies,
            navmeshes: geometry.navmeshes,
            references: geometry.referenceIndex,
            stateSequence: geometry.stateSequence
        )
        applyRecords(cell.found, geometry: geometry, drawing: instances, to: &scene)
        scene.animatedObjects = objects.map(\.object) + markerParents
        scene.animatedVehicles = vehicles.map(\.vehicle)
        scene.jointedProps = props.map(\.vehicle)
        scene.sequenceDoors = doors.map(\.door)
        scene.nodeAnimations = nodes.map(\.mesh)
        scene.attachedReferences = attached
        return scene
    }

    /// The references that hang on another one, and the markers they hang on.
    nonisolated private func attachments(
        in geometry: CellGeometryBuild, drawn: Set<UInt32>
    ) -> (attached: [CellAttachedReference], markerParents: [CellAnimatedObject]) {
        let refs = geometry.referenceIndex.sortedEntries().compactMap(\.placedReference)
        let attached = owner.collisionBuilder.doorCollision.attachedReferences(in: refs)
        return (attached, owner.objectBuilder.animated.markerAttachParents(
            attached, refs: refs, drawn: drawn
        ))
    }

    /// A simulated or attached reference draws at its live pose, and a fading one has its own
    /// share, so each keeps its FormID.
    nonisolated private func renderPlacements(
        _ instances: [ResolvedInstance], geometry: CellGeometryBuild,
        attached: [CellAttachedReference]
    ) -> [RenderPlacement] {
        let simulated = Set(geometry.dynamicBodies.map(\.reference.rawValue))
            .union(geometry.vehicleFollowers).union(geometry.fadingReferences)
            .union(attached.map(\.child))
        return renderParts.renderPlacements(instances, simulated: simulated)
    }

    /// The cell's water item with the cube map it reflects, and that cube map.
    nonisolated private func waterParts(
        cell: Cell, geometry: CellGeometryBuild
    ) -> (items: [WaterDrawItem], cubeMap: String?) {
        let cubeMap = owner.waterBuilder
            .environmentMap(cell: cell, worldspace: geometry.world?.worldspace)
        guard var item = geometry.water?.item else { return ([], cubeMap) }
        item.environmentMap = cubeMap
        return ([item], cubeMap)
    }
}

/// What an animation drives in a scene.
nonisolated private struct MovingParts {
    let animations: [any RenderAnimation]
    let particles: [ParticlePlayback]
    let lights: [RenderPointLight]
}

nonisolated extension CellSceneBuilder {
    var assembler: CellSceneBuilder.CellSceneAssembler {
        CellSceneBuilder.CellSceneAssembler(owner: self)
    }
}
