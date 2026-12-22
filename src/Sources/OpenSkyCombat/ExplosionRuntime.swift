// Detonates explosions: damage with falloff, both sounds, the image-space
// modifier when the blast reaches the player, and a placed hazard. One
// entry point serves projectiles, area spells, and agent control.
// See docs/skyrim/formats/explosions.md, section "Runtime".

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import simd

@MainActor
public final class ExplosionRuntime {
    public static let reportLimit = 8
    /// `EXPL` `DATA` flag Ignore Image Space Swap.
    static let ignoreSwapFlag: UInt32 = 0x40
    /// `EXPL` `DATA` flag Ignore LOS.
    static let ignoreLineOfSightFlag: UInt32 = 0x10
    /// `EXPL` `DATA` flag Chain.
    static let chainFlag: UInt32 = 0x80
    /// `EXPL` `DATA` flag 0x01: both radii are in game units; clear, they are in feet.
    static let unitsFlag: UInt32 = 0x01
    /// `fBSUnitsPerFoot`.
    static let unitsPerFoot: Float = 22
    /// How far below its spawn point a physics debris piece looks for the ground.
    static let groundReach: Float = 4096

    public weak let world: (any ExplosionWorld)?
    /// The load-order effect records. Empty without game data.
    public let records: EffectRecordStore
    /// The plugin raw item links (a PROJ's explosion) are written in.
    public let itemPlugin: String
    public private(set) var reports: [ExplosionReport] = []
    public private(set) var debris: [DebrisPiece] = []
    public private(set) var detonationTotal = 0
    var seed: UInt64 = 0x0E5D_1A57
    /// The push settings and the readout log. Nil pushes nothing.
    public var impulses: ImpulseRuntime?
    public var imageSpaceSwap = ExplosionImageSpaceSwap()
    /// The projectiles in flight, which a blast can break. Weak: they own this runtime.
    weak var projectiles: ProjectileRuntime?
    /// Placed objects the session could not put into the world.
    private(set) var skippedPlacements = 0

    public init(
        records: EffectRecordStore = .empty,
        itemPlugin: String = "Skyrim.esm",
        world: (any ExplosionWorld)? = nil
    ) {
        self.records = records
        self.itemPlugin = itemPlugin
        self.world = world
    }

    /// The explosion a raw link in the item plugin names.
    public func spec(itemLink id: FormID?) -> ExplosionSpec? {
        records.resolve(id, fromPlugin: itemPlugin).flatMap(spec(for:))
    }

    public func spec(for key: ReferenceKey) -> ExplosionSpec? {
        guard let resolved = records.explosions.record(key) else { return nil }
        return Self.spec(resolved, key: key, records: records)
    }

    /// Detonates `spec` at `position` and returns what it did.
    @discardableResult
    public func detonate(
        _ spec: ExplosionSpec,
        at position: SIMD3<Float>,
        cause: ExplosionCause,
        origin: ExplosionOrigin = ExplosionOrigin()
    ) -> ExplosionReport {
        detonationTotal += 1
        let radius = spec.radius
        let (reached, shielded) = reach(spec, at: position, origin: origin)
        let damaged = damage(spec, reached: reached, at: position, origin: origin)
        var enchanted: [ReferenceKey] = []
        if let enchantment = spec.enchantment, !reached.isEmpty {
            enchanted = world?.castExplosionEnchantment(
                enchantment, from: origin.shooter, on: reached.map(\.key)
            ) ?? []
        }
        let broken = damageObjects(spec, at: position, origin: origin)
        for sound in spec.sounds {
            world?.playExplosionSound(sound, at: position)
        }
        // A projectile's blast is its shooter's event already; a spell's or a script's
        // blast is one only when it has an owner (docs/skyrim/ai/detection-events.md).
        if cause != .projectile, let owner = origin.cause ?? origin.shooter {
            world?.noteExplosionSound(owner: owner, level: spec.soundLevel, at: position)
        }
        if let model = spec.model {
            world?.showExplosionModel(model, at: position)
        }
        if let light = spec.light {
            world?.showExplosionLight(light, at: position)
        }
        if let dataSet = spec.impactDataSet {
            world?.playExplosionImpact(dataSet, at: position)
        }
        push(spec, radius: radius, at: position, source: origin.struck)
        let strength = reached.contains { $0.key == .player }
            ? startImageSpace(spec, at: position) : nil
        let swapped = startImageSpaceSwap(spec, at: position)
        let hazard = placeHazard(spec, at: position)
        let objectPlaced = placeObject(spec, at: position, origin: origin)
        var report = ExplosionReport(
            name: spec.name, cause: cause, position: position, damaged: damaged,
            soundsPlayed: world == nil ? 0 : spec.sounds.count, imageSpaceStrength: strength,
            hazardPlaced: hazard
        )
        report.swapApplied = swapped
        report.shielded = shielded
        report.objectsDamaged = broken
        report.objectPlaced = objectPlaced
        report.enchanted = enchanted
        reports.append(report)
        if reports.count > Self.reportLimit {
            reports.removeFirst(reports.count - Self.reportLimit)
        }
        return report
    }

    /// Spawns the copies of one DEBR record at `position` for an asked total of `count`,
    /// each `scale` big. Returns how many copies it made.
    @discardableResult
    public func throwDebris(
        _ key: ReferenceKey, at position: SIMD3<Float>, scale: Float, count: Int
    ) -> Int {
        guard let record = records.debris.record(key)?.record else { return 0 }
        seed &+= 1
        let below = position - SIMD3(0, 0, Self.groundReach)
        let floor = world?.explosionObstruction(from: position, to: below).map { position.z - $0 }
        let pieces = DebrisSelection.spawn(
            record.models,
            DebrisSpawn(total: count, center: position, scale: scale, floor: floor),
            seed: seed
        )
        debris += pieces
        return pieces.count
    }

    /// Advances the debris and drops the pieces whose time ran out.
    public func advance(_ seconds: Float) {
        guard !debris.isEmpty else { return }
        debris = DebrisSelection.step(debris, seconds: seconds)
    }

    /// Destruction damage on each destructible object in the radius: the blast's damage
    /// times its falloff and the shooter's skill.
    private func damageObjects(
        _ spec: ExplosionSpec, at position: SIMD3<Float>, origin: ExplosionOrigin
    ) -> [ReferenceKey: Float] {
        guard spec.damage > 0, spec.radius > 0, let world else { return [:] }
        let scale = ExplosionSkill.scale(skill: origin.skill, isPlayer: origin.shooter == .player)
        projectiles?.pendingBlasts.append(
            ProjectileBlast(position: position, radius: spec.radius, damage: spec.damage * scale)
        )
        var damaged: [ReferenceKey: Float] = [:]
        for object in world.explosionObjects(within: spec.radius, of: position) {
            let amount = ExplosionFalloff.damage(
                spec.damage, radius: spec.radius, distance: simd_distance(object.feet, position)
            ) * scale
            if amount > 0, world.applyDestructionDamage(amount, to: object.key) {
                damaged[object.key] = amount
            }
        }
        return damaged
    }

    /// A placed object that is neither a hazard nor debris becomes a new reference.
    private func placeObject(
        _ spec: ExplosionSpec, at position: SIMD3<Float>, origin: ExplosionOrigin
    ) -> Bool {
        guard case let .other(base, _) = spec.placement else { return false }
        let placement = ExplosionObjectPlacement(
            base: base, position: position, location: origin.location,
            rotation: ExplosionObjectPlacement.rotation(facing: origin.direction),
            ownerSource: origin.owner ?? origin.shooter
        )
        guard world?.placeExplosionObject(placement) == true else {
            skippedPlacements += 1
            return false
        }
        return true
    }

    /// The explosion's own modifier, for a blast that reached the player. Its strength
    /// is measured to the player's feet, in the kill cam too.
    private func startImageSpace(_ spec: ExplosionSpec, at position: SIMD3<Float>) -> Float? {
        guard let modifier = spec.imageSpaceModifier, let world else { return nil }
        let viewer = playerFeet ?? world.explosionViewer() ?? position
        let strength = ExplosionFalloff.imageSpaceStrength(
            radius: spec.imageSpaceRadius, distance: simd_distance(viewer, position)
        )
        guard strength > 0 else { return nil }
        world.startExplosionImageSpace(
            modifier, strength: strength, target: position, model: spec.model
        )
        return strength
    }

    /// The fixed modifier at full strength when the blast is close enough to the player,
    /// or to the camera while the kill cam plays.
    private func startImageSpaceSwap(_ spec: ExplosionSpec, at position: SIMD3<Float>) -> Bool {
        guard imageSpaceSwap.modifier != nil, let world else { return false }
        let player = world.isKillCamPlaying ? nil : playerFeet
        let viewer = player ?? world.explosionViewer() ?? position
        let power = ExplosionFalloff.swapPower(
            radius: spec.radius, distance: simd_distance(viewer, position)
        )
        guard
            imageSpaceSwap.applies(power: power, ignored: spec.ignoresImageSpaceSwap),
            let modifier = imageSpaceSwap.modifier
        else { return false }
        world.startExplosionImageSpace(modifier, strength: 1, target: nil, model: nil)
        return true
    }

    private var playerFeet: SIMD3<Float>? {
        world?.explosionTargets().first { $0.key == .player }?.feet
    }

    private func placeHazard(_ spec: ExplosionSpec, at position: SIMD3<Float>) -> Bool {
        guard case let .hazard(key) = spec.placement else { return false }
        return world?.placeExplosionHazard(key, at: position) ?? false
    }

    /// From the blast center to the nearest point of the target's capsule axis.
    static func distance(_ center: SIMD3<Float>, _ target: MeleeTarget) -> Float {
        let (first, second) = target.segment
        let axis = second - first
        let length = simd_length_squared(axis)
        let along = length > 0 ? min(max(simd_dot(center - first, axis) / length, 0), 1) : 0
        return simd_distance(center, first + axis * along)
    }

    static func spec(
        _ resolved: ResolvedRecord<Explosion>,
        key: ReferenceKey,
        records: EffectRecordStore
    ) -> ExplosionSpec {
        let explosion = resolved.record
        let data = explosion.properties
        let sounds = [data?.sound1, data?.sound2].compactMap {
            records.resolve($0, from: resolved)
        }
        let placement = records.resolve(data?.placedObject, from: resolved).map { placed in
            let type = records.recordType(placed).map { "\($0)" } ?? "?"
            return switch type {
            case "HAZD": ExplosionPlacement.hazard(placed)
            default: ExplosionPlacement.other(placed, type: type)
            }
        }
        // A short `DATA` has flags 0, so its radii are in feet.
        let units = (data?.flags ?? 0) & Self.unitsFlag == 0 ? Self.unitsPerFoot : 1
        var spec = ExplosionSpec(
            name: explosion.editorID ?? "\(key)",
            damage: Self.clean(data?.damage),
            radius: Self.clean(data?.radius) * units,
            force: Self.clean(data?.force),
            imageSpaceRadius: Self.clean(data?.imageSpaceRadius) * units,
            sounds: sounds,
            imageSpaceModifier: records.resolve(explosion.imageSpaceModifier, from: resolved),
            placement: placement,
            model: explosion.model?.path
        )
        spec.light = records.resolve(data?.light, from: resolved)
        spec.impactDataSet = records.resolve(data?.impactDataSet, from: resolved)
        spec.knockdown = ExplosionKnockdown(flags: data?.flags)
        spec.ignoresImageSpaceSwap = (data?.flags ?? 0) & Self.ignoreSwapFlag != 0
        spec.soundLevel = data?.soundLevel
        spec.ignoresLineOfSight = (data?.flags ?? 0) & Self.ignoreLineOfSightFlag != 0
        spec.verticalOffset = Self.clean(data?.verticalOffsetMultiplier)
        spec.isChain = (data?.flags ?? 0) & Self.chainFlag != 0
        spec.enchantment = records.resolve(explosion.enchantment, from: resolved)
        return spec
    }

    private static func clean(_ value: Float?) -> Float {
        guard let value, value.isFinite else { return 0 }
        return max(value, 0)
    }
}
