// Detonates explosions: damage with falloff, both sounds, the image-space
// modifier when the player is near, and a placed hazard. One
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
    /// The explosion lines up with the world axes.
    static let worldOrientationFlag: UInt32 = 0x02
    /// `fBSUnitsPerFoot`.
    static let unitsPerFoot: Float = 22

    public weak let world: (any ExplosionWorld)?
    /// The load-order effect records. Empty without game data.
    public let records: EffectRecordStore
    /// The plugin raw item links (a PROJ's explosion) are written in.
    public let itemPlugin: String
    public internal(set) var reports: [ExplosionReport] = []
    /// The explosions that have not ended, oldest first.
    var live: [LiveExplosion] = []
    public private(set) var debris: [DebrisPiece] = []
    public private(set) var detonationTotal = 0
    var seed: UInt64 = 0x0E5D_1A57
    /// The push settings and the readout log. Nil pushes nothing.
    public var impulses: ImpulseRuntime?
    public var imageSpaceSwap = ExplosionImageSpaceSwap()
    /// What physics debris moves with. Nil leaves every piece where it spawned.
    public var debrisPhysics: DebrisPhysics?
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

    /// The explosion a projectile carries, with the size its launch gave it.
    public func spec(of profile: ProjectileProfile) -> ExplosionSpec? {
        guard
            var spec = profile.explosionRecord.flatMap(spec(for:))
            ?? spec(itemLink: profile.explosion)
        else { return nil }
        spec.radius = (profile.explosionRadius ?? spec.radius) * profile.explosionScale
        spec.isHostile = profile.isExplosionHostile
        return spec
    }

    public func spec(for key: ReferenceKey) -> ExplosionSpec? {
        guard let resolved = records.explosions.record(key) else { return nil }
        return Self.spec(resolved, key: key, records: records)
    }

    /// Makes the explosion `spec` at `position` with its placed object, and runs its first
    /// update. Returns what it did so far; `reports` follows the rest.
    @discardableResult
    public func detonate(
        _ spec: ExplosionSpec,
        at position: SIMD3<Float>,
        cause: ExplosionCause,
        origin: ExplosionOrigin = ExplosionOrigin()
    ) -> ExplosionReport {
        detonationTotal += 1
        var report = ExplosionReport(name: spec.name, cause: cause, position: position)
        report.serial = detonationTotal
        report.hazardPlaced = placeHazard(spec, at: position, origin: origin)
        report.objectPlaced = placeObject(spec, at: position, origin: origin)
        reports.append(report)
        if reports.count > Self.reportLimit {
            reports.removeFirst(reports.count - Self.reportLimit)
        }
        // Without a model the explosion never starts.
        guard let model = spec.model else { return report }
        let created = LiveExplosion(
            serial: report.serial, spec: spec, model: model, position: position,
            cause: cause, origin: origin
        )
        if let running = update(created) {
            live.append(running)
        }
        return reports.last { $0.serial == report.serial } ?? report
    }

    /// Spawns the copies of one DEBR record at `position` for an asked total of `count`,
    /// each `scale` big. Returns how many copies it made.
    @discardableResult
    public func throwDebris(
        _ key: ReferenceKey, at position: SIMD3<Float>, scale: Float, count: Int
    ) -> Int {
        guard let record = records.debris.record(key)?.record else { return 0 }
        seed &+= 1
        let pieces = DebrisSelection.spawn(
            record.models,
            DebrisSpawn(total: count, center: position, scale: scale),
            seed: seed
        )
        debris += pieces.map { debrisPhysics?.embodied($0) ?? $0 }
        return pieces.count
    }

    /// Advances the live explosions and the debris, and drops what ran out of time.
    public func advance(_ seconds: Float) {
        advanceLive(seconds)
        let step = seconds.isFinite ? max(seconds, 0) : 0
        debris = debris.compactMap { piece in
            var piece = piece
            piece.age += step
            debrisPhysics?.follow(&piece)
            return piece.isExpired ? nil : piece
        }
    }

    /// `OnHit` for each object in the radius, then destruction damage on a destructible one:
    /// the blast's damage times its falloff and the shooter's skill.
    func damageObjects(
        _ spec: ExplosionSpec, at position: SIMD3<Float>, origin: ExplosionOrigin
    ) -> [ReferenceKey: Float] {
        guard spec.radius > 0, let world else { return [:] }
        let scale = ExplosionSkill.scale(skill: origin.skill, isPlayer: origin.shooter == .player)
        let damage = spec.isHostile ? spec.damage * scale : 0
        if damage > 0 {
            projectiles?.pendingBlasts.append(
                ProjectileBlast(position: position, radius: spec.radius, damage: damage)
            )
        }
        let notices = ExplosionNotices(world: world, spec: spec, origin: origin)
        let loose = Set((impulses?.world?.impulseBodies() ?? []).map(\.key))
        let attacker = origin.cause ?? origin.shooter
        var damaged: [ReferenceKey: Float] = [:]
        for object in world.explosionObjects(within: spec.radius, of: position) {
            let share = ExplosionFalloff.fraction(
                radius: spec.radius, distance: simd_distance(object.feet, position)
            )
            guard share > 0 else { continue }
            notices.reach(object.key)
            if loose.contains(object.key) {
                notices.passCause(to: object.key)
            }
            let amount = damage * share
            if amount > 0, world.applyDestructionDamage(amount, to: object.key, by: attacker) {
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
            rotation: spec.usesWorldOrientation ? .zero : origin.rotation,
            cause: origin.cause ?? origin.shooter
        )
        guard world?.placeExplosionObject(placement) == true else {
            skippedPlacements += 1
            return false
        }
        return true
    }

    /// The explosion's own modifier. Its strength is measured to the player's feet, in the
    /// kill cam too. The damage radius does not limit it.
    func startImageSpace(_ spec: ExplosionSpec, at position: SIMD3<Float>) -> Float? {
        guard let modifier = spec.imageSpaceModifier, let world, let viewer = playerFeet else {
            return nil
        }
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
    func startImageSpaceSwap(_ spec: ExplosionSpec, at position: SIMD3<Float>) -> Bool {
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

    private func placeHazard(
        _ spec: ExplosionSpec, at position: SIMD3<Float>, origin: ExplosionOrigin
    ) -> Bool {
        guard case let .hazard(key) = spec.placement else { return false }
        return world?.placeExplosionHazard(
            key, at: position, cause: origin.cause ?? origin.shooter
        ) ?? false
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
        spec.usesWorldOrientation = (data?.flags ?? 0) & Self.worldOrientationFlag != 0
        spec.enchantment = records.resolve(explosion.enchantment, from: resolved)
        spec.form = records.loadOrderFormID(key)
        return spec
    }

    private static func clean(_ value: Float?) -> Float {
        guard let value, value.isFinite else { return 0 }
        return max(value, 0)
    }
}
