// Per-cell trigger volumes, kept apart from the static collision hot path.
// Two sources feed one `TriggerVolumeSet`: shape phantoms in placed NIFs, which the
// static build drops, and `XPRM` primitives on the REFR itself
// (docs/skyrim/formats/placed-references.md). Both run in the same build-queue call.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldState
import simd

/// Both immutable collision products of one cell build. They are produced
/// together because they share the same reference list and the same NIF cache,
/// and travel together onto the `CellScene`.
nonisolated public struct CellCollisionBuild: Sendable {
    public let staticCollision: StaticCollisionSet
    public let triggerVolumes: TriggerVolumeSet
    /// What only the use key's pick meets, such as the clickable boxes on layer 15.
    public var pickVolumes: StaticCollisionSet = .empty
    /// Bodies of this cell the dynamic world simulates. Empty for a build with
    /// no reference retention, because a simulated body needs the
    /// `ReferenceKey` the entries carry.
    public var dynamicBodies: [DynamicBodyPlacement] = []
    /// The collision of the references that ride a vehicle, moved with them each frame.
    public var vehicles: [CellVehicleCollision] = []
    /// The sequence doors' collision, whose leaves move.
    public var doors: [CellDoorCollision] = []
    public var trapBodies: [CellTrapBody] = []
}

nonisolated extension NIFCollisionBody {
    fileprivate var pickLayer: UInt8 {
        carrier == .shapePhantom ? worldFilter.layer : collisionLayer
    }

    /// The use key's pick meets the body, and nothing else does.
    fileprivate var isPickedOnly: Bool {
        (carrier == .shapePhantom || pickLayer == 15 || hasNoCollision)
            && !isPlayerSolid && StaticCollisionShape.isPicked(layer: pickLayer)
    }
}

nonisolated extension CellSceneBuilder.CellTriggerBuilder {
    /// The solid set and the trigger set for one cell, from the references a
    /// build settled on after runtime state was applied.
    nonisolated public func buildCollision(
        resolved: EffectiveReferences,
        location: CellSceneLocation
    ) -> CellCollisionBuild {
        owner.loadPhases.measure(.collision) {
            let followers = resolved.vehicleFollowers
            let products = owner.collisionBuilder.buildCollisionProducts(
                refs: resolved.references,
                location: location,
                // Without a key a towed cart gets no loose bodies: its tow rig moves it.
                keys: resolved.entries.reduce(into: [:]) { keys, entry in
                    guard !followers.contains(entry.formID.rawValue) else { return }
                    keys[entry.formID] = entry.key
                },
                motionTypes: resolved.motionTypes
            )
            let split = CellVehicleCollision.split(
                products.collision,
                followers: resolved.references.reduce(into: [:]) { placements, ref in
                    guard followers.contains(ref.formID.rawValue) else { return }
                    placements[ref.formID] = MatrixMath.placement(
                        position: ref.placement.position, rotation: ref.placement.rotation,
                        scale: ref.scale
                    )
                }
            )
            let doorCollision = owner.collisionBuilder.doorCollision
            let moving = doorCollision.movingCollisionSources(in: resolved.references)
            let doors = doorCollision.splitDoorCollision(
                split.fixed, refs: resolved.references, sources: moving
            )
            let walls = solidPrimitives(refs: resolved.references)
            var solid = doors.fixed.adding(walls)
            solid.fixedBodyBounds = Self.markerBodyBounds(refs: resolved.references)
                .reduce(products.collision.fixedBodyBounds) { $0?.union($1) ?? $1 }
            var build = CellCollisionBuild(
                staticCollision: solid,
                triggerVolumes: buildTriggerVolumes(
                    refs: resolved.references, entries: resolved.entries, location: location
                ),
                dynamicBodies: products.dynamicBodies,
                vehicles: split.vehicles,
                doors: doors.doors
            )
            build.trapBodies = products.trapBodies.map { body in
                var body = body
                body.leaf = moving[body.reference]?.part(body.targetBlock)
                return body
            }
            build.pickVolumes = StaticCollisionSet(
                location: location, shapes: pickVolumes(refs: resolved.references),
                stats: StaticCollisionStats()
            )
            return build
        }
    }

    /// Every authored trigger volume of one cell, primitives first, then mesh
    /// bodies, each in reference order. `refs` has runtime deltas applied; a
    /// reference with no `entries` key names nothing, so it is counted and skipped.
    nonisolated public func buildTriggerVolumes(
        refs: [PlacedReference],
        entries: [RuntimeReferenceEntry],
        location: CellSceneLocation
    ) -> TriggerVolumeSet {
        guard !refs.isEmpty else {
            return TriggerVolumeSet(location: location, volumes: [])
        }
        var keys: [FormID: ReferenceKey] = [:]
        keys.reserveCapacity(entries.count)
        for entry in entries {
            keys[entry.formID] = entry.key
        }
        var stats = TriggerVolumeStats()
        var volumes = primitiveTriggerVolumes(refs: refs, keys: keys, stats: &stats)
        volumes += meshTriggerVolumes(refs: refs, keys: keys, stats: &stats)
        return TriggerVolumeSet(location: location, volumes: volumes, stats: stats)
    }

    // MARK: - XPRM primitives

    /// Volumes authored on the REFR as an `XPRM` primitive. The game builds a primitive at
    /// scale 1 and ignores `XSCL` (docs/skyrim/physics/trigger-volumes.md#the-games-test).
    nonisolated private func primitiveTriggerVolumes(
        refs: [PlacedReference],
        keys: [FormID: ReferenceKey],
        stats: inout TriggerVolumeStats
    ) -> [TriggerVolume] {
        let roles = owner.modelIndex.collisionLayerRolesBuildingIfNeeded()
        var volumes: [TriggerVolume] = []
        for ref in refs {
            guard let primitive = ref.primitive else { continue }
            // A room marker's box is occlusion data, like a portal box.
            guard
                ref.base != RoomPortalGraphBuilder.roomMarker,
                primitive.type == .box || primitive.type == .sphere,
                roles.role(ofLayer: ref.details.collisionLayer) == .trigger
            else {
                stats.excludedPrimitiveCount += 1
                continue
            }
            guard let key = keys[ref.formID] else {
                stats.unkeyedReferenceCount += 1
                continue
            }
            guard let placed = Self.volume(of: primitive, on: ref, key: key) else {
                stats.degenerateVolumeCount += 1
                continue
            }
            volumes.append(placed)
            stats.primitiveVolumeCount += 1
        }
        return volumes
    }

    /// A box whose own angles are all 0 takes the plain box test, except on layer 23, and one
    /// with an empty side makes no volume. On the exact test an empty shape becomes a sphere
    /// of radius 1.
    nonisolated private static func volume(
        of primitive: PlacedReference.Primitive, on ref: PlacedReference, key: ReferenceKey
    ) -> TriggerVolume? {
        let isPlainBox = primitive.type == .box && ref.placement.rotation == .zero
            && ref.details.collisionLayer != projectileZoneLayer
        let size = primitive.halfExtents
        let geometry: NIFCollisionGeometry
        if isPlainBox {
            guard simd_abs(size).min() > 1e-7 else { return nil }
            geometry = .box(halfExtents: simd_abs(size))
        } else if primitive.type == .box, size.min() > 0 {
            geometry = .box(halfExtents: size)
        } else {
            geometry = .sphere(radius: primitive.type == .sphere && size.x > 0 ? size.x : 1)
        }
        var volume = TriggerVolume.placed(
            reference: key,
            formID: ref.formID,
            transform: MatrixMath.placement(
                position: ref.placement.position, rotation: ref.placement.rotation, scale: 1
            ),
            geometry: geometry
        )
        volume?.isAxisAligned = isPlainBox
        volume?.margin = isPlainBox ? 0 : TriggerVolume.primitiveMargin
        return volume
    }

    /// `L_PROJECTILEZONE`, whose boxes always take the exact test.
    static let projectileZoneLayer: UInt32 = 23

    /// Boxes and spheres whose `XTRI` layer blocks actors, placed as static collision.
    nonisolated func solidPrimitives(refs: [PlacedReference]) -> [StaticCollisionShape] {
        let roles = owner.modelIndex.collisionLayerRolesBuildingIfNeeded()
        return refs.flatMap { ref -> [StaticCollisionShape] in
            guard
                let primitive = ref.primitive, ref.details.room == nil,
                roles.role(ofLayer: ref.details.collisionLayer) == .solid,
                let geometry = Self.triggerGeometry(of: primitive)
            else { return [] }
            return StaticCollisionShape.placed(
                reference: ref.formID,
                transform: MatrixMath.placement(
                    position: ref.placement.position, rotation: ref.placement.rotation,
                    scale: ref.scale
                ),
                geometry: geometry,
                layer: UInt8(exactly: ref.details.collisionLayer ?? Self.transparentLayer)
            )
        }
    }

    /// `L_TRANSPARENT`, the layer of a `CollisionMarker` without `XTRI`.
    private static let transparentLayer: UInt32 = 3
    /// `L_ACTORZONE`, the layer of an activator's volume without `XTRI`.
    private static let actorZoneLayer: UInt32 = 22

    /// The shapes that are neither solid nor simulated, on the layers the pick meets
    /// (docs/skyrim/world/activation-pick.md#clickable-volumes).
    nonisolated private func pickVolumes(refs: [PlacedReference]) -> [StaticCollisionShape] {
        refs.flatMap(clickableShapes(of:)) + meshPickShapes(refs: refs)
    }

    /// The volume of an activator's `XPRM`. A box without rotation has no shape to meet.
    nonisolated private func clickableShapes(of ref: PlacedReference) -> [StaticCollisionShape] {
        let number = ref.details.collisionLayer ?? Self.actorZoneLayer
        let roles = owner.modelIndex.collisionLayerRolesBuildingIfNeeded()
        guard
            let primitive = ref.primitive, primitive.type == .box || primitive.type == .sphere,
            ref.base != Self.collisionMarker, ref.base != RoomPortalGraphBuilder.roomMarker,
            let layer = UInt8(exactly: number), StaticCollisionShape.isPicked(layer: layer),
            // `solidPrimitives` already placed it.
            roles.role(ofLayer: number) != .solid,
            let volume = Self.volume(of: primitive, on: ref, key: .player), !volume.isAxisAligned
        else { return [] }
        return StaticCollisionShape.placed(
            reference: ref.formID, transform: volume.transform, geometry: volume.geometry,
            layer: layer
        )
    }

    /// The bodies and phantoms of the placed meshes that block no one: those on layer 15, and
    /// those whose filter switches collision off, which the pick ignores.
    nonisolated private func meshPickShapes(refs: [PlacedReference]) -> [StaticCollisionShape] {
        guard let collisionModels = owner.collisionModels else { return [] }
        return owner.collisionBuilder.resolveCollisionPlacements(refs: refs)
            .flatMap { placement -> [StaticCollisionShape] in
                // The static pass already counted this model's load failure.
                guard
                    placement.ammunition == nil,
                    let model = attempt({ try collisionModels.model(path: placement.modelPath) })
                else { return [] }
                return model.bodies.filter(\.isPickedOnly).flatMap { body in
                    body.shapes.flatMap { shape in
                        StaticCollisionShape.placed(
                            reference: placement.reference,
                            transform: placement.transform * body.transform * shape.transform,
                            geometry: shape.geometry, layer: body.pickLayer,
                            isMeshTree: body.isMeshTree
                        )
                    }
                }
            }
    }

    /// `CollisionMarker`, the only base whose `XPRM` shape is a fixed body.
    private static let collisionMarker = FormID(0x000021)

    /// The boxes of the invisible walls, on every layer (docs/skyrim/ui/local-map.md).
    nonisolated private static func markerBodyBounds(refs: [PlacedReference]) -> [ModelBounds] {
        refs.flatMap { ref -> [ModelBounds] in
            guard
                ref.base == collisionMarker, ref.details.links["XATR"] == nil,
                let geometry = ref.primitive.flatMap(triggerGeometry(of:))
            else { return [] }
            return StaticCollisionShape.placed(
                reference: ref.formID,
                transform: MatrixMath.placement(
                    position: ref.placement.position, rotation: ref.placement.rotation,
                    scale: ref.scale
                ),
                geometry: geometry
            ).map(\.bounds)
        }
    }

    /// The geometry an `XPRM` primitive stands for. Only `box` and `sphere` are
    /// gameplay triggers; the rest are counted exclusions
    /// (docs/skyrim/physics/trigger-volumes.md). A sphere's radius is `halfExtents.x`:
    /// all 137 spheres in `Skyrim.esm` store one value on every axis.
    nonisolated static func triggerGeometry(
        of primitive: PlacedReference.Primitive
    ) -> NIFCollisionGeometry? {
        switch primitive.type {
        case .box:
            .box(halfExtents: primitive.halfExtents)
        case .sphere:
            .sphere(radius: primitive.halfExtents.x)
        case .none, .portalBox, .line:
            nil
        }
    }

    // MARK: - Phantoms of placed NIFs

    /// Trigger volumes from the shape phantoms of the cell's placed NIFs whose layer is a
    /// trigger. A rigid body on the trigger layer sends no event. The models come from the
    /// `NIFCollisionLibrary` cache that the static build filled.
    nonisolated private func meshTriggerVolumes(
        refs: [PlacedReference],
        keys: [FormID: ReferenceKey],
        stats: inout TriggerVolumeStats
    ) -> [TriggerVolume] {
        guard let collisionModels = owner.collisionModels else { return [] }
        let roles = owner.modelIndex.collisionLayerRolesBuildingIfNeeded()
        let isTrigger = { (body: NIFCollisionBody) in
            body.phantomLayer.map(roles.isTrigger(phantomLayer:)) ?? false
        }
        var volumes: [TriggerVolume] = []
        for placement in owner.collisionBuilder.resolveCollisionPlacements(refs: refs) {
            // The static pass already counted this model's load failure.
            guard
                let model = attempt({ try collisionModels.model(path: placement.modelPath) }),
                model.bodies.contains(where: isTrigger) else { continue }
            guard let key = keys[placement.reference] else {
                stats.unkeyedReferenceCount += 1
                continue
            }
            for body in model.bodies where isTrigger(body) {
                for shape in body.shapes {
                    let placed = TriggerVolume.placed(
                        reference: key,
                        formID: placement.reference,
                        transform: placement.transform * body.transform * shape.transform,
                        geometry: shape.geometry
                    )
                    guard let placed else {
                        stats.degenerateVolumeCount += 1
                        continue
                    }
                    volumes.append(placed)
                    stats.meshVolumeCount += 1
                }
            }
        }
        return volumes
    }
}
