// Drawable scene: engine Models -> GPU meshes + resolved textures -> grouped
// static + grass instances, terrain, water, sky, particles, and animations.
// Texture lookup stays caller-supplied so demo + VFS-backed scenes share it.

import Foundation
@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsCore
public import OpenSkyRenderCore
public import OpenSkyRenderResources
import OpenSkyShaderTypes
public import simd

/// One placed model going into a RenderScene: instance transform plus the
/// world-space AABB used for frustum culling (model bounds pushed through
/// the transform). nil bounds -> the instance is never culled.
nonisolated public struct RenderPlacement: Sendable {
    public let model: RenderModel
    public let transform: float4x4
    public let bounds: ModelBounds?
    /// Distant LOD stays outside sun-shadow caster set. Default true keeps
    /// regular cell geometry + actors unchanged.
    public let castsShadows: Bool
    /// Distant geometry uses world lighting only. Skipping local lights keeps
    /// large billboard batches out of the per-fragment point-light loop.
    public let receivesPointLights: Bool
    public let receivesShadows: Bool
    /// The REFR this placement draws, only when a simulated rigid body moves it
    /// every frame; zero otherwise. See `DrawInstance.referenceFormID`.
    public let referenceFormID: UInt32
    /// Per-mesh actor-local FaceGen expression buffers. Empty for every
    /// placement except a face model with an associated expression TRI.
    public let faceMorphs: [ObjectIdentifier: FaceMorphBuffer]
    /// Which scene role this placement plays, for layer isolation. It lives here, not
    /// on the shared `RenderMesh`, because one mesh can play different roles.
    /// `.statics` is the default.
    public let layer: RenderLayer
    /// The actor reference this placement draws, or zero. A membrane overlay finds its
    /// target's meshes by it.
    public let owner: UInt32
    /// The reference's emittance (`XEMI`), for shapes with external emittance.
    public var emittance: EmittanceSource?
    /// A TREE's wind motion.
    public var treeMotion: TreeMotion?
    /// The fade distance multiplier of a placed reference, by the type of its base.
    public var fadeCategory = ReferenceFadeCategory.object
    /// How far a placement that fades on its own clock, such as a beam, has faded: 0 whole,
    /// 1 gone. The scene pass dissolves it with the distance fade's screen-door pattern.
    public var fadeOut: Float = 0
    /// How much of its opacity a placement has lost through its material alpha, such as
    /// debris: 0 whole, 1 gone. It blends smoothly.
    public var alphaFade: Float = 0
    /// A beam's stretch: each shape grows by this along its own +Y, and no node moves
    /// (docs/skyrim/magic/lightning-beams.md).
    public var shapeStretch: Float = 1
    /// Distant land, which stops no rain, unlike the distant objects of the same layer.
    public var isDistantLand = false
    /// A water activator's rain ripple mesh: it shows only as strong as the rain.
    public var isRainRipple = false
    /// A weapon an actor holds or wears sheathed: a weapon membrane covers only these.
    public var isHeldWeapon = false
    /// The held weapon is the one in the left hand.
    public var isOffHandWeapon = false
    /// The REFR of a sky static, or zero: a weather's `TNAM` list fades it
    /// (docs/skyrim/sky/weather-events.md#sky-statics).
    public var skyStatic: UInt32 = 0
    /// The marker the reference names as its bound, or zero. A room marker puts a static in
    /// that room (docs/skyrim/rendering/room-visibility.md).
    public var boundMarker: UInt32 = 0

    public init(
        model: RenderModel,
        transform: float4x4,
        bounds: ModelBounds? = nil,
        castsShadows: Bool = true,
        receivesPointLights: Bool = true,
        receivesShadows: Bool = true,
        referenceFormID: UInt32 = 0,
        faceMorphs: [ObjectIdentifier: FaceMorphBuffer] = [:],
        layer: RenderLayer = .statics,
        owner: UInt32 = 0
    ) {
        self.model = model
        self.transform = transform
        self.bounds = bounds
        self.castsShadows = castsShadows
        self.receivesPointLights = receivesPointLights
        self.receivesShadows = receivesShadows
        self.referenceFormID = referenceFormID
        self.faceMorphs = faceMorphs
        self.layer = layer
        self.owner = owner
    }
}

/// One instance within a DrawGroup: world-space matrices + culling AABB.
nonisolated public struct DrawInstance: Sendable {
    public let modelMatrix: float4x4
    /// Inverse-transpose of modelMatrix (world-space normals).
    let normalMatrix: float4x4
    /// World-space AABB for frustum culling. Model-level bounds pushed
    /// through the instance transform — shared by every mesh of the
    /// instance, so conservative per mesh. nil -> never culled.
    var bounds: ModelBounds?
    /// The world box of the mesh's `BSMultiBoundNode`, a second cull test. Nil without one.
    var multiBound: ModelBounds?
    let castsShadows: Bool
    let receivesPointLights: Bool
    let receivesShadows: Bool
    /// The REFR a simulated rigid body moves, or zero. The upload passes substitute
    /// the live pose for the baked one (`Renderer.drawn(_:)`), which is cheaper than
    /// rebuilding draw groups every frame.
    public var referenceFormID: UInt32 = 0
    /// The placement's scene role, so the layer filter and the `layerCategory` debug
    /// channel agree.
    var layer: RenderLayer = .statics
    /// See `RenderPlacement.owner`.
    public var owner: UInt32 = 0
    /// The interior room this static instance sits in, or `RoomPortalGraph.noRoom`.
    public var room = RoomPortalGraph.noRoom
    /// See `RenderPlacement.emittance`.
    var emittance: EmittanceSource?
    /// See `RenderPlacement.treeMotion`.
    var treeMotion: TreeMotion?
    /// See `RenderPlacement.fadeCategory`; `fadeCategory` is what the instance follows.
    var baseFadeCategory = ReferenceFadeCategory.object
    /// A lit decal shape without `No_Fade`: it also fades by its own distance.
    var fadesAsDecal = false
    /// See `RenderPlacement.fadeOut`.
    var fadeOut: Float = 0
    /// See `RenderPlacement.alphaFade`; 0 while the material is more transparent already.
    var alphaFade: Float = 0
    /// See `RenderPlacement.isRainRipple`.
    var isRainRipple = false
    /// See `RenderPlacement.isHeldWeapon`.
    var isHeldWeapon = false
    /// See `RenderPlacement.isOffHandWeapon`.
    var isOffHandWeapon = false
    /// See `RenderPlacement.skyStatic`.
    var skyStatic: UInt32 = 0
    /// A shape that blends only while its material alpha fades.
    var fadeChangesPass = false
    /// See `RenderPlacement.isDistantLand`.
    var isDistantLand = false

    /// True when neither box of the instance lies outside a plane of `frustum`.
    func isInside(_ frustum: Frustum) -> Bool {
        bounds.map(frustum.intersects) != false && multiBound.map(frustum.intersects) != false
    }

    /// A sky static, or debris in the last second of its life.
    var blendsWhileFading: Bool {
        skyStatic != 0 || alphaFade > 0
    }

    /// The mesh's place in its model, which is the model's depth-first shape order.
    var shapeOrder = 0
    /// Casts from hemisphere and omni lights, which do not test `Cast_Shadows`.
    var castsFromLights = false

    /// The `InstanceTransform.instanceColor` of a static, with this frame's region colours.
    func instanceColor(regions: [UInt32: SIMD3<Float>]) -> SIMD4<Float> {
        EmittanceSource.colour(of: emittance, regions: regions)
    }
}

/// One instanced draw call. Grouped by mesh, diffuse, and draw state: a mesh belongs to
/// one model with one material per slot, so equal meshes mean equal material scalars.
nonisolated public struct DrawGroup: Sendable {
    public let mesh: RenderMesh
    let material: RenderMaterial
    let faceMorph: FaceMorphBuffer?
    /// Mutable only during scene construction (GroupAccumulator).
    public private(set) var instances: [DrawInstance]
    /// Kept with `instances`, so the lighting center costs no per-frame pass.
    private var originSum: SIMD3<Float>
    /// The box around every instance's bounds, for the lights that reach the group.
    private var boundsMin = SIMD3<Float>(repeating: .infinity)
    private var boundsMax = SIMD3<Float>(repeating: -.infinity)
    /// The room every instance shares, else `noRoom`; nil before the first instance.
    private var sharedRoom: UInt32?

    init(
        mesh: RenderMesh,
        material: RenderMaterial,
        faceMorph: FaceMorphBuffer?,
        instances: [DrawInstance]
    ) {
        self.mesh = mesh
        self.material = material
        self.faceMorph = faceMorph
        self.instances = []
        originSum = .zero
        self.instances.reserveCapacity(instances.count)
        for instance in instances {
            append(instance)
        }
    }

    mutating func append(_ instance: DrawInstance) {
        instances.append(instance)
        let origin = instance.modelMatrix.columns.3
        let point = SIMD3(origin.x, origin.y, origin.z)
        originSum += point
        boundsMin = simd_min(boundsMin, instance.bounds?.min ?? point)
        boundsMax = simd_max(boundsMax, instance.bounds?.max ?? point)
        sharedRoom = sharedRoom.map { $0 == instance.room ? $0 : RoomPortalGraph.noRoom }
            ?? instance.room
    }

    /// Adds in the same order as one `append` each, so the lighting center is bit-equal.
    mutating func append(contentsOf added: [DrawInstance]) {
        instances.reserveCapacity(instances.count + added.count)
        for instance in added {
            append(instance)
        }
    }

    /// Mean instance origin at the baked pose: the point the nearest lights are
    /// picked for.
    var lightingCenter: SIMD3<Float> {
        originSum / Float(max(1, instances.count))
    }

    /// The room that a portal-strict light must reach to light this group.
    var lightingRoom: UInt32 {
        sharedRoom ?? RoomPortalGraph.noRoom
    }

    /// xyz the centre and w the radius of the sphere around every instance's bounds.
    var lightingSphere: SIMD4<Float> {
        guard boundsMin.x <= boundsMax.x else { return SIMD4(lightingCenter, 0) }
        return SIMD4((boundsMin + boundsMax) * 0.5, simd_length(boundsMax - boundsMin) * 0.5)
    }

    var castsShadows: Bool {
        instances.first?.castsShadows == true
    }

    /// See `DrawInstance.castsFromLights`.
    var castsFromLights: Bool {
        instances.first?.castsFromLights == true
    }

    var receivesShadows: Bool {
        instances.first?.receivesShadows == true
    }

    /// The group's scene role. Every instance shares it: the layer is part of
    /// the grouping key, so a group never mixes roles.
    public var layer: RenderLayer {
        instances.first?.layer ?? .statics
    }

    var drawsBlended: Bool {
        Self.drawsBlended(material)
    }

    /// Blood on a weapon, drawn only while the weapon is bloody.
    var isWeaponBlood: Bool {
        material.effect?.weaponBlood ?? false
    }

    /// Blend without an alpha test, such as a beard or a waterfall. Foliage and
    /// hair often set both, and keep the depth-writing alpha-test pass. An additive
    /// or a multiplying blend always draws blended, because it needs the frame.
    static func drawsBlended(_ material: RenderMaterial) -> Bool {
        material.additiveBlend != nil || material.effect?.multipliesFrame == true
            || material.alphaBlend && material.alphaTestThreshold == nil
            && !material.drawState.screenDoor
    }

    /// The group holds shapes that leave the alpha-test pass while they fade.
    var changesPass: Bool {
        instances.first?.fadeChangesPass == true
    }

    /// Whether the blended pass draws the group, with each sky static's fade in `skyFades`.
    func drawsBlended(skyFades: [UInt32: Float]) -> Bool {
        guard !drawsBlended, instances.first?.alphaFade ?? 0 <= 0 else { return true }
        guard changesPass, !skyFades.isEmpty else { return false }
        return instances.contains {
            SkyStaticPass.draws(
                fade: skyFades[$0.skyStatic] ?? 0, changesPass: true, inBlendedPass: true
            )
        }
    }

    /// A refraction shape reads the scene drawn before it, so it draws in its own pass.
    var drawsRefraction: Bool {
        Self.drawsRefraction(material)
    }

    static func drawsRefraction(_ material: RenderMaterial) -> Bool {
        material.surface.flags & UInt32(ShadingTerm.refraction.rawValue) != 0
    }
}

/// Draw lists for one frame. Placements become instances grouped by mesh and material,
/// opaque before alpha-tested. Terrain draws once per patch through the splat pipeline.
nonisolated public struct RenderScene: Sendable {
    public let opaque: [DrawGroup]
    public let alphaTested: [DrawGroup]
    public let terrain: [TerrainDrawItem]
    public let water: [WaterDrawItem]
    public let sky: SkyParameters?
    public let lighting: RenderLighting?
    let lights: SceneLights
    /// An exterior's light fade start and end from its worldspace's lighting template; nil
    /// takes the default distances (docs/skyrim/formats/lighting.md).
    public var exteriorLightFade: SIMD2<Float>?
    /// Cell-owned GRAS meshes grouped across placements/cells for one
    /// instanced draw per mesh/material after runtime visibility filtering.
    public let grass: [GrassDrawGroup]
    /// Cell-owned CPU particle systems + their texture/instance buffers.
    public let particles: [ParticlePlayback]
    /// Cell-owned actor playback objects; references disappear on cell eviction.
    public let animations: [any RenderAnimation]
    /// Simulated bone poses, keyed by the ACHR each ragdoll stands for. Laid over the
    /// clip's pose; an unsimulated bone moves with its nearest simulated ancestor.
    public var ragdollPoses: [UInt32: [String: float4x4]] = [:]
    /// The pose of each falling or resting cut head, keyed by the actor it came from.
    public var severedHeadPoses: [UInt32: [String: float4x4]] = [:]
    /// How many scenes this renderer drew before this one, for the readout.
    public internal(set) var swapCount = 0
    /// The interior's rooms and portals; nil turns room culling off.
    public let rooms: RoomPortalGraph?
    /// The placement each moving reference was built with, so a live pose becomes a
    /// draw delta against what this scene holds.
    public let referencePlacements: [UInt32: float4x4]
    /// The distant LOD's fitted curve; nil draws with the vanilla one.
    public var terrainLODBrightness: TerrainLODBrightness?

    /// One mesh of a placement as a draw. A see-through surface casts no sun shadow, and
    /// nor does a billboard, which only the scene pass turns to the camera.
    private static func instance(
        of placement: RenderPlacement, mesh: RenderMesh, material: RenderMaterial, seeThrough: Bool
    ) -> DrawInstance {
        let state = material.drawState
        let modelMatrix = placement.transform * mesh.localTransform
            * float4x4(diagonal: SIMD4(1, placement.shapeStretch, 1, 1))
        var instance = DrawInstance(
            modelMatrix: modelMatrix,
            normalMatrix: MatrixMath.normalMatrix(modelMatrix),
            bounds: placement.bounds,
            castsShadows: placement.castsShadows && !seeThrough && state.castsShadows
                && mesh.billboard == nil,
            receivesPointLights: placement.receivesPointLights && !state.distantLOD,
            receivesShadows: placement.receivesShadows && state.receivesShadows,
            referenceFormID: placement.referenceFormID,
            layer: placement.layer,
            owner: placement.owner
        )
        instance.multiBound = mesh.multiBound?.box(placedBy: placement.transform)
        instance.emittance = placement.emittance
        instance.treeMotion = placement.treeMotion?
            .centred(on: placement.bounds, modelMatrix: modelMatrix)
        instance.baseFadeCategory = placement.fadeCategory
        instance.fadesAsDecal = state.decal && !state.neverFades && material.effect == nil
        instance.fadeOut = placement.fadeOut
        instance.isRainRipple = placement.isRainRipple
        instance.isDistantLand = placement.isDistantLand
        instance.isHeldWeapon = placement.isHeldWeapon
        instance.isOffHandWeapon = placement.isOffHandWeapon
        instance.skyStatic = placement.skyStatic
        instance.alphaFade = MaterialAlphaFade.lost(
            fade: placement.alphaFade, materialAlpha: material.alpha
        )
        instance.fadeChangesPass = instance.blendsWhileFading && !seeThrough
        return instance
    }

    public init(
        instances: [RenderPlacement],
        animations: [any RenderAnimation] = [],
        terrain: [TerrainDrawItem] = [],
        water: [WaterDrawItem] = [],
        sky: SkyParameters? = nil,
        lighting: RenderLighting? = nil,
        pointLights: [RenderPointLight] = [],
        grass: [GrassRenderPlacement] = [],
        particles: [ParticlePlayback] = [],
        placedWaterLook: WaterLook = .fallback,
        placedWaterEnvironmentMap: String? = nil,
        rooms: RoomPortalGraph? = nil
    ) {
        var opaque = GroupAccumulator()
        var alphaTested = GroupAccumulator()
        var water = water
        for placement in instances {
            let model = placement.model
            for (shapeOrder, mesh) in model.meshes.enumerated() {
                // Slot validated against the producing Model by RenderModel
                // construction order; guard anyway — external data upstream.
                guard mesh.materialSlot < model.materials.count else { continue }
                let material = model.materials[mesh.materialSlot]
                if material.waterSurface {
                    var item = WaterDrawItem(
                        mesh: mesh, modelMatrix: placement.transform * mesh.localTransform,
                        look: placedWaterLook, bounds: placement.bounds
                    )
                    item.environmentMap = placedWaterEnvironmentMap
                    water.append(item)
                    continue
                }
                let faceMorph = placement.faceMorphs[ObjectIdentifier(mesh)]
                let seeThrough = DrawGroup.drawsBlended(material)
                    || DrawGroup.drawsRefraction(material)
                var instance = Self.instance(
                    of: placement, mesh: mesh, material: material, seeThrough: seeThrough
                )
                instance.room = Self.room(of: placement, in: rooms)
                instance.shapeOrder = shapeOrder
                instance.castsFromLights = placement.castsShadows && mesh.billboard == nil
                    && LightCasterShape(
                        isSeeThrough: seeThrough, isDistantLOD: material.drawState.distantLOD,
                        isEffect: material.effect != nil, alpha: material.alpha
                    ).casts
                // Blended groups ride the alpha-tested list, so culling and
                // streaming need no third list; the scene pass draws them last. A sky static
                // and fading debris ride it too, because they blend while they fade.
                if material.alphaTestThreshold == nil, !seeThrough, !instance.blendsWhileFading {
                    opaque.add(
                        mesh: mesh, material: material, faceMorph: faceMorph, instance: instance
                    )
                } else {
                    alphaTested.add(
                        mesh: mesh, material: material, faceMorph: faceMorph, instance: instance
                    )
                }
            }
        }
        self.opaque = opaque.groups
        self.alphaTested = alphaTested.groups
        self.terrain = terrain
        self.water = water
        self.sky = sky
        self.lighting = lighting
        lights = SceneLights(pointLights)
        var grassGroups = GrassGroupAccumulator()
        for placement in grass {
            grassGroups.add(placement)
        }
        self.grass = grassGroups.groups
        self.particles = particles
        self.animations = animations
        self.rooms = rooms
        referencePlacements = Self.referencePlacements(of: instances)
    }

    private static func referencePlacements(of instances: [RenderPlacement]) -> [UInt32: float4x4] {
        var placements: [UInt32: float4x4] = [:]
        for placement in instances where placement.referenceFormID != 0 {
            placements[placement.referenceFormID] = placement.transform
        }
        return placements
    }

    /// Only still statics get a room: an actor or a simulated body moves out of it.
    private static func room(of placement: RenderPlacement, in rooms: RoomPortalGraph?) -> UInt32 {
        guard
            let rooms, placement.layer == .statics, placement.referenceFormID == 0
        else { return RoomPortalGraph.noRoom }
        return rooms.room(ofMarker: placement.boundMarker)
            ?? placement.bounds.map(rooms.soleRoom(touching:)) ?? RoomPortalGraph.noRoom
    }

    /// Merges already-built scenes into one draw-list union — grid/streaming
    /// composition (CellSceneComposition). Each source scene already carries
    /// absolute world-space matrices from its own cell build, so merging
    /// needs no re-transform. Groups with the same mesh + material fold
    /// together (adjacent cells placing the same model share one instanced
    /// draw); `residencyAllocations` still dedups across the merged lists.
    public init(merging scenes: [RenderScene]) {
        var opaque = GroupAccumulator()
        var alphaTested = GroupAccumulator()
        var grass = GrassGroupAccumulator()
        for scene in scenes {
            for group in scene.opaque {
                opaque.add(group: group)
            }
            for group in scene.alphaTested {
                alphaTested.add(group: group)
            }
            for group in scene.grass {
                grass.add(group)
            }
        }
        self.opaque = opaque.groups
        self.alphaTested = alphaTested.groups
        terrain = scenes.flatMap(\.terrain)
        water = scenes.flatMap(\.water)
        sky = scenes.lazy.compactMap(\.sky).first
        lighting = scenes.lazy.compactMap(\.lighting).first
        lights = SceneLights(scenes.flatMap(\.pointLights))
        exteriorLightFade = scenes.lazy.compactMap(\.exteriorLightFade).first
        self.grass = grass.groups
        particles = scenes.flatMap(\.particles)
        animations = scenes.flatMap(\.animations)
        // Room indices belong to one graph, so two graphs turn room culling off.
        let graphs = scenes.compactMap(\.rooms)
        rooms = graphs.count == 1 ? graphs.first : nil
        terrainLODBrightness = scenes.lazy.compactMap(\.terrainLODBrightness).first
        referencePlacements = scenes.reduce(into: [:]) { merged, scene in
            merged.merge(scene.referencePlacements) { kept, _ in kept }
        }
    }

    /// The placed lights, each on an animated node where that node was last.
    public var pointLights: [RenderPointLight] {
        lights.current
    }

    /// CPU light culling: stable distance order, original scene order as
    /// tie-break. The renderer reads `nearestPointLightPick` instead.
    public func nearestPointLights(to position: SIMD3<Float>, limit: Int) -> [RenderPointLight] {
        let pick = nearestPointLightPick(to: position, limit: limit)
        return (0 ..< pick.count).map { pointLights[Int(pick.indices[$0])] }
    }

    /// Per-draw uniform ring slots one frame can need: one per group + terrain item, and a
    /// second one for a group whose sky statics can draw both whole and fading.
    public var drawCount: Int {
        opaque.count + alphaTested.count + alphaTested.count(where: \.changesPass)
            + terrain.count + water.count + grass.count + particles.count
    }

    /// Static instances across all groups — sizes the renderer's
    /// per-instance transform ring.
    public var instanceCount: Int {
        opaque.reduce(0) { $0 + $1.instances.count }
            + alphaTested.reduce(0) { $0 + $1.instances.count }
            + grass.reduce(0) { $0 + $1.instances.count }
    }

    /// Every GPU allocation the scene touches, deduplicated, for the residency set.
    public var residencyAllocations: [any MTLAllocation] {
        var seen = Set<ObjectIdentifier>()
        var allocations: [any MTLAllocation] = []
        // One allocation at a time: a temporary list per group was built and freed
        // for every group of the scene.
        func add(_ resource: any MTLAllocation) {
            if seen.insert(ObjectIdentifier(resource)).inserted {
                allocations.append(resource)
            }
        }
        func add(_ resources: [any MTLAllocation]) {
            for resource in resources {
                add(resource)
            }
        }
        for list in [opaque, alphaTested] {
            for group in list {
                add(group.mesh.vertexBuffer)
                add(group.mesh.indexBuffer)
                group.material.forEachTexture { add($0) }
                if let skinning = group.mesh.skinningBuffer {
                    add(skinning)
                }
                if let matrices = group.mesh.boneMatrixBuffer {
                    add(matrices)
                }
                if let morph = group.faceMorph {
                    add(morph.buffer)
                }
            }
        }
        for item in terrain {
            add([
                item.mesh.vertexBuffer, item.mesh.indexBuffer,
                item.weightsBuffer, item.material.diffuse
            ])
            add(item.layerTextures)
            add([item.normals.base] + item.normals.layers)
        }
        for item in water {
            add([item.mesh.vertexBuffer, item.mesh.indexBuffer])
        }
        for group in grass {
            add([
                group.mesh.vertexBuffer, group.mesh.indexBuffer,
                group.material.diffuse
            ])
        }
        for particle in particles {
            add(particle.residencyAllocations)
        }
        return allocations
    }
}
