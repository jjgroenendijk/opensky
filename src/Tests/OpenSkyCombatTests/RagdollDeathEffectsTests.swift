// The death effects against a fake world: the push of the killing hit, the weapon
// drop, the head cut and its fall, and the excess-dead rule.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollDeathEffectsTests {
    private static let victim = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x201)

    private static func session(
        settings: DeathSettings = .vanilla
    ) -> (RagdollCoordinator, FakeRagdollSessionWorld) {
        let world = FakeRagdollSessionWorld()
        world.ragdollResidents = [RagdollResident(key: victim, position: SIMD3(100, 0, 0))]
        let coordinator = RagdollCoordinator(
            store: WorldStateStore(),
            world: world,
            data: RagdollSessionData(
                loadDefinition: { _, _, _ in RagdollFixture.limb().definition },
                deathSettings: settings
            )
        )
        return (coordinator, world)
    }

    /// `Bone1` is the parent of `Bone2`, 24 units along x.
    private static let neckAlongX = Dictionary(uniqueKeysWithValues: (0 ..< 3).map {
        ("Bone\($0)", MatrixMath.translation(SIMD3(Float($0) * 24, 0, 120)))
    })

    private static func kill(_ coordinator: RagdollCoordinator, _ world: FakeRagdollSessionWorld) {
        world.zeroHealth = [victim]
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
    }

    @Test
    func meleeForceBlendsByDamageAndHoldsAtTheEnds() {
        let settings = DeathSettings.vanilla
        #expect(settings.melee.force(for: 1) == 4)
        #expect(settings.melee.force(for: 40) == 12)
        #expect(settings.melee.force(for: 500) == 12)
        #expect(settings.melee.force(for: -3) == 4)
        #expect(abs(settings.melee.force(for: 20.5) - 8) < 1e-4)
    }

    @Test
    func aSpellPushesAsARangedHitTimesItsMultiplier() {
        let settings = DeathSettings.vanilla
        let ranged = settings.force(of: CombatHitRecord(damage: 50, kind: .ranged))
        #expect(ranged == 30)
        #expect(settings.force(of: CombatHitRecord(damage: 50, kind: .spell)) == 60)
        #expect(settings.force(of: CombatHitRecord(damage: 50, kind: .other)) == 0)
    }

    @Test
    func aKillingHitPushesTheBodyAndDropsItsWeapon() {
        let (coordinator, world) = Self.session()
        world.dropsWeapon = true
        coordinator.noteHit(
            CombatHitRecord(damage: 40, kind: .melee, attacker: .player), on: Self.victim
        )
        Self.kill(coordinator, world)
        #expect(coordinator.deathEffects.pushedBodies == 1)
        #expect(coordinator.deathEffects.droppedWeapons == 1)
        #expect(coordinator.publishPoses().allSatisfy {
            if case .publishSeveredHeads = $0 {
                return false
            }
            return true
        }, "a dropped weapon leaves through a rebuild, not through a pose")
    }

    @Test
    func anOldHitDoesNotPush() {
        let (coordinator, world) = Self.session()
        coordinator.noteHit(
            CombatHitRecord(damage: 40, kind: .melee, attacker: .player), on: Self.victim
        )
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 3)
        Self.kill(coordinator, world)
        #expect(coordinator.deathEffects.pushedBodies == 0)
    }

    @Test
    func aKillingBlowNeverCutsTheHead() {
        let (coordinator, world) = Self.session()
        world.severable = "Bone2"
        coordinator.noteHit(
            CombatHitRecord(damage: 500, kind: .melee, attacker: .player), on: Self.victim
        )
        Self.kill(coordinator, world)
        #expect(coordinator.deathEffects.dismemberments == 0)
        #expect(world.decapitations.isEmpty)
    }

    @Test
    func theLivingCannotBeCut() {
        let (coordinator, world) = Self.session()
        world.severable = "NPC Head [Head]"
        #expect(!coordinator.dismember(Self.victim))
    }

    @Test
    func excessDeadRemovesTheOldestUnkeptBodiesOnceDeadLongEnough() {
        var settings = DeathSettings.vanilla
        settings.excessDeadCount = 1
        settings.excessDeadSeconds = 10
        let first = ReferenceKey.plugin(name: "skyrim.esm", objectID: 1)
        let second = ReferenceKey.plugin(name: "skyrim.esm", objectID: 2)
        let third = ReferenceKey.plugin(name: "skyrim.esm", objectID: 3)
        let dead = [(key: third, diedAt: Float(5)), (first, 0), (second, 1)]
        #expect(ExcessDeadRule.removals(
            dead: dead, kept: { _ in false }, now: 20, settings: settings
        ) == [first, second])
        #expect(ExcessDeadRule.removals(
            dead: dead, kept: { $0 == first }, now: 20, settings: settings
        ) == [second, third])
        #expect(ExcessDeadRule.removals(
            dead: dead, kept: { _ in false }, now: 10.5, settings: settings
        ) == [first], "the second has been dead only 9.5 s")
        settings.excessDeadCount = 3
        #expect(ExcessDeadRule.removals(
            dead: dead, kept: { _ in false }, now: 99, settings: settings
        ).isEmpty)
    }

    @Test
    func theDecapitateEventCutsALivingActorAndTheDeathKeepsTheCut() throws {
        let (coordinator, world) = Self.session()
        world.severable = "NPC Head [Head]"
        world.animatedBones = ["NPC Head [Head]": MatrixMath.translation(SIMD3(100, 0, 120))]
        #expect(!coordinator.dismember(Self.victim), "the debug cut wants a dead actor")
        #expect(coordinator.decapitate(Self.victim))
        let alive = try #require(
            coordinator.store.component(ActorDeathState.self, for: Self.victim)
        )
        #expect(!alive.isDead)
        #expect(alive.severedNode == "NPC Head [Head]")
        _ = coordinator.publishPoses()
        #expect(coordinator.severedHeads[Self.victim] != nil)
        #expect(!coordinator.decapitate(Self.victim), "a cut head stays cut")

        Self.kill(coordinator, world)
        let dead = try #require(
            coordinator.store.component(ActorDeathState.self, for: Self.victim)
        )
        #expect(dead.isDead)
        #expect(dead.severedNode == "NPC Head [Head]")
    }

    @Test
    func withGoreOffTheDecapitateEventOnlyMarksTheActor() throws {
        let (coordinator, world) = Self.session()
        world.severable = "NPC Head [Head]"
        world.hidesGore = true
        #expect(coordinator.decapitate(Self.victim))
        let state = try #require(
            coordinator.store.component(ActorDeathState.self, for: Self.victim)
        )
        #expect(state.wearsDecapitationArmour)
        #expect(state.severedNode == nil)
        #expect(coordinator.severedHeads.isEmpty)
        #expect(world.decapitations.isEmpty, "no blood")
        world.hidesGore = false
        #expect(!coordinator.decapitate(Self.victim), "the actor is already decapitated")
    }

    @Test
    func aCutHeadFallsAndPublishesItsOwnPose() throws {
        let (coordinator, world) = Self.session()
        world.severable = "Bone2"
        world.animatedBones = Self.neckAlongX
        Self.kill(coordinator, world)
        #expect(coordinator.dismember(Self.victim))
        _ = coordinator.publishPoses()
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 0.1)
        let heads = coordinator.publishPoses().compactMap { command in
            if case let .publishSeveredHeads(poses) = command {
                return poses
            }
            return nil
        }
        let head = try #require(heads.first?[0x201]?["Bone2"])
        #expect(head.columns.3.x > 55, "the head left its place at 48 along the neck")
    }

    @Test
    func aHeadAtTheCutDrawsWhereItWas() throws {
        let place = MatrixMath.translation(SIMD3(5, 0, 0))
        let neck = MatrixMath.translation(SIMD3(0, 0, 110))
        let pose = ["NPC Head [Head]": MatrixMath.translation(SIMD3(0, 0, 120)), "Neck": neck]
        let head = try #require(SeveredHead(
            key: Self.victim, cell: FakeRagdollSessionWorld.cell, node: "NPC Head [Head]",
            pose: pose, actorToWorld: place, launch: nil
        ))
        let drawn = try #require(head.bonePose(actorToWorld: place)["Neck"])
        #expect(simd_almost_equal_elements(drawn, neck, 1e-4))
        #expect(head.body.linearVelocity == .zero, "a head with no throw only drops")
    }

    /// The skeleton's head body sits beside the bone, in the pose the skeleton was built in.
    @Test
    func aHeadTakesTheSkeletonsOwnBodyAndTurnsAboutItsCentre() throws {
        let bone = try #require(
            RagdollFixture.limb().definition.bones.first { $0.boneName == "Bone2" }
        )
        let place = MatrixMath.translation(SIMD3(5, 40, 60))
        var head = try #require(SeveredHead(
            key: Self.victim, cell: FakeRagdollSessionWorld.cell, node: "Bone2",
            pose: ["Bone2": place], actorToWorld: matrix_identity_float4x4, bone: bone
        ))
        #expect(head.body.definition.mass == bone.body.mass)
        #expect(simd_almost_equal_elements(head.boneFrame, place, 1e-3))
        head.advance(by: 0.5, world: DynamicStepWorld())
        let saved = try #require(SeveredHead(
            key: Self.victim, cell: FakeRagdollSessionWorld.cell, node: "Bone2",
            pose: ["Bone2": place], actorToWorld: matrix_identity_float4x4, bone: bone,
            rest: head.restTransform
        ))
        #expect(simd_distance(saved.body.position, head.body.position) < 0.01)
        #expect(saved.body.isSleeping)
    }

    @Test
    func aDroppedHeadComesToRestOnTheFloor() throws {
        let floor = DynamicStepWorld(
            staticCandidates: DynamicBodyScene.query([DynamicBodyScene.floor()])
        )
        var head = try #require(SeveredHead(
            key: Self.victim, cell: FakeRagdollSessionWorld.cell, node: "NPC Head [Head]",
            pose: ["NPC Head [Head]": MatrixMath.translation(SIMD3(0, 0, 120))],
            actorToWorld: matrix_identity_float4x4, launch: nil
        ))
        for _ in 0 ..< 300 {
            head.advance(by: 1 / 60, world: floor)
        }
        #expect(head.body.isSleeping, "a sphere in its contact margin keeps the floor")
        #expect(abs(head.body.position.z - head.body.definition.boundingRadius) < 2)
    }

    @Test
    func aHeadCutFromAFallenBodyStartsAtItsDrawnNeck() throws {
        let (coordinator, world) = Self.session()
        world.severable = "Bone2"
        world.animatedBones = Dictionary(uniqueKeysWithValues: (0 ..< 3).map {
            ("Bone\($0)", MatrixMath.translation(SIMD3(Float($0) * 24, 0, 120)))
        })
        Self.kill(coordinator, world)
        for _ in 0 ..< 30 {
            _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
        }
        let published = coordinator.publishPoses().compactMap { command -> float4x4? in
            guard case let .publishPoses(poses) = command else { return nil }
            return poses[0x201]?["Bone2"]
        }
        let drawn = try #require(published.first)

        #expect(coordinator.dismember(Self.victim))
        _ = coordinator.publishPoses()

        let head = try #require(coordinator.severedHeads[Self.victim])
        let start = SIMD3(drawn.columns.3.x, drawn.columns.3.y, drawn.columns.3.z)
        let place = head.restTransform.position
        #expect(simd_distance(place, start) < 1, "not the standing pose at 120")
    }
}

extension RagdollDeathEffectsTests {
    @Test
    func aHeadKeepsFlyingThroughAFrameItsBodyHasNoPose() throws {
        let (coordinator, world) = Self.session()
        world.severable = "Bone2"
        world.animatedBones = Self.neckAlongX
        Self.kill(coordinator, world)
        #expect(coordinator.dismember(Self.victim))
        _ = coordinator.publishPoses()
        let residents = world.ragdollResidents

        world.ragdollResidents = []
        _ = coordinator.publishPoses()
        world.ragdollResidents = residents
        _ = coordinator.publishPoses()

        let head = try #require(coordinator.severedHeads[Self.victim])
        #expect(head.body.linearVelocity.x > 0, "the same head, not one dropped anew")
    }
}
