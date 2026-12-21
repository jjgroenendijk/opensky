// From the held button to raised events to a loosed arrow. Flight is in
// `ProjectileRuntimeTests`.

import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ArcheryRuntimeTests {
    private static let arrow = FormID(0x0001_397D)

    private static func runtime(
        world: FakeProjectileWorld,
        bowDamage: Float = 7,
        bowSpeed: Float = 1
    ) -> ArcheryRuntime {
        let runtime = ArcheryRuntime(
            settings: .synthetic,
            projectiles: ProjectileRuntime(settings: .synthetic, world: world),
            world: world
        )
        runtime.bow = MeleeWeaponProfile(
            damage: bowDamage, reach: 1, speed: bowSpeed, weapon: FormID(0x0001_397E)
        )
        runtime.arrow = ArcheryAmmunition(
            item: arrow,
            damage: 8,
            profile: ProjectileProfile(speed: 3600, gravityFactor: 0.35, range: 60000)
        )
        return runtime
    }

    private static func held(_ drawing: Bool, dt: Float = 1.0 / 60) -> ArcheryIntent {
        ArcheryIntent(drawing: drawing, hasBowEquipped: true, deltaTime: dt)
    }

    @Test func pressingTheAttackButtonRaisesTheDrawEvent() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.acceptFrame(Self.held(true))

        #expect(world.raised == [ArcheryGraphNames.bowAttackStart])
        #expect(runtime.drawRequestCount == 1)
    }

    @Test func holdingRaisesNothingFurtherAndReleasingRaisesTheRelease() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.acceptFrame(Self.held(true))
        runtime.acceptFrame(Self.held(true))
        runtime.acceptFrame(Self.held(true))
        runtime.acceptFrame(Self.held(false))

        #expect(world.raised == [
            ArcheryGraphNames.bowAttackStart, ArcheryGraphNames.attackRelease
        ])
    }

    /// A crossbow release clip carries `bowZoomStop` right after `arrowRelease`.
    @Test func blockWhileDrawingZoomsUntilTheClipStopsIt() {
        let runtime = Self.runtime(world: FakeProjectileWorld())
        runtime.zoomConditions = BowZoomInput(viewShare: 0.6)
        let zooming = ArcheryIntent(
            drawing: true, hasBowEquipped: true, deltaTime: 0.1, zooming: true
        )
        runtime.acceptFrame(zooming)
        #expect(runtime.zoom.isZoomed)
        runtime.handleGraphEvents(["BowZoomStop"])
        #expect(!runtime.zoom.isZoomed)
        runtime.acceptFrame(zooming)
        #expect(!runtime.zoom.isZoomed)
    }

    @Test func aPressWithNoBowEquippedRaisesNothing() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.acceptFrame(ArcheryIntent(drawing: true, hasBowEquipped: false, deltaTime: 0.1))

        #expect(world.raised.isEmpty)
        #expect(runtime.drawRequestCount == 0)
    }

    @Test func theHoldClockAccumulatesOnlyWhileDrawing() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        for _ in 0 ..< 30 {
            runtime.acceptFrame(Self.held(true))
        }
        #expect(abs(runtime.heldSeconds - 0.5) < 0.001)

        runtime.acceptFrame(Self.held(false))
        #expect(abs(runtime.heldSeconds - 0.5) < 0.001)
    }

    /// The frame the graph reports the release is the frame a projectile
    /// exists. Nothing before it puts anything in the air.
    @Test func theGraphsReleaseEventIsWhatSpawnsTheProjectile() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.acceptFrame(Self.held(true))
        runtime.handleGraphEvents([
            ArcheryGraphNames.arrowAttach, ArcheryGraphNames.bowDrawn
        ])
        #expect(runtime.projectiles.live.isEmpty)

        let launched = runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        #expect(launched.count == 1)
        #expect(runtime.projectiles.live.count == 1)
        #expect(world.consumed == [Self.arrow])
    }

    /// The damage a shot carries is the documented combination, fixed at
    /// launch: 7 + 8 at skill 15 is 15 * 1.075 = 16.125 at a full draw.
    @Test func theLoosedShotCarriesTheDocumentedDamageCombination() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        // Past the full draw at speed 1 (1.6667 s, 100 frames).
        for _ in 0 ..< 130 {
            runtime.acceptFrame(Self.held(true))
        }
        runtime.acceptFrame(Self.held(false))

        let launched = runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        let damage = launched.first?.payload.arrow?.damage
        #expect(damage?.bowDamage == 7)
        #expect(damage?.arrowDamage == 8)
        #expect(damage?.drawFraction == 1)
        // The hit applies the Archery term, so the shot carries none: (7 + 8) x 1.
        #expect(abs((damage?.applied ?? 0) - 15) < 0.001)
    }

    @Test func aSnapShotCarriesTheMinimumDrawFraction() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        runtime.acceptFrame(Self.held(true))

        let launched = runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        #expect(
            launched.first?.payload.arrow?.damage.drawFraction
                == ArcheryDamage.minimumDrawFraction
        )
        // A partial draw is slower as well as weaker.
        let speed = simd_length(launched.first?.state.velocity ?? SIMD3())
        // The weakest shot leaves at a fifth of the `PROJ` speed.
        #expect(abs(speed - 3600 * 0.2) < 1)
    }

    /// The crossbow graph reports full draw at once, so even a snap shot is a full one.
    @Test func aCrossbowRaisesItsOwnDrawAndLoosesAFullBolt() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        runtime.bow = MeleeWeaponProfile(
            damage: 19, reach: 1, weapon: FormID(0x800), handType: .crossbow
        )
        runtime.arrow = ArcheryAmmunition(
            item: Self.arrow, damage: 10,
            profile: ProjectileProfile(speed: 3600, gravityFactor: 0.35, range: 60000),
            isBolt: true
        )
        runtime.acceptFrame(Self.held(true))
        #expect(world.raised == [ArcheryGraphNames.crossbowAttackStart])

        let launched = runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])
        #expect(launched.first?.payload.arrow?.damage.drawFraction == 1)
        #expect(runtime.settings.tiltUpAngle(firstPerson: true, bolt: true).value == 1)
        #expect(runtime.settings.tiltUpAngle(firstPerson: false, bolt: true).value == 2.5)
    }

    @Test func theBoltTiltSettingsFallBackToTheProgramDefaults() {
        let settings = ArcherySettings.resolve(store: GameSettingStore(plugins: []))
        #expect(settings.tiltUpAngle(firstPerson: true, bolt: true).value == 1)
        #expect(settings.tiltUpAngle(firstPerson: false, bolt: true).value == 2.5)
        #expect(settings.tiltUpAngle(firstPerson: true).value == 2)
        #expect(settings.report.map(\.editorID).contains("f3PBoltTiltUpAngle"))
    }

    @Test func theHoldClockRestartsAfterEveryShot() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        for _ in 0 ..< 60 {
            runtime.acceptFrame(Self.held(true))
        }
        runtime.acceptFrame(Self.held(false))

        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        #expect(runtime.heldSeconds == 0)
        #expect(abs(runtime.lastHeldSeconds - 1) < 0.001)
    }

    /// 1.3 s at speed 1 is a power of 0.725; the actor value 0.5 halves the rise.
    @Test(arguments: [(1, 0.725), (0.5, 0.5375), (0, 0.725), (-1, 0.725)] as [(Float, Float)])
    func theWeaponSpeedActorValueScalesTheDraw(multiplier: Float, power: Float) {
        let runtime = Self.runtime(world: FakeProjectileWorld())
        runtime.speedMultiplier = multiplier
        runtime.acceptFrame(Self.held(true, dt: 1.3))
        runtime.acceptFrame(Self.held(false))
        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])
        #expect(abs(runtime.lastDrawFraction - power) < 0.001)
    }

    @Test func onlyAPressReleasedLatelyGivesThePower() {
        let runtime = Self.runtime(world: FakeProjectileWorld())
        runtime.acceptFrame(Self.held(true, dt: 2))
        runtime.acceptFrame(Self.held(false))
        runtime.acceptFrame(Self.held(false, dt: 0.9))
        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])
        #expect(runtime.lastHeldSeconds == 0)
        #expect(runtime.lastDrawFraction == ArcheryDamage.minimumDrawFraction)
    }

    /// Two short presses inside the window: the shot takes the first, and holds never add up.
    @Test func theOldestOfTwoLatePressesCounts() {
        let runtime = Self.runtime(world: FakeProjectileWorld())
        runtime.acceptFrame(Self.held(true, dt: 1.3))
        runtime.acceptFrame(Self.held(false))
        runtime.acceptFrame(Self.held(true, dt: 0.2))
        runtime.acceptFrame(Self.held(false))
        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])
        #expect(abs(runtime.lastHeldSeconds - 1.3) < 0.001)
        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])
        #expect(abs(runtime.lastHeldSeconds - 0.2) < 0.001)
    }

    @Test func withNoArrowCarriedAReleaseLoosesNothing() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        runtime.arrow = nil

        let launched = runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        #expect(launched.isEmpty)
        #expect(runtime.projectiles.live.isEmpty)
        #expect(world.consumed.isEmpty)
    }

    @Test func cancellingADrawRaisesNothingAndLeavesTheDraw() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        runtime.acceptFrame(Self.held(true))
        runtime.handleGraphEvents([ArcheryGraphNames.arrowAttach])
        let raisedBefore = world.raised

        runtime.cancelDraw()

        #expect(world.raised == raisedBefore)
        #expect(runtime.state.phase == .idle)
        #expect(runtime.heldSeconds == 0)
    }

    @Test func aCancelWithNoDrawInProgressRaisesNothing() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        runtime.cancelDraw()

        #expect(world.raised.isEmpty)
    }

    /// The dev spawn control's path: the same `loose`, without the quiver.
    @Test func aDevSpawnFiresWithoutSpendingAnArrow() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)

        let projectile = runtime.loose(consumesArrow: false)

        #expect(projectile != nil)
        #expect(world.consumed.isEmpty)
        #expect(world.arrowCount == 10)
        #expect(runtime.projectiles.live.count == 1)
    }

    @Test func resetForgetsTheDrawAndEmptiesTheAir() {
        let world = FakeProjectileWorld()
        let runtime = Self.runtime(world: world)
        for _ in 0 ..< 30 {
            runtime.acceptFrame(Self.held(true))
        }
        runtime.handleGraphEvents([ArcheryGraphNames.arrowRelease])

        runtime.reset()

        #expect(runtime.heldSeconds == 0)
        #expect(runtime.state.phase == .idle)
        #expect(runtime.projectiles.live.isEmpty)
    }
}
