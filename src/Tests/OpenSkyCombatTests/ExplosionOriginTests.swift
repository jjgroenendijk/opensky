// Who set a blast off and from where: the shooter takes no damage, the skill scales it,
// a wall shields an actor, destructible objects take damage, and an object is placed.

import Foundation
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
final class FakeOriginExplosionWorld: ExplosionWorld {
    var targets: [MeleeTarget] = []
    var objects: [MeleeTarget] = []
    var wallDistance: Float?
    var placementWorks = true
    private(set) var damage: [ReferenceKey: Float] = [:]
    private(set) var objectDamage: [ReferenceKey: Float] = [:]
    private(set) var sightLines: [(SIMD3<Float>, SIMD3<Float>)] = []
    private(set) var placed: [ExplosionObjectPlacement] = []
    private(set) var blamed: [(victim: ReferenceKey, cause: ReferenceKey)] = []
    private(set) var soundOwners: [ReferenceKey] = []

    func noteTrapHit(on victim: ReferenceKey, by cause: ReferenceKey, damage _: Float) {
        blamed.append((victim, cause))
    }

    var objectCauses: [ReferenceKey: ReferenceKey] = [:]
    func objectCause(of maker: ReferenceKey) -> ReferenceKey? {
        objectCauses[maker]
    }

    func noteExplosionSound(owner: ReferenceKey, level _: UInt32?, at _: SIMD3<Float>) {
        soundOwners.append(owner)
    }

    func explosionTargets() -> [MeleeTarget] {
        targets
    }

    func explosionViewer() -> SIMD3<Float>? {
        nil
    }

    private(set) var owners: [ReferenceKey?] = []
    private(set) var contacts: [ScriptHitEvent] = []
    private(set) var causesPassed: [(cause: ReferenceKey, object: ReferenceKey)] = []

    func queueExplosionHit(_ hit: ScriptHitEvent) {
        contacts.append(hit)
    }

    func passExplosionCause(_ cause: ReferenceKey, to object: ReferenceKey) {
        causesPassed.append((cause, object))
    }

    func causeSet(on explosion: ReferenceKey) -> ReferenceKey? {
        objectCauses[explosion]
    }

    func applyExplosionDamage(
        _ amount: Float, to target: ReferenceKey, from owner: ReferenceKey?
    ) -> Bool {
        owners.append(owner)
        damage[target, default: 0] += amount
        return true
    }

    func playExplosionSound(_: ReferenceKey, at _: SIMD3<Float>) {}
    func startExplosionImageSpace(
        _: ReferenceKey, strength _: Float, target _: SIMD3<Float>?, model _: String?
    ) {}
    func placeExplosionHazard(
        _: ReferenceKey, at _: SIMD3<Float>, cause _: ReferenceKey?
    ) -> Bool {
        true
    }

    func explosionModelState(_: String) -> ExplosionModelState {
        .loaded(ExplosionModelTiming())
    }

    func showExplosionModel(_: String, at _: SIMD3<Float>, seconds _: Float) {}

    func explosionObstruction(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
        sightLines.append((start, end))
        return wallDistance
    }

    func explosionObjects(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
        objects.filter { simd_distance($0.feet, center) <= radius }
    }

    func applyDestructionDamage(
        _ amount: Float, to object: ReferenceKey, by _: ReferenceKey?
    ) -> Bool {
        objectDamage[object, default: 0] += amount
        return true
    }

    func placeExplosionObject(_ placement: ExplosionObjectPlacement) -> Bool {
        placed.append(placement)
        return placementWorks
    }
}

@MainActor
struct ExplosionOriginTests {
    static let npc = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x700)
    static let barrel = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x710)

    static func runtime(_ world: FakeOriginExplosionWorld) throws -> ExplosionRuntime {
        try ExplosionRuntime(
            records: ExplosionRuntimeTests.records(), itemPlugin: ExplosionRuntimeTests.plugin,
            world: world
        )
    }

    static let blast = ExplosionSpec(
        name: "Blast", damage: 40, radius: 200, model: "fx/blast.nif"
    )

    /// A trap's blast names the trap's cause for the reactions and the sounds.
    @Test func theCopiedCauseIsBlamedForEachVictim() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [MeleeTarget(key: Self.npc, feet: .zero)]
        let runtime = try Self.runtime(world)
        runtime.detonate(Self.blast, at: .zero, cause: .script)
        #expect(world.blamed.isEmpty)
        #expect(world.soundOwners.isEmpty)
        runtime.detonate(
            Self.blast, at: .zero, cause: .script, origin: ExplosionOrigin(cause: .player)
        )
        #expect(world.blamed.map(\.victim) == [Self.npc])
        #expect(world.blamed.map(\.cause) == [.player])
        #expect(world.soundOwners == [.player, .player])
    }

    /// The blast reads the trap's cause when it goes off, not when the trap fires.
    @Test func aTrapProjectilesBlastTakesTheCauseTheTrapHasThen() throws {
        let world = FakeProjectileWorld()
        world.shooter = ProjectileShooter(
            key: Self.barrel, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: false,
            location: .exterior(CellCoordinate(x: 0, y: 0))
        )
        let blast = FakeOriginExplosionWorld()
        blast.targets = [MeleeTarget(key: Self.npc, feet: SIMD3(500, 0, 0))]
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        runtime.explosions = try Self.runtime(blast)
        var profile = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
        )
        profile.explosion = FormID(0x900)
        profile.explosionTimer = 0.5
        runtime.fire(ProjectileShot(profile: profile, payload: .arrow(ArrowPayload(
            damage: ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 5),
            ammunition: FormID(0x0001_397D)
        ))))
        blast.objectCauses = [Self.barrel: .player]
        for _ in 0 ..< 60 {
            runtime.advance(by: 1.0 / 60)
        }
        #expect(blast.blamed.map(\.victim) == [Self.npc])
        #expect(blast.blamed.map(\.cause) == [.player])
    }

    /// A projectile that a script places does no harm of its own. Its victim reacts to the
    /// cause set on the projectile, and to nobody without one.
    @Test func thePlacedProjectilesVictimReactsToItsCause() throws {
        let flying = ReferenceKey.generated(50)
        for cause in [nil, ReferenceKey.player] {
            let world = FakeProjectileWorld()
            world.targets = [MeleeTarget(key: Self.npc, feet: SIMD3(100, 0, -60))]
            world.shooter = ProjectileShooter(
                key: flying, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: false,
                location: nil
            )
            let blast = FakeOriginExplosionWorld()
            blast.objectCauses[flying] = cause
            let runtime = ProjectileRuntime(settings: .synthetic, world: world)
            runtime.explosions = try Self.runtime(blast)
            runtime.fire(ProjectileShot(
                profile: ProjectileProfile(speed: 1000, gravityFactor: 0, range: 4000),
                payload: .bare
            ))
            for _ in 0 ..< 20 {
                runtime.advance(by: 1.0 / 60)
            }
            let trace = try #require(runtime.trace.last)
            #expect(trace.target == Self.npc)
            #expect(trace.appliedDamage == 0)
            #expect(!trace.provokes)
            #expect(blast.blamed.map(\.victim) == (cause == nil ? [] : [Self.npc]))
            #expect(blast.blamed.first?.cause == cause)
        }
        #expect(ProjectilePayload.bare.destructionDamage == ObjectHealthDamage())
    }

    @Test func theShooterTakesNoDamageAndTheSkillScalesTheRest() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [
            MeleeTarget(key: .player, feet: .zero), MeleeTarget(key: Self.npc, feet: .zero)
        ]
        let runtime = try Self.runtime(world)
        let plain = runtime.detonate(Self.blast, at: .zero, cause: .projectile)
        let report = runtime.detonate(
            Self.blast, at: .zero, cause: .projectile,
            origin: ExplosionOrigin(shooter: .player, skill: 100)
        )
        #expect(report.damaged[.player] == nil)
        // Skill 100 scales the player's blast by 1.5.
        let scaled = (plain.damaged[Self.npc] ?? 0) * 1.5
        #expect(abs((report.damaged[Self.npc] ?? 0) - scaled) < 0.001)
    }

    @Test func aWorldThatCastsNoEnchantmentReportsNone() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [MeleeTarget(key: Self.npc, feet: .zero)]
        var spec = Self.blast
        spec.enchantment = Self.barrel
        let report = try Self.runtime(world).detonate(spec, at: .zero, cause: .debug)
        #expect(report.enchanted.isEmpty)
        #expect(report.damaged[Self.npc] != nil)
    }

    @Test func aWallShieldsAnActorUnlessTheBlastIgnoresLineOfSight() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [MeleeTarget(key: Self.npc, feet: SIMD3(100, 0, 0))]
        world.wallDistance = 30
        let runtime = try Self.runtime(world)
        let blocked = runtime.detonate(
            Self.blast, at: .zero, cause: .projectile,
            origin: ExplosionOrigin(direction: SIMD3(0, 0, 1))
        )
        #expect(blocked.shielded == [Self.npc])
        #expect(blocked.damaged.isEmpty)
        #expect(world.sightLines.first?.0 == SIMD3(0, 0, ExplosionSight.startOffset))

        var through = Self.blast
        through.ignoresLineOfSight = true
        #expect(runtime.detonate(through, at: .zero, cause: .projectile).damaged[Self.npc] != nil)
    }

    @Test func aBlastPointingDownIgnoresTheFloorRightBelowIt() {
        let down = SIMD3<Float>(0, 0, -1)
        #expect(!ExplosionSight.blocks(hitDistance: 1, direction: down))
        #expect(ExplosionSight.blocks(hitDistance: 10, direction: down))
        #expect(ExplosionSight.blocks(hitDistance: 1, direction: SIMD3(1, 0, 0)))
        #expect(!ExplosionSight.blocks(hitDistance: nil, direction: down))
        #expect(ExplosionSight.start(center: .zero, direction: nil) == .zero)
    }

    @Test func theSkillScaleFavoursNPCs() {
        #expect(ExplosionSkill.scale(skill: 50, isPlayer: true) == 1.25)
        #expect(ExplosionSkill.scale(skill: 50, isPlayer: false) == 2)
        #expect(ExplosionSkill.scale(skill: nil, isPlayer: true) == 1)
        #expect(ExplosionSkill.scale(skill: -10, isPlayer: false) == 1)
    }

    @Test func destructibleObjectsInTheRadiusTakeDamage() throws {
        let world = FakeOriginExplosionWorld()
        let far = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x711)
        world.objects = [
            MeleeTarget(key: Self.barrel, feet: .zero),
            MeleeTarget(key: far, feet: SIMD3(900, 0, 0))
        ]
        let runtime = try Self.runtime(world)
        let report = runtime.detonate(Self.blast, at: .zero, cause: .spell)
        #expect(report.objectsDamaged == [Self.barrel: 40])
        #expect(world.objectDamage[far] == nil)
    }

    @Test func anOtherPlacementBecomesANewReference() throws {
        let world = FakeOriginExplosionWorld()
        let runtime = try Self.runtime(world)
        let base = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x720)
        let spec = ExplosionSpec(name: "Spawn", placement: .other(base, type: "ACTI"))
        let location = CellSceneLocation.exterior(CellCoordinate(x: 1, y: 2))
        let origin = ExplosionOrigin(
            shooter: .player, direction: SIMD3(1, 0, 0), location: location,
            rotation: SIMD3(0, 0, 0.5), cause: Self.npc
        )
        #expect(runtime.detonate(spec, at: .zero, cause: .spell, origin: origin).objectPlaced)
        #expect(world.placed.first?.base == base)
        #expect(world.placed.first?.location == location)
        #expect(world.placed.first?.cause == Self.npc)
        #expect(world.placed.first?.rotation == SIMD3(0, 0, 0.5))

        world.placementWorks = false
        #expect(!runtime.detonate(spec, at: .zero, cause: .spell).objectPlaced)
        #expect(runtime.skippedPlacements == 1)
    }

    @Test func aPlacementWithoutACauseBlamesTheShooter() throws {
        let world = FakeOriginExplosionWorld()
        let runtime = try Self.runtime(world)
        let base = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x720)
        let spec = ExplosionSpec(name: "Spawn", placement: .other(base, type: "ACTI"))
        _ = runtime.detonate(
            spec,
            at: .zero,
            cause: .spell,
            origin: ExplosionOrigin(shooter: Self.npc)
        )
        #expect(world.placed.first?.cause == Self.npc)
    }

    @Test func worldOrientationDropsTheRotationOfItsMaker() throws {
        let world = FakeOriginExplosionWorld()
        let runtime = try Self.runtime(world)
        let base = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x720)
        var spec = ExplosionSpec(name: "Spawn", placement: .other(base, type: "ACTI"))
        spec.usesWorldOrientation = true
        runtime.detonate(
            spec, at: .zero, cause: .script, origin: ExplosionOrigin(rotation: SIMD3(0, 0, 0.5))
        )
        #expect(world.placed.first?.rotation == .zero)
        #expect(world.placed.first?.cause == nil)
    }

    @Test func aHarmlessSpellsBlastDoesNoDamage() throws {
        let world = FakeOriginExplosionWorld()
        world.targets = [MeleeTarget(key: Self.npc, feet: .zero)]
        world.objects = [MeleeTarget(key: Self.barrel, feet: .zero)]
        let runtime = try Self.runtime(world)
        var spec = Self.blast
        spec.isHostile = false
        runtime.detonate(spec, at: .zero, cause: .spell)
        #expect(world.damage.isEmpty)
        #expect(world.objectDamage.isEmpty)
    }

    @Test func aPlacedObjectFacesAlongTheBlast() {
        #expect(ExplosionObjectPlacement.rotation(facing: nil) == .zero)
        #expect(ExplosionObjectPlacement.rotation(facing: .zero) == .zero)
        let north = ExplosionObjectPlacement.rotation(facing: SIMD3(0, 5, 0))
        #expect(abs(north.x) < 1e-6 && abs(north.z) < 1e-6)
        let up = ExplosionObjectPlacement.rotation(facing: SIMD3(0, 0, 1))
        #expect(abs(up.x + .pi / 2) < 1e-5)
    }
}

@MainActor
struct ExplosionWorldDefaultTests {
    @Test func aWorldWithoutACinematicCameraPlaysNoKillCam() {
        #expect(!FakeOriginExplosionWorld().isKillCamPlaying)
    }

    @Test func aWorldWithoutScriptsKnowsNoCauses() {
        let world = FakeImpulseWorld()
        world.queueExplosionHit(ScriptHitEvent(target: .player, aggressor: .player))
        world.passExplosionCause(.player, to: .generated(1))
        #expect(world.causeSet(on: .generated(1)) == nil)
        #expect(world.objectCause(of: .generated(1)) == nil)
    }
}
