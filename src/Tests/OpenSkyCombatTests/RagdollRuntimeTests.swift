// Death activation against a fake world. The fake says whether a graph took
// the raised events, which decides whether death waits for the graph's
// hand-off or happens at once.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollRuntimeTests {
    private static let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x1234)
    private static let cell = CellSceneLocation.interior(FormID(0x20))

    /// A death whose graph takes the events waits for the hand-off: the actor is
    /// recorded dead and no bodies exist yet.
    @Test
    func aGraphDrivenDeathWaitsForTheHandOff() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        #expect(runtime.noteZeroHealth(of: Self.key))
        #expect(world.raised == RagdollGraphNames.deathEvents)
        #expect(runtime.isDead(Self.key))
        #expect(runtime.world.ragdollCount == 0)
        #expect(runtime.pendingHandOffs.contains(Self.key))
        #expect(runtime.graphDrivenDeathCount == 1)
        #expect(runtime.fallbackDeathCount == 0)
    }

    /// The hand-off event spawns the bodies.
    @Test
    func theHandOffEventSpawnsTheBodies() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        runtime.noteZeroHealth(of: Self.key)
        #expect(world.raised == RagdollGraphNames.deathEvents)
        #expect(runtime.handleGraphEvents([RagdollGraphNames.addRagdollToWorld], on: Self.key))
        #expect(runtime.world.ragdollCount == 1)
        #expect(runtime.pendingHandOffs.isEmpty)
        let instance = runtime.world.instance(for: Self.key)
        #expect(instance?.bodies.count == 3)
        #expect(instance?.blendDuration == runtime.blendDuration)
    }

    /// `RagdollInstant` skips the blend, which is the difference between the two
    /// hand-off spellings.
    @Test
    func theInstantHandOffSkipsTheBlend() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        runtime.noteZeroHealth(of: Self.key)
        runtime.handleGraphEvents([RagdollGraphNames.ragdollInstant], on: Self.key)
        #expect(world.states[Self.key]?.isDead == true)
        #expect(runtime.world.instance(for: Self.key)?.blendDuration == 0)
        #expect(runtime.world.instance(for: Self.key)?.simulationWeight == 1)
    }

    /// An unrelated event is not a hand-off.
    @Test
    func anUnrelatedEventIsNotAHandOff() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        runtime.noteZeroHealth(of: Self.key)
        #expect(world.states[Self.key]?.isDead == true)
        #expect(!runtime.handleGraphEvents(["FootLeft", "attackStart"], on: Self.key))
        #expect(runtime.world.ragdollCount == 0)
    }

    /// The grab spring sets one body's velocity; a body the ragdoll lacks is refused.
    @Test
    func steeringABodySetsItsVelocity() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        runtime.noteZeroHealth(of: Self.key)
        runtime.handleGraphEvents([RagdollGraphNames.addRagdollToWorld], on: Self.key)
        let velocity = SIMD3<Float>(0, 0, 50)
        #expect(runtime.steerBody(1, of: Self.key, velocity: velocity))
        #expect(runtime.world.instance(for: Self.key)?.bodies[1].linearVelocity == velocity)
        #expect(!runtime.steerBody(9, of: Self.key, velocity: velocity))
        withExtendedLifetime(world) {}
    }

    /// An actor with no graph attached still falls: the death events go
    /// unclaimed, so the runtime hands off itself and says that it did.
    @Test
    func aGraphlessDeathFallsBackToAnImmediateHandOff() {
        let (runtime, world) = Self.session(declaring: [])
        #expect(runtime.noteZeroHealth(of: Self.key))
        #expect(world.raised == RagdollGraphNames.deathEvents)
        #expect(runtime.world.ragdollCount == 1)
        #expect(runtime.fallbackDeathCount == 1)
        #expect(runtime.graphDrivenDeathCount == 0)
        #expect(runtime.pendingHandOffs.isEmpty)
    }

    /// Killing an already-dead actor does nothing, so a per-frame sweep over
    /// every resident actor is safe to run without tracking edges.
    @Test
    func killingATwiceDeadActorIsANoOp() {
        let (runtime, world) = Self.session(declaring: [])
        #expect(runtime.noteZeroHealth(of: Self.key))
        let raisedOnce = world.raised.count
        #expect(!runtime.noteZeroHealth(of: Self.key))
        #expect(world.raised.count == raisedOnce)
        #expect(runtime.world.ragdollCount == 1)
    }

    /// The dev trigger kills and hands off in one call, which is what the readout
    /// button does.
    @Test
    func theDevTriggerKillsAndHandsOff() {
        let (runtime, world) = Self.session(declaring: RagdollGraphNames.deathEvents)
        #expect(runtime.trigger(Self.key))
        #expect(world.states[Self.key]?.isDead == true)
        #expect(runtime.isDead(Self.key))
        #expect(runtime.world.ragdollCount == 1)
    }

    /// A corpse that settles writes its resting root transform into the death
    /// component, which is what a save records.
    @Test
    func aSettledCorpseRecordsItsRestingTransform() {
        let (runtime, world) = Self.session(declaring: [])
        world.ragdollStepWorld = RagdollFixture.floorWorld()
        runtime.noteZeroHealth(of: Self.key)
        for _ in 0 ..< 400 {
            runtime.advance(by: PhysicsStep.fixedTimeStep * 8)
        }
        #expect(runtime.world.instance(for: Self.key)?.isSettled == true)
        #expect(world.states[Self.key]?.restingTransform != nil)
    }

    /// A dead actor opens as a corpse, and searching it is recorded.
    @Test
    func aCorpseRecordsThatItWasLooted() {
        let (runtime, world) = Self.session(declaring: [])
        #expect(!runtime.opensAsCorpse(Self.key))
        runtime.noteZeroHealth(of: Self.key)
        #expect(runtime.opensAsCorpse(Self.key))
        #expect(world.states[Self.key]?.wasLooted == false)
        runtime.noteLooted(Self.key)
        #expect(world.states[Self.key]?.wasLooted == true)
        // A second search writes nothing further.
        let writeCount = world.writes.count
        runtime.noteLooted(Self.key)
        #expect(world.writes.count == writeCount)
    }

    /// A living actor cannot be looted as a corpse.
    @Test
    func aLivingActorIsNotLootable() {
        let (runtime, world) = Self.session(declaring: [])
        runtime.noteLooted(Self.key)
        #expect(world.writes.isEmpty)
    }

    /// A reset drops the live ragdolls but not the deaths, which belong to the
    /// store.
    @Test
    func resetKeepsTheDeathAndDropsTheBodies() {
        let (runtime, world) = Self.session(declaring: [])
        runtime.noteZeroHealth(of: Self.key)
        runtime.reset()
        #expect(runtime.world.ragdollCount == 0)
        #expect(world.states[Self.key]?.isDead == true)
    }

    /// An actor the session cannot resolve a skeleton for is not killed at all,
    /// rather than being recorded dead with no way to fall.
    @Test
    func anUnresolvableActorIsNotKilled() {
        let (runtime, world) = Self.session(declaring: [])
        world.actor = nil
        #expect(!runtime.noteZeroHealth(of: Self.key))
        #expect(world.states.isEmpty)
    }

    /// An actor no loaded cell holds dies in its plugin cell, with its death events,
    /// and no body falls.
    @Test
    func anUnloadedActorDiesWithoutABody() {
        let (runtime, world) = Self.session(declaring: [])
        world.actor = nil
        world.unloadedHomes[Self.key] = Self.cell
        var events: [ReferenceKey] = []
        world.deathEvents = { key, _ in
            events.append(key)
            return 1
        }
        #expect(runtime.noteZeroHealth(of: Self.key))
        #expect(world.states[Self.key]?.isDead == true)
        #expect(events == [Self.key])
        #expect(world.raised.isEmpty)
        #expect(runtime.world.ragdollCount == 0)
        #expect(!runtime.noteZeroHealth(of: Self.key))
    }

    // MARK: - The dying time

    /// Records each `OnDying` and `OnDeath` of a session.
    @MainActor private final class Moments {
        let world: FakeRagdollWorld
        var log: [String] = []

        init(of world: FakeRagdollWorld) {
            self.world = world
            world.dyingEvents = { [weak self] _, _ in
                self?.log.append("dying")
                return 1
            }
            world.deathEvents = { [weak self] _, killer in
                self?.log.append(killer == nil ? "dead" : "dead by a killer")
                return 1
            }
        }
    }

    private static func timedSession() -> (RagdollRuntime, Moments) {
        let (runtime, world) = session(declaring: RagdollGraphNames.deathEvents)
        return (runtime, Moments(of: world))
    }

    /// `fDyingTimer` is 2 s.
    @Test func onDeathFollowsOnDyingAfterTheDyingTime() {
        let (runtime, moments) = Self.timedSession()
        let world = moments.world
        runtime.noteZeroHealth(of: Self.key, killer: .player)
        #expect(runtime.isDead(Self.key))
        runtime.advance(by: 1.9)
        #expect(moments.log == ["dying"])
        runtime.advance(by: 0.2)
        runtime.advance(by: 3)
        #expect(moments.log == ["dying", "dead by a killer"])
        #expect(runtime.deathEventsQueued == 2)
        withExtendedLifetime(world) {}
    }

    @Test func aStraightRagdollIsDeadAtOnce() {
        let (runtime, moments) = Self.timedSession()
        let world = moments.world
        runtime.noteZeroHealth(of: Self.key, killer: nil, manner: .straightToRagdoll)
        #expect(moments.log == ["dying", "dead"])
        #expect(world.manners == [.straightToRagdoll])
        runtime.advance(by: 3)
        #expect(moments.log.count == 2)
    }

    @Test func aBodyThatUnloadsIsDeadAtOnce() {
        let (runtime, moments) = Self.timedSession()
        let world = moments.world
        runtime.noteZeroHealth(of: Self.key)
        world.hasUnloadedBodies = true
        runtime.advance(by: 0.1)
        #expect(moments.log == ["dying", "dead"])
    }

    @Test func aResurrectedActorGetsNoOnDeath() {
        let (runtime, moments) = Self.timedSession()
        let world = moments.world
        runtime.noteZeroHealth(of: Self.key)
        world.states[Self.key] = nil
        runtime.advance(by: 3)
        #expect(moments.log == ["dying"])
    }

    // MARK: - Fixture

    /// A runtime and the fake it resolves against.
    ///
    /// Both halves have to be bound by the caller. `RagdollRuntime` holds its
    /// seam weakly — the session owns the world, not the other way round, the
    /// same as `MeleeCombatRuntime` — so a test that discards the fake is
    /// testing a runtime with no world attached.
    private static func session(
        declaring events: [String]
    ) -> (RagdollRuntime, FakeRagdollWorld) {
        let world = FakeRagdollWorld()
        world.declaredEvents = Set(events)
        world.actor = RagdollActor(
            key: key,
            cell: cell,
            reference: FormID(0x30),
            definition: RagdollFixture.limb().definition,
            animatedBoneMatrices: (0 ..< 3).map {
                MatrixMath.translation(
                    SIMD3(Float($0) * RagdollFixture.boneHalfLength * 2, 0, 120)
                )
            },
            actorToWorld: matrix_identity_float4x4
        )
        return (RagdollRuntime(seam: world), world)
    }

    /// A bone's own factor wins over the one for the whole body.
    @Test func aRagdollsGravityIsScaledPerBone() throws {
        let (runtime, world) = Self.session(declaring: [])
        defer { withExtendedLifetime(world) {} }
        runtime.noteZeroHealth(of: Self.key)
        let bones = try #require(runtime.world.instance(for: Self.key)).definition.bones
        let first = try #require(bones.first).boneName
        runtime.scaleGravity(of: Self.key, by: 0.5, bones: [first: 0])
        let scales = runtime.world.instance(for: Self.key)?.bodies.map(\.gravityScale) ?? []
        #expect(scales.first == 0)
        #expect(scales.dropFirst().allSatisfy { $0 == 0.5 })
    }
}
