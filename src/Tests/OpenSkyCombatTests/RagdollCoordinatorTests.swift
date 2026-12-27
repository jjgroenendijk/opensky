// The ragdoll shell against a fake world: the death sweep, the definition
// cache, pose publishing, the readout trigger, and the corpse search.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollCoordinatorTests {
    private static let near = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)
    private static let far = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x102)

    /// The loader counts its calls and returns the fixture limb.
    private final class Loader {
        var calls = 0
        var resolves = true
        /// The biped part numbers of the bones; empty for the plain limb.
        var parts: [UInt8?] = []

        func load(_: String, _: HKASkeleton, _: Float) -> RagdollDefinition? {
            calls += 1
            guard resolves else { return nil }
            return parts.isEmpty ? RagdollFixture.limb().definition
                : RagdollFixture.definition(boneCount: 3, joints: [], parts: parts)
        }
    }

    private struct Session {
        let coordinator: RagdollCoordinator
        let world: FakeRagdollSessionWorld
        let loader: Loader
    }

    private static func session(residents: [ReferenceKey] = [near, far]) -> Session {
        let world = FakeRagdollSessionWorld()
        world.ragdollResidents = residents.enumerated().map { index, key in
            RagdollResident(key: key, position: SIMD3(Float(index + 1) * 100, 0, 0))
        }
        let loader = Loader()
        let coordinator = RagdollCoordinator(
            store: WorldStateStore(),
            world: world,
            data: RagdollSessionData(loadDefinition: loader.load)
        )
        return Session(coordinator: coordinator, world: world, loader: loader)
    }

    @Test
    func aZeroHealthActorDiesOnceAndIsReportedOnce() throws {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        world.zeroHealth = [Self.far]
        let first = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
        let second = coordinator.advance(
            events: [],
            controls: RagdollGraphControls(),
            delta: 1 / 60
        )
        #expect(first.first == .reportMurder(Self.far))
        #expect(!second.contains(.reportMurder(Self.far)))
        #expect(coordinator.deathState(of: Self.far)?.isDead == true)
        #expect(coordinator.deathState(of: Self.near) == nil)
        let runtime = try #require(coordinator.runtime)
        #expect(runtime.deathEventsQueued == 2)
        #expect(runtime.fallbackDeathCount == 1)
    }

    @Test
    func theClosestHitBodyNamesItsNodeAndTheParents() {
        let point = SIMD3<Float>(0, 0, 100)
        let plain = Self.session()
        #expect(plain.coordinator.closestHitNodes(of: Self.near, to: point).isEmpty)
        let session = Self.session()
        session.loader.parts = [nil, nil, 3]
        #expect(
            session.coordinator.closestHitNodes(of: Self.near, to: point)
                == ["Bone2", "Bone1", "Bone0"]
        )
    }

    /// An essential actor kneels once, does not die, and stands after `fEssentialDeathTime`.
    @Test
    func anEssentialActorBleedsOutAndRecovers() {
        let session = Self.session()
        let coordinator = session.coordinator
        session.world.zeroHealth = [Self.far]
        session.world.essentials = [Self.far]
        let controls = RagdollGraphControls()
        let entered = coordinator.advance(events: [], controls: controls, delta: 1)
        #expect(entered == [.enterBleedout(Self.far)])
        #expect(coordinator.isDownedEssential(Self.far))
        #expect(!coordinator.isDownedEssential(Self.near))
        #expect(coordinator.advance(events: [], controls: controls, delta: 1).isEmpty)
        #expect(coordinator.deathState(of: Self.far) == nil)
        session.world.zeroHealth = []
        let recovered = coordinator.advance(events: [], controls: controls, delta: 19)
        #expect(recovered == [.leaveBleedout(Self.far)])
        #expect(!coordinator.bleedout.contains(Self.far))
    }

    /// `SetNoBleedoutRecovery(true)` keeps the actor down past the timer and full health.
    @Test
    func aHeldActorKeepsKneeling() {
        var tracker = BleedoutTracker()
        let entered = tracker.enter(Self.far)
        #expect(entered)
        let held = tracker.advance(by: 60, settings: .vanilla) { _ in true }
        #expect(held.isEmpty)
        let released = tracker.advance(by: 0, settings: .vanilla)
        #expect(released == [Self.far])
    }

    /// The class ratio, not zero health, starts a bleedout (CK "Class").
    @Test
    func anEssentialActorKneelsAtItsBleedoutShare() {
        let session = Self.session()
        session.world.essentials = [Self.far]
        session.world.healthFractions = [Self.far: 0.5]
        let controls = RagdollGraphControls()
        #expect(session.coordinator.advance(events: [], controls: controls, delta: 1).isEmpty)
        session.world.healthFractions = [Self.far: 0.1]
        let entered = session.coordinator.advance(events: [], controls: controls, delta: 1)
        #expect(entered == [.enterBleedout(Self.far)])
    }

    @Test
    func theBlendFallsBackToTheVanillaDuration() throws {
        let session = Self.session()
        let coordinator = session.coordinator
        _ = coordinator.advance(
            events: [], controls: RagdollGraphControls(blendDuration: 0.25), delta: 0
        )
        #expect(try #require(coordinator.runtime).blendDuration == 0.25)
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 0)
        #expect(
            try #require(coordinator.runtime).blendDuration
                == HKBRigidBodyRagdollControlsModifier.vanillaBlendDuration
        )
    }

    @Test
    func theContactListenerAndMotorFollowTheGraph() throws {
        let session = Self.session()
        let coordinator = session.coordinator
        _ = coordinator.advance(
            events: [], controls: RagdollGraphControls(contactEvent: "RagdollHit"), delta: 0
        )
        let runtime = try #require(coordinator.runtime)
        #expect(runtime.contactEvent == "RagdollHit")
        #expect(runtime.motor == nil)
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 0)
        #expect(runtime.contactEvent == nil)
    }

    @Test
    func oneSkeletonAndScaleIsDecodedOnce() {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        let loader = session.loader
        #expect(coordinator.ragdollActor(for: Self.near) != nil)
        #expect(coordinator.ragdollActor(for: Self.far) != nil)
        #expect(loader.calls == 1)
        world.scale = 2
        #expect(coordinator.ragdollActor(for: Self.near) != nil)
        #expect(loader.calls == 2)
    }

    @Test
    func anUnresolvableSkeletonIsNotDecodedAgain() {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        let loader = session.loader
        loader.resolves = false
        #expect(coordinator.ragdollActor(for: Self.near) == nil)
        #expect(coordinator.ragdollActor(for: Self.near) == nil)
        #expect(loader.calls == 1)
        world.skeletonMeshPath = ""
        #expect(coordinator.ragdollActor(for: Self.near) == nil)
        #expect(loader.calls == 1)
    }

    @Test
    func onlyThePlayerGraphTakesRagdollEvents() {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        world.declaredPlayerEvents = ["Death"]
        #expect(coordinator.raiseRagdollEvent("Death", on: .player))
        #expect(!coordinator.raiseRagdollEvent("Death", on: Self.near))
    }

    @Test
    func aTriggeredRagdollPublishesItsPoseAndClearDropsIt() {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        #expect(!coordinator.triggerRagdoll())
        world.selectedRagdollActor = Self.near
        #expect(coordinator.triggerRagdoll())
        let reference = FakeRagdollSessionWorld.reference(of: Self.near).rawValue
        guard case let .publishPoses(poses)? = coordinator.publishPoses().first else {
            Issue.record("no poses published")
            return
        }
        #expect(poses.keys.sorted() == [reference])
        #expect(coordinator.ragdollStatsSnapshot.ragdollCount == 1)
        #expect(coordinator.clearRagdolls() == [.publishPoses([:])])
        #expect(coordinator.publishPoses().isEmpty)
        #expect(coordinator.ragdollStatsSnapshot.ragdollCount == 0)
        #expect(coordinator.deathState(of: Self.near)?.isDead == true)
    }

    /// A corpse whose cell unloads stops stepping; its death stays recorded.
    @Test
    func aRagdollInACellThatUnloadsStopsStepping() throws {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        world.selectedRagdollActor = Self.near
        #expect(coordinator.triggerRagdoll())
        let runtime = try #require(coordinator.runtime)
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
        #expect(runtime.world.isRagdolling(Self.near))

        world.residentRagdollCells = []
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)

        #expect(!runtime.world.isRagdolling(Self.near))
        #expect(coordinator.ragdollStatsSnapshot.ragdollCount == 0)
        #expect(coordinator.deathState(of: Self.near)?.isDead == true)
    }

    @Test
    func thePanelSwitchesReachTheRuntime() throws {
        let session = Self.session()
        let coordinator = session.coordinator
        coordinator.setRagdollFrozen(true)
        coordinator.setRagdollSelfCollision(false)
        let runtime = try #require(coordinator.runtime)
        #expect(runtime.isFrozen)
        #expect(!runtime.isSelfCollisionEnabled)
    }

    @Test
    func theNearestCorpseIsSearchedAndMarkedLooted() {
        let session = Self.session()
        let coordinator = session.coordinator
        let world = session.world
        #expect(!coordinator.searchNearestCorpse())
        world.selectedRagdollActor = Self.far
        coordinator.triggerRagdoll()
        world.selectedRagdollActor = Self.near
        coordinator.triggerRagdoll()
        #expect(coordinator.searchNearestCorpse())
        #expect(world.searchedCorpses == [Self.near])
        #expect(coordinator.deathState(of: Self.near)?.wasLooted == true)
        #expect(coordinator.deathState(of: Self.far)?.wasLooted == false)
    }

    @Test
    func aRefusedSearchLeavesTheCorpseUnlooted() {
        let session = Self.session(residents: [Self.near])
        let coordinator = session.coordinator
        let world = session.world
        world.selectedRagdollActor = Self.near
        coordinator.triggerRagdoll()
        world.acceptsCorpseSearch = false
        #expect(!coordinator.searchNearestCorpse())
        #expect(coordinator.deathState(of: Self.near)?.wasLooted == false)
        world.playerFeetPosition = nil
        world.acceptsCorpseSearch = true
        #expect(!coordinator.searchNearestCorpse())
    }
}

extension RagdollCoordinatorTests {
    @Test
    func aSearchPassesOverAnActorWithAnAshPile() {
        let session = Self.session()
        let coordinator = session.coordinator
        for key in [Self.far, Self.near] {
            session.world.selectedRagdollActor = key
            coordinator.triggerRagdoll()
        }
        session.world.ashPiles = [Self.near]
        #expect(coordinator.searchNearestCorpse())
        #expect(session.world.searchedCorpses == [Self.far])
        session.world.ashPiles = [Self.near, Self.far]
        #expect(!coordinator.searchNearestCorpse())
    }
}
