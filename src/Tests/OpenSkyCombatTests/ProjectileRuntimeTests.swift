// The projectile runtime end to end: trajectory, range despawn, ammo use,
// damage, and one impact per projectile. `ArcheryRuntime.loose` and a list of
// event names stand in for the graph.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ProjectileRuntimeTests {
    private static let arrow = FormID(0x0001_397D)
    private static let cell = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))

    /// A flat, fast shot: no gravity, so the impact point is exactly on the
    /// aim ray and a test can name it.
    static func flatProfile(range: Float = 4000) -> ProjectileProfile {
        ProjectileProfile(speed: 1000, gravityFactor: 0, range: range, collisionRadius: 2)
    }

    static func runtime(
        world: FakeProjectileWorld,
        settings: ArcherySettings = .synthetic
    ) -> ProjectileRuntime {
        ProjectileRuntime(settings: settings, world: world)
    }

    static func shot(
        profile: ProjectileProfile,
        damage: Float = 15,
        ammunition: FormID? = arrow
    ) -> ProjectileShot {
        ProjectileShot.arrow(
            profile: profile,
            damage: ArcheryDamage.resolve(
                bowDamage: damage, arrowDamage: 0
            ),
            weapon: FormID(0x0001_397E),
            ammunition: ammunition
        )
    }

    /// Runs `seconds` of simulation in one-frame chunks a 60 Hz display would
    /// deliver, which is what makes the accumulator do its job.
    @discardableResult
    static func advance(
        _ runtime: ProjectileRuntime,
        seconds: Float
    ) -> [ProjectileTrace] {
        var traces: [ProjectileTrace] = []
        var elapsed: Float = 0
        while elapsed < seconds {
            traces += runtime.advance(by: 1.0 / 60)
            elapsed += 1.0 / 60
        }
        return traces
    }

    // MARK: - Firing

    @Test func firingConsumesOneArrowFromTheQuiver() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        let projectile = runtime.fire(Self.shot(profile: Self.flatProfile()))

        #expect(projectile != nil)
        #expect(world.consumed == [Self.arrow])
        #expect(world.arrowCount == 9)
        #expect(runtime.firedCount == 1)
        #expect(runtime.live.count == 1)
    }

    @Test func eachLaunchTellsTheWorldOnce() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        let first = runtime.fire(Self.shot(profile: Self.flatProfile()))
        let second = runtime.fire(Self.shot(profile: Self.flatProfile()))
        #expect(world.launched == [first?.id, second?.id].compactMap(\.self))
        #expect(world.launched.count == 2)
    }

    @Test func theProjectileRecordGivesItsLook() {
        let record = Projectile(
            formID: FormID(0x0001_0000), flags: [], gravityFactor: 0, speed: 1000, range: 0,
            modelPath: "Magic\\FireBoltProjectile.nif"
        )
        let visuals = ProjectileProfile(record: record).visuals
        #expect(visuals.model == "Magic\\FireBoltProjectile.nif")
        #expect(visuals.muzzleFlashModel == nil)
        #expect(!visuals.hasMuzzleFlash)
        var flash = ProjectileVisuals()
        flash.muzzleFlashLight = FormID(0x0001_0001)
        #expect(!flash.hasMuzzleFlash)
        flash.muzzleFlashDuration = 0.2
        #expect(!flash.hasMuzzleFlash)
        flash.muzzleFlashModel = "Weapons\\MuzzleFlash.nif"
        #expect(flash.hasMuzzleFlash)
    }

    @Test func anEmptyQuiverPutsNothingInTheAir() {
        let world = FakeProjectileWorld()
        world.arrowCount = 0
        let runtime = Self.runtime(world: world)

        let projectile = runtime.fire(Self.shot(profile: Self.flatProfile()))

        #expect(projectile == nil)
        #expect(runtime.live.isEmpty)
        #expect(runtime.firedCount == 0)
    }

    /// The dev spawn control fires with no ammunition named, which must not
    /// touch the quiver.
    @Test func aShotWithNoAmmunitionLeavesTheQuiverAlone() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.fire(Self.shot(profile: Self.flatProfile(), ammunition: nil))

        #expect(world.consumed.isEmpty)
        #expect(world.arrowCount == 10)
        #expect(runtime.live.count == 1)
    }

    @Test func aProfileWithNoLaunchSpeedIsRefused() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        let projectile = runtime.fire(
            Self.shot(profile: ProjectileProfile(speed: 0, gravityFactor: 0.35))
        )

        #expect(projectile == nil)
        #expect(world.consumed.isEmpty)
    }

    /// The launch is tilted up by the perspective's own GMST, which is the
    /// whole of what `f3PArrowTiltUpAngle` does.
    @Test func theShotIsTiltedUpByThePerspectivesAngle() {
        let world = FakeProjectileWorld()
        world.shooter = ProjectileShooter(
            key: .player, origin: SIMD3(), aim: SIMD3(1, 0, 0),
            isFirstPerson: false, location: Self.cell
        )
        let runtime = Self.runtime(world: world)

        let projectile = runtime.fire(Self.shot(profile: Self.flatProfile()))

        // 2.5 degrees in third person.
        let expected = sinf(2.5 * Float.pi / 180)
        #expect(abs((projectile?.launchDirection.z ?? 0) - expected) < 0.0001)
    }

    // MARK: - Impact

    @Test func aShotThatStrikesAnActorDamagesItOnceAndStops() {
        let world = FakeProjectileWorld()
        world.targets = [MeleeTarget(key: .generated(7), feet: SIMD3(500, 0, -64))]
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile(), damage: 15))

        let traces = Self.advance(runtime, seconds: 2)

        #expect(runtime.live.isEmpty)
        #expect(runtime.impactCount == 1)
        #expect(traces.count == 1)
        #expect(traces.first?.outcome == .hitActor)
        #expect(traces.first?.target == .generated(7))
        #expect(world.damage == [.generated(7): 15])
        // One impact per projectile, enforced by the projectile ceasing to
        // exist rather than by a filter: a second step never happens.
        #expect(Self.advance(runtime, seconds: 2).isEmpty)
        #expect(world.damage[.generated(7)] == 15)
    }

    @Test func aShotThatStrikesGeometryStopsThereAndDamagesNothing() {
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 800, reference: FormID(0x0002_0000))
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile()))

        let traces = Self.advance(runtime, seconds: 2)

        #expect(traces.first?.outcome == .hitStatic)
        #expect(traces.first?.target == nil)
        #expect(world.damage.isEmpty)
        // The impact point is on the wall, within one substep of travel.
        let end = traces.first?.endPosition ?? SIMD3()
        #expect(abs(end.x - 800) < 1000 * PhysicsStep.fixedTimeStep + 0.01)
    }

    /// The impact plays against the wall's own material, not the ground the
    /// shooter stands on.
    @Test func anImpactUsesTheMaterialOfTheSurfaceHit() {
        let wood = FormID(0x0000_0C1A)
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(
            x: 800, reference: FormID(0x0002_0000), material: wood
        )
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile()))

        let traces = Self.advance(runtime, seconds: 2)

        #expect(traces.first?.outcome == .hitStatic)
        #expect(traces.first?.material == wood)
        // Without an impact data set the shot makes no event for detection.
        #expect(world.sounds.isEmpty)
    }

    /// A cone tests only actors as it flies, so it flies on past a wall.
    @Test func aConeFliesOnPastAWall() {
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 500, reference: FormID(0x0002_0000))
        let runtime = Self.runtime(world: world)
        var profile = Self.flatProfile()
        profile.isCone = true
        runtime.fire(Self.shot(profile: profile))

        #expect(Self.advance(runtime, seconds: 1).isEmpty)
        #expect((runtime.live.first?.position.x ?? 0) > 500)
    }

    /// An actor standing behind a wall is not hit: the nearer touch wins.
    @Test func theNearerOfAWallAndAnActorWins() {
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 400, reference: FormID(0x0002_0000))
        world.targets = [MeleeTarget(key: .generated(7), feet: SIMD3(900, 0, -64))]
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile()))

        let traces = Self.advance(runtime, seconds: 2)

        #expect(traces.first?.outcome == .hitStatic)
        #expect(world.damage.isEmpty)
    }

    @Test func aShotNeverHitsTheShooter() {
        let world = FakeProjectileWorld()
        world.targets = [MeleeTarget(key: .player, feet: SIMD3(0, 0, -64))]
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile()))

        let traces = Self.advance(runtime, seconds: 8)

        #expect(world.damage.isEmpty)
        #expect(traces.first?.outcome == .outOfRange)
    }

    // MARK: - Expiry

    @Test func aMissDespawnsAtTheShorterOfRangeAndTheVisibleMoveDistance() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        // PROJ range 60000, `fVisibleNavmeshMoveDist` 4096: the setting wins.
        runtime.fire(Self.shot(profile: Self.flatProfile(range: 60000)))

        let traces = Self.advance(runtime, seconds: 8)

        #expect(runtime.live.isEmpty)
        #expect(traces.first?.outcome == .outOfRange)
        #expect((traces.first?.travelled ?? 0) >= 4096)
        #expect((traces.first?.travelled ?? 0) < 4096 + 1000 * PhysicsStep.fixedTimeStep + 1)
    }

    @Test func aShorterRecordRangeWinsOverTheSetting() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        runtime.fire(Self.shot(profile: Self.flatProfile(range: 1000)))

        let traces = Self.advance(runtime, seconds: 8)

        #expect(traces.first?.outcome == .outOfRange)
        #expect((traces.first?.travelled ?? 0) < 1010)
    }

    @Test func aLobberEndsAtItsLifetimeThoughItIsStillInRange() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        var profile = ProjectileProfile(
            speed: 100, gravityFactor: 0, range: 60000, lifetime: 0.5
        )
        profile.kind = .lobber
        runtime.fire(Self.shot(profile: profile))

        let traces = Self.advance(runtime, seconds: 2)

        #expect(traces.first?.outcome == .expired)
        #expect(abs((traces.first?.flightTime ?? 0) - 0.5) < 0.02)
    }

    /// The trail of a fast arrow shows after 300 units; a slow one never hides it.
    @Test func aFastArrowShowsItsTrailOnlyAfterItsStart() {
        func hidden(speed: Float, updates: Int) -> Bool? {
            let world = FakeProjectileWorld()
            let runtime = Self.runtime(world: world)
            var profile = ProjectileProfile(speed: speed, gravityFactor: 0, range: 60000)
            profile.kind = .arrow
            runtime.fire(Self.shot(profile: profile))
            for _ in 0 ..< updates {
                runtime.advance(by: 0.05)
            }
            return runtime.live.first?.hidesTrail
        }
        #expect(hidden(speed: 1500, updates: 3) == true)
        #expect(hidden(speed: 1500, updates: 6) == false)
        #expect(hidden(speed: 1400, updates: 1) == false)
    }

    // MARK: - Determinism

    /// One frame is one flight update, so the same frames give the same flight.
    @Test func theSameFramesLandAtTheSamePoint() {
        func impact(frameTime: Float) -> SIMD3<Float> {
            let world = FakeProjectileWorld()
            world.wall = FakeProjectileWorld.Wall(x: 900, reference: FormID(0x0002_0000))
            let runtime = Self.runtime(world: world)
            runtime.fire(
                Self.shot(
                    profile: ProjectileProfile(
                        speed: 1000, gravityFactor: 0.35, range: 60000, collisionRadius: 2
                    )
                )
            )
            var traces: [ProjectileTrace] = []
            for _ in 0 ..< Int(4 / frameTime) where traces.isEmpty {
                traces += runtime.advance(by: frameTime)
            }
            return traces.first?.endPosition ?? SIMD3()
        }

        #expect(impact(frameTime: 1.0 / 60) == impact(frameTime: 1.0 / 60))
        #expect(simd_distance(impact(frameTime: 1.0 / 60), impact(frameTime: 1.0 / 240)) < 2)
    }
}

extension ProjectileRuntimeTests {
    /// A cone grows by tan(spread in degrees) per unit flown; a spread of 0 or less does not.
    @Test func aConeGrowsByItsSpreadInDegrees() {
        var profile = Self.flatProfile()
        profile.coneSpread = 45
        #expect(abs(profile.coneRadius(travelled: 100) - 102) < 0.001)
        profile.coneSpread = -10
        #expect(profile.coneRadius(travelled: 100) == 2)
    }

    /// A cone looks down at the ground as it flies, and flies on. With no impact set,
    /// the ground mark plays nothing.
    @Test func aConeLooksDownAtTheGroundAndFliesOn() {
        let world = FakeProjectileWorld()
        world.floor = -100
        let runtime = Self.runtime(world: world)
        var profile = Self.flatProfile()
        profile.isCone = true
        runtime.fire(Self.shot(profile: profile))

        #expect(Self.advance(runtime, seconds: 0.5).isEmpty)
        #expect(world.impacts.isEmpty)
        #expect(runtime.live.count == 1)
    }

    /// A placed rune waits with no speed, never expires, survives the oldest-shot trim, and
    /// is replaced when its cell loads again.
    @Test func aPlacedRuneWaitsWhereItWasPlaced() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        let rune = PlacedRuneSpec(
            key: .generated(5), profile: Self.flatProfile(range: 10), position: SIMD3(5, 6, 7),
            ownerFaction: nil
        )
        runtime.loadPlacedRunes([rune], in: Self.cell)
        #expect(Self.advance(runtime, seconds: 2).isEmpty)
        #expect(runtime.live.map(\.position) == [SIMD3(5, 6, 7)])
        runtime.removeOldestLive(1)
        #expect(runtime.live.count == 1)
        runtime.loadPlacedRunes([rune, rune], in: Self.cell)
        #expect(runtime.live.count == 2)
    }
}

/// The arrows of a UseWeapon package (docs/skyrim/ai/use-weapon-procedure.md).
@MainActor
struct ScriptedArrowLandingTests {
    private static let struck = ReferenceKey.generated(1)
    private static let wanted = ReferenceKey.generated(2)

    private func land(
        _ options: WeaponUseOptions, on certain: ReferenceKey? = nil,
        endsPackage: Bool = false, hitsWall: Bool = false
    ) -> (world: FakeProjectileWorld, traces: [ProjectileTrace]) {
        let world = FakeProjectileWorld()
        if hitsWall {
            world.wall = FakeProjectileWorld.Wall(x: 200, reference: FormID(0x0002_0000))
        } else {
            world.targets = [MeleeTarget(key: Self.struck, feet: SIMD3(200, 0, -60))]
        }
        let runtime = ProjectileRuntimeTests.runtime(world: world)
        var shot = ProjectileRuntimeTests.shot(profile: ProjectileRuntimeTests.flatProfile())
        guard var arrow = shot.payload.arrow else { return (world, []) }
        arrow.options = options
        arrow.certainTarget = certain
        shot = ProjectileShot(profile: shot.profile, payload: .arrow(arrow))
        let fired = runtime.fire(shot)
        if endsPackage, let fired {
            runtime.endPackageShots(by: fired.shooter)
        }
        return (world, ProjectileRuntimeTests.advance(runtime, seconds: 1))
    }

    /// Scripts and the kill name the shooter; an arrow names no projectile to them.
    @Test func anArrowThatStartsNoFightStillNamesItsShooter() {
        let (world, traces) = land(.startsNoFight)
        #expect(world.damage[Self.struck] == 15)
        let hit = world.scriptHits.first
        #expect(hit?.scriptAggressor == world.damagedBy[Self.struck])
        #expect(hit?.scriptAggressor != nil && hit?.scriptProjectile == nil)
        #expect(hit?.startsNoFight == true)
        #expect(traces.map(\.provokes) == [false])
    }

    /// The package ends while the arrow flies, so the arrow lands as a normal attack.
    @Test func anArrowThatOutlivesItsPackageStartsAFight() {
        let (world, traces) = land(.startsNoFight, endsPackage: true)
        #expect(world.scriptHits.map(\.startsNoFight) == [false])
        #expect(traces.map(\.provokes) == [true])
    }

    @Test func anActorInTheWayTakesASureArrow() {
        let (world, _) = land(.alwaysHits, on: Self.wanted)
        #expect(world.damage == [Self.struck: 15])
    }

    @Test func aHarmlessArrowMakesNoHit() {
        let (world, traces) = land(.dealsNoDamage)
        #expect(world.damage.isEmpty)
        #expect(world.scriptHits.isEmpty)
        #expect(traces.map(\.provokes) == [false])
    }

    @Test func aSureArrowThatStrikesAWallHurtsItsTarget() {
        let (world, _) = land(.alwaysHits, on: Self.wanted, hitsWall: true)
        #expect(world.damage == [Self.wanted: 15])
        #expect(world.scriptHits.map(\.target) == [Self.wanted])
    }
}
