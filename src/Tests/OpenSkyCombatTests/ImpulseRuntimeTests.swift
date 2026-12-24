// Splashes, physics hits, fast-water knockdowns, and explosion pushes through a fake
// world (docs/skyrim/physics/impulses.md).

import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
final class FakeImpulseWorld: ImpulseWorld, ExplosionWorld {
    var bodies: [ImpulseBody] = []
    var actors: [MeleeTarget] = []
    var surface: Float? = 0
    var current: SIMD3<Float>?
    var dangerous = false
    var size = 1
    var impulses: [BodyImpulse] = []
    var knocks: [(ReferenceKey, SIMD3<Float>)] = []
    var downs: [(ReferenceKey, SIMD3<Float>)] = []
    var damage: [ReferenceKey: Float] = [:]
    var splashes: [SplashEvent] = []
    var splashBodies: [ReferenceKey: ActorSplashBody] = [:]
    var actorSplashes: [ActorSplash] = []
    var ripples: [SIMD3<Float>] = []
    var cones: [ConeObject] = []
    var formsWithKeyword: Set<ReferenceKey> = []

    func coneObjects(overlapping _: ModelBounds) -> [ConeObject] {
        cones
    }

    func formsHaveKeyword(_ forms: [ReferenceKey], keyword _: ReferenceKey) -> Bool {
        forms.contains(where: formsWithKeyword.contains)
    }

    func impulseBodies() -> [ImpulseBody] {
        bodies
    }

    func applyBodyImpulse(_ impulse: BodyImpulse) {
        impulses.append(impulse)
    }

    func impulseActors() -> [MeleeTarget] {
        actors
    }

    func actorSplashBody(of actor: ReferenceKey) -> ActorSplashBody? {
        splashBodies[actor]
    }

    func showActorSplash(_ splash: ActorSplash) {
        actorSplashes.append(splash)
    }

    func waterHeight(at _: SIMD2<Float>) -> Float? {
        surface
    }

    func waterCurrent(at _: SIMD3<Float>) -> SIMD3<Float>? {
        current
    }

    func isDangerousWater(at _: SIMD3<Float>) -> Bool {
        dangerous
    }

    func raceSize(of _: ReferenceKey) -> Int {
        size
    }

    func knockActor(_ actor: ReferenceKey, velocity: SIMD3<Float>, knockdown _: Bool) -> Bool {
        knocks.append((actor, velocity))
        return true
    }

    func isPushable(_: ReferenceKey) -> Bool {
        true
    }

    func knockDown(_ actor: ReferenceKey, from source: SIMD3<Float>, magnitude _: Float) -> Bool {
        downs.append((actor, source))
        return true
    }

    func actorHealth(of _: ReferenceKey) -> (current: Float, maximum: Float)? {
        (100, 100)
    }

    func applyPhysicsDamage(_ amount: Float, to actor: ReferenceKey) -> Bool {
        damage[actor, default: 0] += amount
        return true
    }

    var destructibles: Set<ReferenceKey> = []
    private(set) var objectDamage: [ReferenceKey: Float] = [:]

    func applyPhysicsDestruction(_ amount: Float, to object: ReferenceKey) -> Bool {
        guard destructibles.contains(object) else { return false }
        objectDamage[object, default: 0] += amount
        return true
    }

    func showSplash(_ splash: SplashEvent) {
        splashes.append(splash)
    }

    func explosionTargets() -> [MeleeTarget] {
        actors
    }

    func explosionViewer() -> SIMD3<Float>? {
        nil
    }

    func applyExplosionDamage(
        _: Float, to _: ReferenceKey, from _: ReferenceKey?
    ) -> Bool {
        false
    }

    func playExplosionSound(_: ReferenceKey, at _: SIMD3<Float>) {}
    func startExplosionImageSpace(
        _: ReferenceKey, strength _: Float, target _: SIMD3<Float>?, model _: String?
    ) {}
    func placeExplosionHazard(
        _: ReferenceKey, at _: SIMD3<Float>, cause _: ReferenceKey?
    ) -> Bool {
        false
    }

    func explosionModelState(_: String) -> ExplosionModelState {
        .loaded(ExplosionModelTiming())
    }

    func showExplosionModel(_: String, at _: SIMD3<Float>, seconds _: Float) {}

    func showWaterRipple(at position: SIMD3<Float>, strength _: Float) {
        ripples.append(position)
    }
}

@MainActor
struct ImpulseRuntimeTests {
    private let world = FakeImpulseWorld()

    private func body(
        at position: SIMD3<Float>, mass: Float = 30, speed: Float = 0, fall: Float = 0
    ) -> ImpulseBody {
        ImpulseBody(
            key: .generated(7), reference: FormID(0x77), position: position,
            velocity: SIMD3(speed, 0, -fall), mass: mass, boundingRadius: 10, kind: .clutter
        )
    }

    @Test func aKnockdownWithAStaggerFactorFallsBackToThePlainKnockdown() {
        let knocked = world.knockDown(.player, from: SIMD3(1, 2, 3), magnitude: 4, staggerMult: 0.5)
        #expect(knocked)
        #expect(world.downs.map(\.1) == [SIMD3(1, 2, 3)])
    }

    @Test func aBodyThatFallsIntoWaterSplashesOnce() {
        let runtime = ImpulseRuntime(world: world)
        world.bodies = [body(at: SIMD3(0, 0, 20), fall: 100)]
        runtime.advance()
        world.bodies = [body(at: SIMD3(0, 0, -5), fall: 100)]
        runtime.advance()
        runtime.advance()
        #expect(world.splashes.count == 1)
        // 30 kg plus 0.05 times 100 units a second is 35, not over the heavy 35.
        #expect(world.splashes.first?.weight == .medium)
        #expect(world.splashes.first?.scale == 0.75)
        #expect(world.splashes.first?.position.z == 0)
        #expect(world.splashes.first?.model == "Effects\\waterSplash.nif")
    }

    @Test func somethingThatLoadsInWaterDoesNotSplash() {
        let runtime = ImpulseRuntime(world: world)
        world.bodies = [body(at: SIMD3(0, 0, -5))]
        runtime.advance()
        #expect(world.splashes.isEmpty)
    }

    @Test func splashWeightFollowsTheMassAndTheFallSpeed() {
        let water = WaterImpactSettings.vanilla
        #expect(WaterImpacts.weight(mass: 2, settings: water) == .silent)
        #expect(WaterImpacts.weight(mass: 6, settings: water) == .light)
        #expect(WaterImpacts.weight(mass: 6, verticalSpeed: -400, settings: water) == .medium)
        #expect(WaterImpacts.weight(mass: 40, settings: water) == .heavy)
        #expect(WaterImpacts.weight(mass: 40, leaving: true, settings: water) == .light)
        #expect(WaterImpacts.weight(mass: nil, settings: water) == .heavy)
    }

    @Test func aBodyLeavingTheWaterSplashesAtHalfItsValue() {
        let runtime = ImpulseRuntime(world: world)
        world.bodies = [body(at: SIMD3(0, 0, -5), mass: 60, fall: -10)]
        runtime.advance()
        world.bodies = [body(at: SIMD3(0, 0, 5), mass: 60, fall: -10)]
        runtime.advance()
        // (60 + 0.5) * 0.5 is 30.25: a medium splash.
        #expect(world.splashes.map(\.weight) == [.medium])
    }

    @Test func splashesAnywhereKeepTheTimerApart() {
        var tracker = SplashTracker()
        let water = WaterImpactSettings.vanilla
        func samples(z: Float) -> [WaterSample] {
            (1 ... 2).map {
                WaterSample(
                    key: .generated(UInt64($0)), position: SIMD3(0, 0, z), mass: 30,
                    waterHeight: 0, verticalSpeed: -50
                )
            }
        }
        _ = tracker.update(samples(z: 10), settings: water)
        #expect(tracker.update(samples(z: -10), deltaTime: 0.1, settings: water).count == 1)
        _ = tracker.update(samples(z: 10), deltaTime: 0.1, settings: water)
        #expect(tracker.update(samples(z: -10), deltaTime: 0.3, settings: water).count == 1)
    }

    @Test func aFastHeavyBodyHurtsAnActorOncePerContact() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, 0))]
        world.bodies = [body(at: SIMD3(10, 0, 50), mass: 60, speed: 1000)]
        runtime.advance()
        runtime.advance()
        #expect(abs((world.damage[.player] ?? 0) - 5.5) < 0.0001)
    }

    /// The game's example: a body at 700 and an actor at 300 the same way meet at 400.
    @Test func anActorThatRunsAwayFromABodyIsHitLessHard() {
        let body = SIMD3<Float>(700, 0, 0)
        #expect(PhysicsDamage.strikeSpeed(body: body, actor: SIMD3(300, 50, 0)) == 400)
        #expect(PhysicsDamage.strikeSpeed(body: body, actor: SIMD3(-300, 0, 0)) == 700)
        #expect(PhysicsDamage.strikeSpeed(body: .zero, actor: SIMD3(300, 0, 0)) == 0)

        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(-30, 0, 0))]
        runtime.advance(deltaTime: 0.1)
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, 0))]
        world.bodies = [self.body(at: SIMD3(10, 0, 50), mass: 60, speed: 700)]
        runtime.advance(deltaTime: 0.1)
        #expect(world.damage.isEmpty)
        // The actor stands still now, so the same body hurts.
        runtime.advance(deltaTime: 0.1)
        #expect((world.damage[.player] ?? 0) > 0)
    }

    @Test func aContactDamagesADestructibleObjectOnceByTheContactSpeed() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        let barrel = ReferenceKey.generated(70)
        world.destructibles = [barrel]
        var struck = body(at: SIMD3(10, 0, 50), mass: 60, speed: 1000)
        struck.touches = [ImpulseTouch(
            struck: barrel, otherMass: 60, speed: 1000 * PhysicsStep.havokToGameUnits
        )]
        world.bodies = [struck]
        runtime.advance()
        runtime.advance()
        #expect(abs((world.objectDamage[barrel] ?? 0) - 5.5) < 0.0001)
    }

    @Test func aBodyNearAnObjectItDoesNotTouchDoesNoDamage() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        let barrel = ReferenceKey.generated(70)
        world.destructibles = [barrel]
        world.bodies = [body(at: SIMD3(10, 0, 50), mass: 60, speed: 1000)]
        runtime.advance()
        #expect(world.objectDamage.isEmpty)
    }

    @Test func aMasslessSideCountsAsTheTopTierAgainstAnObject() {
        let damage = PhysicsDamage.objectDamage(
            otherMass: 0, speed: 600 * PhysicsStep.havokToGameUnits, settings: .vanilla
        )
        #expect(abs(damage - 10 * 1.06) < 0.0001)
    }

    /// The minimum of 500 is about 35,000 game units per second for an object.
    @Test func aFastThrowDoesNotDamageAnObject() {
        #expect(PhysicsDamage.objectDamage(otherMass: 60, speed: 34900, settings: .vanilla) == 0)
        #expect(PhysicsDamage.objectDamage(otherMass: 60, speed: 35100, settings: .vanilla) > 0)
    }

    @Test func aBodyThePlayerThrewHurtsOnlyOthersUntilItHits() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        let bandit = ReferenceKey.generated(71)
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, 0))]
        let thrown = body(at: SIMD3(10, 0, 50), mass: 60, speed: 1000)
        world.bodies = [thrown]
        runtime.markThrownByPlayer(thrown.key)
        runtime.advance()
        #expect(world.damage.isEmpty)

        world.actors.append(MeleeTarget(key: bandit, feet: SIMD3(0, 0, 0)))
        runtime.advance()
        #expect(world.damage[.player] == nil)
        #expect((world.damage[bandit] ?? 0) > 0)

        runtime.advance()
        #expect((world.damage[.player] ?? 0) > 0)
    }

    @Test func exactlyTheMinimumSpeedDoesNoDamage() {
        #expect(PhysicsDamage.damage(mass: 100, speed: 500, settings: .vanilla) == 0)
        #expect(PhysicsDamage.damage(mass: 100, speed: 501, settings: .vanilla) > 0)
    }

    @Test func anActorsOwnBodyDoesNotHurtAnActor() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = nil
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, 0))]
        world.bodies = [ImpulseBody(
            key: .generated(8), reference: FormID(0x78), position: SIMD3(10, 0, 50),
            velocity: SIMD3(1000, 0, 0), mass: 60, boundingRadius: 10, kind: .biped
        )]
        runtime.advance()
        #expect(world.damage.isEmpty)
    }

    @Test func fastWaterKnocksDownAlongItsFlow() {
        let runtime = ImpulseRuntime(world: world)
        world.surface = 100
        world.current = SIMD3(4 * WaterImpacts.havokScale, 0, 0)
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, 0))]
        runtime.advance()
        runtime.advance()
        // 4 Havok units a second passes 5 times the normal 0.75.
        #expect(world.knocks.count == 1)
        #expect(world.knocks.first?.1.x == 4 * WaterImpacts.havokScale)
        world.size = 3
        #expect(!WaterImpacts.knocksDown(flowSpeed: 4, raceSize: 3, settings: .vanilla))
    }

    @Test func anExplosionPushesBodiesAndKnocksDownByItsFlags() {
        let impulses = ImpulseRuntime(world: world)
        let explosions = ExplosionRuntime(world: world)
        explosions.impulses = impulses
        world.surface = 100
        world.bodies = [body(at: SIMD3(100, 0, 10))]
        world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 50, 0))]
        var spec = ExplosionSpec(name: "Test", radius: 320, force: 6, model: "fx/blast.nif")
        explosions.detonate(spec, at: SIMD3(0, 0, 20), cause: .debug)
        #expect(world.impulses.isEmpty, "the push comes one update after the hit")
        explosions.advance(0.1)
        explosions.advance(0.1)
        #expect(world.impulses.count == 1)
        #expect(world.downs.isEmpty)
        spec.knockdown = .always
        explosions.detonate(spec, at: SIMD3(0, 0, 20), cause: .debug)
        #expect(world.downs.count == 1)
        #expect(world.splashes.first?.model == "Effects\\ExplosionSplash.nif")
    }

    @Test func aBlastSplashesOnlyBelowATenthOfItsRadiusUnderTheSurface() throws {
        let shallow = WaterImpacts.explosionSplash(
            at: SIMD3(0, 0, -20), radius: 320, waterHeight: 0, settings: .vanilla
        )
        let deep = try #require(WaterImpacts.explosionSplash(
            at: SIMD3(0, 0, -50), radius: 320, waterHeight: 0, settings: .vanilla
        ))
        #expect(shallow == nil)
        #expect(abs(deep.scale - 320 / 250) < 0.0001)
    }
}
