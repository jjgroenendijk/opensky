// The fake `ProjectileWorld` for the projectile, archery, and readout suites.
// Answers are stored values and actions are recorded. Static collision is a
// list of half-space planes, so the tests do not retest `ShapeSweeper`.

@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
@testable import OpenSkyProgressionInterface
import simd

@MainActor
final class FakeProjectileWorld: ProjectileWorld {
    /// One flat wall perpendicular to +X, which is all a trajectory test needs
    /// to hit.
    struct Wall {
        let x: Float
        let reference: FormID
        var material: FormID?
    }

    var shooter = ProjectileShooter(
        key: .player,
        origin: SIMD3<Float>(),
        aim: SIMD3<Float>(1, 0, 0),
        isFirstPerson: true,
        location: .exterior(CellCoordinate(x: 0, y: 0))
    )
    var targets: [MeleeTarget] = []
    var flamesPass: Set<ReferenceKey> = []

    func flamePasses(_ target: ReferenceKey, from _: ReferenceKey) -> Bool {
        flamesPass.contains(target)
    }

    var unarmedSet: FormID?

    func unarmedImpactDataSet(of _: ReferenceKey) -> FormID? {
        unarmedSet
    }

    var wall: Wall?
    /// The height of a flat ground that only a downward ray meets.
    var floor: Float?
    /// The body every arrow meets first in an actor.
    var bodyStrike: ActorBodyStrike?
    private(set) var bodyLines: [RaySegment] = []
    /// What the target's shield does with an arrow that strikes it.
    var deflects = false
    var blockedFraction: Float = 0
    var blockMaterial: FormID?
    /// How many arrows the fake quiver holds. Zero makes `consumeArrow` fail,
    /// which is what an empty quiver does.
    var arrowCount = 10
    /// False makes every spawn fail, which is what a session with no cell does.
    var canSpawn = true
    var residentCells: Set<CellSceneLocation> = [.exterior(CellCoordinate(x: 0, y: 0))]

    /// Skill uses the runtime reported, recorded rather than
    /// converted.
    private(set) var skillUses: [SkillUseEvent] = []

    @discardableResult
    func reportSkillUse(_ use: SkillUseEvent) -> Float {
        skillUses.append(use)
        return 0
    }

    private(set) var damage: [ReferenceKey: Float] = [:]
    /// Who fired the shot that damaged each target.
    private(set) var damagedBy: [ReferenceKey: ReferenceKey] = [:]
    private(set) var consumed: [FormID] = []
    private(set) var spawned: [StuckProjectile] = []
    private(set) var removed: [ReferenceKey] = []
    private(set) var impacts: [ResolvedMeleeImpact] = []
    private(set) var raised: [String] = []
    private(set) var spellHits: [SpellHit] = []
    private(set) var scriptHits: [ScriptHitEvent] = []
    private(set) var runeTouches: [RuneTouch] = []

    func touchRunes(_ touch: RuneTouch) {
        runeTouches.append(touch)
    }

    private(set) var impactHazards: [FormID] = []
    private(set) var impactHazardNormals: [SIMD3<Float>?] = []
    /// The id of each projectile the runtime launched.
    private(set) var launched: [Int] = []

    func projectileLaunched(_ projectile: LiveProjectile) {
        launched.append(projectile.id)
    }

    /// Enchanted hits the runtime handed out.
    fileprivate(set) var enchantedHits: [WeaponEnchantmentHit] = []
    /// Whether the bow can pay its charge at launch.
    var paysEnchantments = true
    fileprivate(set) var enchantmentPayers: [ReferenceKey] = []
    private var nextSpawnID: UInt64 = 1

    /// Stuck arrows still in the world, which is what the cap and the eviction
    /// rule are asserted against.
    var liveStuckKeys: [ReferenceKey] {
        spawnedKeys.filter { !removed.contains($0) }
    }

    private var spawnedKeys: [ReferenceKey] = []

    var autoAimPick: ProjectileAimCandidate?
    /// The point the player's shots turn toward, or nil for no turn.
    var aimPoint: SIMD3<Float>?
    /// The hand node of the player's bow or crossbow.
    var launchPoint: SIMD3<Float>?

    func projectileAimPoint(
        from _: ProjectileShooter, pick: ProjectileAimCandidate?
    ) -> SIMD3<Float>? {
        aimPoint ?? pick?.centre
    }

    func arrowLaunchPoint(isBolt _: Bool) -> SIMD3<Float>? {
        launchPoint
    }

    var outdoors = false
    var playerRollPasses = true
    private(set) var playerRolls = 0
    /// What the kill cam's release check returns: the point the shot turns toward.
    var killCamAim: SIMD3<Float>?
    private(set) var objectDamage: [FormID: Float] = [:]

    var projectileIsOutdoors: Bool {
        outdoors
    }

    func playerSetsOffMine() -> Bool {
        playerRolls += 1
        return playerRollPasses
    }

    func projectileKillCamAim(
        for _: LiveProjectile, aimTarget _: ReferenceKey?
    ) -> SIMD3<Float>? {
        killCamAim
    }

    func applyProjectileDestruction(
        _ damage: ObjectHealthDamage, to object: FormID, by _: ReferenceKey
    ) -> Bool {
        objectDamage[object, default: 0] += damage.total { _ in true }
        return true
    }

    func projectileAutoAim(from _: ProjectileShooter) -> ProjectileAimCandidate? {
        autoAimPick
    }

    var projectileShooter: ProjectileShooter {
        shooter
    }

    func projectileTargets() -> [MeleeTarget] {
        targets
    }

    func placedMineTriggers(sparing _: ReferenceKey?) -> [MeleeTarget] {
        []
    }

    func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        let direction = query.normalizedDirection
        if let floor, direction.z < 0, direction.x == 0, direction.y == 0 {
            let distance = query.first.z - floor
            guard distance >= 0, distance <= query.maximumDistance else { return nil }
            return ShapeSweepHit(
                reference: FormID(0x0003_0000), distance: distance,
                position: query.first - SIMD3(0, 0, distance), normal: SIMD3(0, 0, 1),
                startsOverlapping: false, material: nil
            )
        }
        guard let wall, direction.x != 0 else { return nil }
        let distance = (wall.x - query.first.x) / direction.x
        guard distance >= 0, distance <= query.maximumDistance else { return nil }
        return ShapeSweepHit(
            reference: wall.reference,
            distance: distance,
            position: query.first + direction * distance,
            normal: SIMD3(direction.x > 0 ? -1 : 1, 0, 0),
            startsOverlapping: false,
            material: wall.material
        )
    }

    @discardableResult
    func applyProjectileDamage(
        _ amount: Float, to target: ReferenceKey, from shooter: ReferenceKey
    ) -> Bool {
        damage[target, default: 0] += amount
        damagedBy[target] = shooter
        return true
    }

    func landArrow(_ blow: ArrowBlow) -> ArrowBlowResult {
        let landed = applyProjectileDamage(blow.amount, to: blow.target, from: blow.shooter)
        let fraction = blow.shield == nil ? 0 : blockedFraction
        var result = ArrowBlowResult(landed: landed, damage: MeleeDamageResult(
            base: blow.amount, blockedFraction: fraction, applied: blow.amount * (1 - fraction)
        ))
        result.isDeflected = blow.shield != nil && deflects
        return result
    }

    func bodyStrike(on _: ReferenceKey, along line: RaySegment) -> ActorBodyStrike? {
        bodyLines.append(line)
        return bodyStrike
    }

    func shieldBlockMaterial(of _: ReferenceKey) -> FormID? {
        blockMaterial
    }

    func playProjectileImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        impacts.append(impact)
    }

    var sounds: [(level: UInt32?, shooter: ReferenceKey)] = []
    func noteProjectileSound(level: UInt32?, at _: SIMD3<Float>, by shooter: ReferenceKey) {
        sounds.append((level, shooter))
    }

    @discardableResult
    func consumeArrow(_ ammunition: FormID) -> Bool {
        guard arrowCount > 0 else { return false }
        arrowCount -= 1
        consumed.append(ammunition)
        return true
    }

    @discardableResult
    func spawnStuckProjectile(_ arrow: StuckProjectile) -> ReferenceKey? {
        guard canSpawn else { return nil }
        spawned.append(arrow)
        let key = ReferenceKey.generated(nextSpawnID)
        nextSpawnID += 1
        spawnedKeys.append(key)
        return key
    }

    /// The speed each bounced arrow was given.
    private(set) var throwsMade: [SIMD3<Float>] = []
    var thrownState = ThrownArrowState.thrown

    func throwArrow(_: ReferenceKey, velocity: SIMD3<Float>) -> ThrownArrowState {
        throwsMade.append(velocity)
        return thrownState
    }

    /// What every struck actor does with its arrows.
    var host = ProjectileHost.awake

    func projectileHost(_: ReferenceKey) -> ProjectileHost {
        host
    }

    /// Where the struck object is; nil once it is gone.
    var hostPose: float4x4? = matrix_identity_float4x4
    private(set) var posed: [ReferenceKey: PlacedReference.Placement] = [:]
    private(set) var settled: [PlacedReference.Placement] = []

    func arrowHostPose(of _: FormID, part _: Int?) -> float4x4? {
        hostPose
    }

    func poseStuckArrows(_ poses: [ReferenceKey: PlacedReference.Placement]) {
        posed = poses
    }

    func settleStuckArrow(_: ReferenceKey, at placement: PlacedReference.Placement) {
        settled.append(placement)
    }

    func sweepProjectile(_ query: ShapeSweepQuery, meeting _: Set<UInt8>?) -> ShapeSweepHit? {
        sweepProjectile(query)
    }

    func removeStuckProjectile(_ key: ReferenceKey) {
        removed.append(key)
    }

    func residentProjectileCells() -> Set<CellSceneLocation> {
        residentCells
    }

    @discardableResult
    func raiseArcheryEvent(_ name: String) -> Bool {
        raised.append(name)
        return true
    }

    private(set) var recovered: [ReferenceKey] = []
    private(set) var notices: [String] = []

    @discardableResult
    func giveRecoveredArrow(_: FormID, to target: ReferenceKey) -> Bool {
        recovered.append(target)
        return true
    }

    func showArcheryNotice(_ text: String) {
        notices.append(text)
    }

    var recoveryMultiplier: Float = 1

    func arrowRecoveryMultiplier(of _: ReferenceKey) -> Float {
        recoveryMultiplier
    }

    func placeImpactHazard(_ hazard: FormID, at _: SIMD3<Float>, launch: HazardLaunch) {
        if launch.fromProjectile {
            impactHazards.append(hazard)
            impactHazardNormals.append(launch.surface?.normal)
        }
    }

    func reportScriptHit(_ hit: ScriptHitEvent) -> Int {
        scriptHits.append(hit)
        return 1
    }

    /// Records the landed spell instead of applying it. What the
    /// projectile suites need to know is which actors the runtime *reached* and
    /// at what distance; whether the effect runtime then stored anything is
    /// `SpellHitTests`' question, asked against a real one.
    @discardableResult
    func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        spellHits.append(hit)
        var report = SpellHitReport()
        for _ in hit.targets {
            report.note(target: [], entries: hit.payload.entries.count, stored: 0)
        }
        return report
    }
}

extension FakeProjectileWorld {
    /// Records the enchanted hit instead of applying it, for the reason a landed
    /// spell is recorded: what the projectile suites need to know is
    /// that the bow's enchantment reached the seam with the right target and
    /// position, and `EnchantmentRuntimeTests` asks what applying it does against a
    /// real effect runtime. The charge is reported unspent, because nothing here
    /// owns a world-state store to spend it in.
    @discardableResult
    func payWeaponEnchantment(_: ItemEnchantmentProfile, by attacker: ReferenceKey) -> Bool {
        enchantmentPayers.append(attacker)
        return paysEnchantments
    }

    @discardableResult
    func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        enchantedHits.append(hit)
        return WeaponEnchantmentReport(
            name: hit.profile.name,
            charge: hit.profile.fullCharge,
            didFire: true,
            entryCount: hit.profile.entries.count,
            storedCount: 0,
            adjustments: []
        )
    }
}

extension ProjectileProfile {
    /// The same profile with a model, without which nothing hangs on an actor.
    func showing(_ model: String) -> ProjectileProfile {
        var profile = self
        profile.visuals.model = model
        return profile
    }
}
