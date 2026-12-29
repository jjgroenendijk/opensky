import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyEffects
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
public import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `EffectsBlastsAdapter` reads from the session.
@MainActor
public protocol EffectsBlastsHost: AnyObject, SendableMetatype {
    var effects: any EffectsPort { get }
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var combatWorld: any CombatWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hazardWorld: any HazardWorldPort { get }
    var hazards: any HazardPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
public struct EffectsBlastsAdapter {
    public let game: any EffectsBlastsHost
    public let state: EffectsPartState
}

extension EffectsBlastsAdapter {
    /// A ghost NPC is left out. The player always counts.
    public func explosionTargets() -> [MeleeTarget] {
        game.hazardWorld.hazardCandidates().filter { target in
            target.key == .player
                || game.scripts.bridge?.actorFlags(of: target.key)?.contains(.ghost) != true
        }
    }

    public func explosionViewer() -> SIMD3<Float>? {
        state.cameraPosition
    }

    func applyExplosionDamage(
        _ amount: Float, to target: ReferenceKey, from owner: ReferenceKey?
    ) -> Bool {
        game.combat.applyHealthDamage(amount, to: target, attacker: actor(owner))
    }

    /// An object that made the blast is no aggressor.
    func queueExplosionHit(_ hit: ScriptHitEvent) {
        var hit = hit
        hit.isFromNobody = hit.isFromNobody || actor(hit.aggressor) == nil
        game.scripts.runtime?.queueOnHit(hit)
    }

    func passExplosionCause(_ cause: ReferenceKey, to object: ReferenceKey) {
        guard let cause = actor(cause) else { return }
        game.scripts.bridge?.setActorCause(cause, on: object)
    }

    func causeSet(on explosion: ReferenceKey) -> ReferenceKey? {
        actor(game.scripts.bridge?.actorCause(of: explosion))
    }

    /// An actor is the owner of its blast, so only an object hands on a cause. A projectile in
    /// flight that a script placed has a cause, but no entry in a cell.
    func objectCause(of maker: ReferenceKey) -> ReferenceKey? {
        guard
            maker != .player, game.streamer.referenceEntry(key: maker)?.placedActor == nil
        else { return nil }
        return game.scripts.bridge?.actorCause(of: maker)
    }

    /// A record without a sound level sounds at the normal level.
    public func noteExplosionSound(owner: ReferenceKey, level: UInt32?, at position: SIMD3<Float>) {
        BlastSenses(owner: self).noteExplosionSound(by: owner, level: level, at: position)
    }

    /// The sound index is built from the base plugin, so only its sounds play.
    public func playExplosionSound(_ sound: ReferenceKey, at position: SIMD3<Float>) {
        BlastObjects(owner: self).playExplosionSound(sound, at: position)
    }

    public func startExplosionImageSpace(
        _ modifier: ReferenceKey, strength: Float, target: SIMD3<Float>? = nil,
        model: String? = nil
    ) {
        BlastSenses(owner: self)
            .startExplosionImageSpace(modifier, strength: strength, target: target, model: model)
    }

    public func placeExplosionHazard(
        _ hazard: ReferenceKey, at position: SIMD3<Float>, cause: ReferenceKey?
    ) -> Bool {
        guard let spec = game.hazardWorld.hazardSpec(for: hazard) else { return false }
        var placement = HazardPlacement(id: state.nextHazardKey(), spec: spec, position: position)
        placement.creator = actor(cause)
        game.hazards.spawn(placement)
        return true
    }

    /// `key` when it is an actor. An object is nobody to blame.
    func actor(_ key: ReferenceKey?) -> ReferenceKey? {
        guard let key, key != .player else { return key }
        return game.streamer.referenceEntry(key: key)?.placedActor == nil ? nil : key
    }

    /// A thin sphere swept along the line through the static world.
    public func explosionObstruction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
        BlastSenses(owner: self).explosionObstruction(from: start, to: end)
    }

    /// The resident placed objects with `DEST` data inside the radius. Actors are left out.
    public func explosionObjects(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
        BlastObjects(owner: self).explosionObjects(within: radius, of: center)
    }

    public func applyDestructionDamage(
        _ amount: Float, to object: ReferenceKey, by attacker: ReferenceKey?
    ) -> Bool {
        ObjectDamage(scripts: game.scripts, story: game.storyWorld)
            .deal(amount, to: object, by: attacker)
    }

    /// The spell targets whose collision overlaps `bounds`, then the trigger volumes.
    public func coneObjects(overlapping bounds: ModelBounds) -> [ConeObject] {
        ConeObjects(game: game).objects(overlapping: bounds)
    }

    public func formsHaveKeyword(_ forms: [ReferenceKey], keyword: ReferenceKey) -> Bool {
        guard let bridge = game.scripts.bridge else { return false }
        return forms.contains { bridge.formHasKeyword($0, keyword: keyword) == true }
    }

    /// A new reference at the blast, in its cell or the cell around the point. It blames
    /// the explosion's cause.
    public func placeExplosionObject(_ placement: ExplosionObjectPlacement) -> Bool {
        BlastObjects(owner: self).placeExplosionObject(placement)
    }

    public func showExplosionModel(
        _ path: String, at position: SIMD3<Float>, seconds: Float
    ) {
        game.effects.showModel(path, at: .point(position), cause: .explosion, duration: seconds)
    }

    /// Above every visual effect instance id, so a projectile keeps its own particles.
    static let projectileInstanceBase = 1 << 30
    static let runeInstanceBase = (1 << 30) + (1 << 27)
    static let beamInstanceBase = (1 << 30) + (1 << 28)
    /// The smallest light falloff exponent; at 0 the light would not fade at all.
    private static let flattestFalloff: Float = 0.01
    /// A projectile slower than this, squared, has no direction of its own.
    private static let stillSpeedSquared: Float = 1e-6

    /// Each live projectile's model along its velocity, then each beam at its hand. A beam's
    /// own flight only carries its hit, so it draws nothing.
    public func projectileModels() -> [VisualEffectModel] {
        game.combat.liveProjectiles.compactMap { projectile in
            guard
                projectile.profile.kind != .beam,
                let model = projectile.profile.visuals.model
            else { return nil }
            let along = simd_length_squared(projectile.state.velocity) > Self.stillSpeedSquared
                ? projectile.state.velocity : projectile.launchDirection
            var shown = VisualEffectModel(
                path: model,
                transform: VisualEffectRuntime.facing(projectile.position, forward: along)
                    * simd_float4x4(diagonal: SIMD4(
                        SIMD3(repeating: projectile.profile.visuals.scale),
                        1
                    )),
                instanceID: Self.projectileInstanceBase + projectile.id
            )
            shown.addOns = .whenFlagged
            shown.hidesTrail = projectile.hidesTrail
            return shown
        } + beamModels()
    }

    /// The beam along its aim, its shapes stretched to its length, fading by its alpha.
    private func beamModels() -> [VisualEffectModel] {
        game.effects.beams.map { beam in
            var model = VisualEffectModel(
                path: beam.model,
                transform: VisualEffectRuntime.facing(beam.origin, forward: beam.direction),
                instanceID: Self.beamInstanceBase + beam.id
            )
            model.fadeOut = 1 - beam.alpha
            model.beamLength = beam.length
            model.addOns = .whenFlagged
            return model
        }
    }

    /// The flight lights of live projectiles, then the muzzle and blast flashes.
    public func projectileAndFlashLights() -> [RenderPointLight] {
        let plugin = game.combat.explosions.itemPlugin
        let records = game.effects.records
        let flying = game.combat.liveProjectiles.compactMap { projectile in
            records.resolve(projectile.profile.visuals.light, fromPlugin: plugin).flatMap {
                renderLight($0, at: projectile.position, strength: 1)
            }
        }
        let flashes = game.effects.flashLights.compactMap {
            renderLight(
                $0.light, at: $0.position, strength: $0.strength, replacesFade: $0.replacesFade
            )
        }
        let beams = game.effects.beams.compactMap { beam in
            beam.light.flatMap {
                renderLight(
                    $0, at: beam.origin + beam.direction * LightningBeam.lightY,
                    strength: beam.alpha
                )
            }
        }
        let flames = game.effects.flames.compactMap { flame in
            flame.light.flatMap { light in
                let node = game.effects.lightNodes(ofModel: flame.model)?.light
                    ?? matrix_identity_float4x4
                let place = (flame.transform * node).columns.3
                return renderLight(light, at: SIMD3(place.x, place.y, place.z), strength: 1)
            }
        }
        return flying + flashes + beams + flames + hazardLights()
    }

    /// The light of each hazard at its model's light node. The end of a hazard takes its
    /// fade value away.
    private func hazardLights() -> [RenderPointLight] {
        game.effects.hazards.compactMap { hazard in
            guard
                let key = hazard.shown.look.light,
                case let .plugin(name, objectID) = key,
                let record = game.effects.records.lights
                    .record(ResolvedFormID(plugin: name, objectID: objectID))?.record,
                record.shinesWhenPlaced, record.radius > 0, record.fade > hazard.lightLoss
            else { return nil }
            let node = hazard.shown.look.model.flatMap {
                game.effects.lightNode(ofModel: $0, effect: hazard.instanceID)
            } ?? matrix_identity_float4x4
            let place = hazard.shown.transform * node
            var animation = RenderLightAnimation(
                light: record, reference: UInt32(hazard.instanceID)
            )
            animation?.placement = place
            return RenderPointLight(
                position: SIMD3(place.columns.3.x, place.columns.3.y, place.columns.3.z),
                radius: Float(record.radius),
                color: record.addedColor * (record.fade - hazard.lightLoss),
                falloffExponent: max(Self.flattestFalloff, record.falloffExponent),
                animation: animation
            )
        }
    }

    /// One `LIGH` at `position`, its colour scaled by `strength`, and by its own fade value
    /// unless `replacesFade`; nil for a dark light.
    public func renderLight(
        _ key: ReferenceKey, at position: SIMD3<Float>, strength: Float,
        replacesFade: Bool = false
    ) -> RenderPointLight? {
        guard
            case let .plugin(name, objectID) = key,
            let record = game.effects.records.lights
                .record(ResolvedFormID(plugin: name, objectID: objectID))?.record,
            record.radius > 0
        else { return nil }
        return RenderPointLight(
            position: position, radius: Float(record.radius),
            color: record.color * (replacesFade ? 1 : max(0, record.fade)) * max(0, strength),
            falloffExponent: max(Self.flattestFalloff, record.falloffExponent)
        )
    }

    public func showMuzzleFlash(
        _ visuals: ProjectileVisuals, at position: SIMD3<Float>, along direction: SIMD3<Float>
    ) {
        let flash = MuzzleFlash(
            model: visuals.muzzleFlashModel,
            light: game.effects.records.resolve(
                visuals.muzzleFlashLight,
                fromPlugin: game.combat.explosions.itemPlugin
            ),
            duration: visuals.muzzleFlashDuration
        )
        game.effects.showMuzzleFlash(flash, at: position, along: direction)
    }

    public func showExplosionLight(
        _ light: ReferenceKey, at position: SIMD3<Float>, seconds: Float
    ) {
        var flash = FlashLight(light: light, position: position, duration: seconds)
        flash.replacesFade = true
        game.effects.addFlashLight(flash)
    }

    /// The blast's `IPDS` on the ground below it, as an impact with no material.
    public func playExplosionImpact(_ dataSet: ReferenceKey, at position: SIMD3<Float>) {
        guard
            let id = game.effects.records.loadOrderFormID(dataSet),
            let resolved = game.combat.projectileImpacts?
                .resolve(dataSet: id, material: nil)
        else { return }
        game.combatWorld.playImpact(resolved, at: position)
    }
}

extension EffectsBlastsAdapter {
    /// What a blast tells the senses: its sound to the perception, its image space and
    /// model to the view, and whether the static world hides it.
    struct BlastSenses {
        /// The radius of the sphere that tests a blast's line of sight.
        static let sightProbeRadius: Float = 1

        let owner: EffectsBlastsAdapter

        func noteExplosionSound(
            by source: ReferenceKey, level: UInt32?, at position: SIMD3<Float>
        ) {
            guard let runtime = owner.game.perception.runtime else { return }
            let level = level.flatMap(DetectionSoundLevel.init(rawValue:)) ?? .normal
            runtime.noteSoundEvent(
                owner: source, level: runtime.settings.actionSound(for: level), at: position
            )
        }

        func startExplosionImageSpace(
            _ modifier: ReferenceKey, strength: Float, target: SIMD3<Float>?, model: String?
        ) {
            let game = owner.game
            guard
                let gameSession = game.gameSession,
                let adapter = game.effects.records.imageSpaceAdapters.record(modifier)
            else { return }
            gameSession.imageSpace.modifiers.start(
                adapter.record, key: modifier, strength: strength,
                target: target.map { ModifierTarget(point: $0, model: model) }
            )
        }

        func explosionObstruction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
            let offset = end - start
            let length = simd_length(offset)
            guard length > Self.sightProbeRadius else { return nil }
            return owner.game.combat.sweepProjectile(.sphere(
                center: start, radius: Self.sightProbeRadius, direction: offset / length,
                maximumDistance: length
            ))?.distance
        }
    }

    /// Plays explosion sounds and finds and places the objects an explosion touches.
    struct BlastObjects {
        let owner: EffectsBlastsAdapter

        func playExplosionSound(_ sound: ReferenceKey, at position: SIMD3<Float>) {
            let game = owner.game
            guard
                case let .plugin(name, objectID) = sound,
                name == EffectsBasePlugin.name.lowercased() else { return }
            game.audio.soundDirector?.forcePlaySound(formID: FormID(objectID), position: position)
        }

        func explosionObjects(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
            let game = owner.game
            guard radius > 0, let bridge = game.scripts.bridge else { return [] }
            let streamer = game.streamer
            let entries = streamer.interiorScene.map { $0.references.sortedEntries() }
                ?? streamer.composition.cells.values.flatMap { $0.references.sortedEntries() }
            return entries.compactMap { entry in
                guard
                    let position = entry.placedReference?.placement.position,
                    simd_distance(position, center) <= radius, !isGone(entry.key, bridge)
                else { return nil }
                return MeleeTarget(key: entry.key, feet: position)
            }
        }

        /// A destroyed or a disabled object takes no hit.
        private func isGone(
            _ key: ReferenceKey, _ bridge: some PapyrusWorldStateBridgePort
        ) -> Bool {
            bridge.scriptedState(of: key).flag(ScriptedStateName.destroyed) == true
                || bridge.referenceState(for: key)?.isVisible == false
        }

        func placeExplosionObject(_ placement: ExplosionObjectPlacement) -> Bool {
            let game = owner.game
            guard let formID = game.effects.records.loadOrderFormID(placement.base) else {
                return false
            }
            let position = placement.position
            let cell = placement.location ?? game.streamer.interiorScene?.location
                ?? .exterior(CellCoordinate(containing: position))
            if let profile = game.combat.items?.projectileProfile(formID) {
                return launch(profile, from: placement, in: cell)
            }
            let spawn = ReferenceSpawnState(
                base: formID, location: cell, worldspace: game.streamer.residentWorldspace,
                placement: PlacedReference.Placement(
                    position: position,
                    rotation: placement.rotation
                )
            )
            let key = game.worldState.allocateGeneratedKey()
            game.worldState.set(spawn, for: key, in: cell)
            if let cause = owner.actor(placement.cause) {
                game.scripts.bridge?.setActorCause(cause, on: key)
            }
            return true
        }

        /// A `PROJ` placed object flies from the blast along the placement's rotation, as a
        /// shot nobody fired: the explosion's base stands in for the shooter.
        private func launch(
            _ profile: ProjectileProfile, from placement: ExplosionObjectPlacement,
            in cell: CellSceneLocation
        ) -> Bool {
            guard let runtime = owner.game.combat.archery else { return false }
            var payload = ArrowPayload(
                damage: ArcheryDamage.resolve(bowDamage: 0, arrowDamage: 0)
            )
            payload.spendsAmmunition = false
            let shooter = ProjectileShooter(
                key: placement.base, origin: placement.position,
                aim: ExplosionObjectPlacement.direction(of: placement.rotation),
                isFirstPerson: false, location: cell
            )
            let shot = ProjectileShot(profile: profile, payload: .arrow(payload))
            return runtime.projectiles.fire(shot, from: shooter) != nil
        }
    }
}

/// The placed objects a cone treats on its own. See
/// docs/skyrim/magic/spell-delivery.md#cones-and-walls.
struct ConeObjects {
    /// The base records that take a cone's spell.
    static let spellTargetTypes: Set<FourCC> = ["ACTI", "TACT", "FLOR", "FURN", "DOOR", "CONT"]

    let game: any EffectsBlastsHost

    func objects(overlapping bounds: ModelBounds) -> [ConeObject] {
        spellTargets(overlapping: bounds) + triggers(overlapping: bounds)
    }

    private func spellTargets(overlapping bounds: ModelBounds) -> [ConeObject] {
        let streamer = game.streamer
        guard let records = streamer.placedRecords else { return [] }
        var boxes: [FormID: ModelBounds] = [:]
        var order: [FormID] = []
        for shape in streamer.collision.collisionCandidates(overlapping: bounds) {
            if let box = boxes[shape.reference] {
                boxes[shape.reference] = box.union(shape.bounds)
            } else {
                boxes[shape.reference] = shape.bounds
                order.append(shape.reference)
            }
        }
        return order.compactMap { reference in
            guard
                let box = boxes[reference],
                let entry = streamer.referenceEntry(formID: reference),
                let base = entry.placedReference?.base,
                let type = records.recordType(ofBase: base),
                Self.spellTargetTypes.contains(type)
            else { return nil }
            return ConeObject(key: entry.key, reference: reference, bounds: box, kind: .spellTarget)
        }
    }

    private func triggers(overlapping bounds: ModelBounds) -> [ConeObject] {
        var seen: Set<ReferenceKey> = []
        let records = game.streamer.placedRecords
        return game.streamer.collision.triggerCandidates(overlapping: bounds).compactMap { volume in
            guard seen.insert(volume.reference).inserted else { return nil }
            var object = ConeObject(
                key: volume.reference, reference: volume.formID, bounds: volume.bounds,
                kind: .hitEventOnly
            )
            object.keyword = records?.activatorKeyword(for: volume.reference)
                .flatMap { game.scripts.bridge?.referenceKey(forFormID: $0) }
            object.takesSpell = object.keyword != nil
            return object
        }
    }
}
