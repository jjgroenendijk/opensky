// Plain bleedout, the essential down state, and how each ends
// (docs/skyrim/physics/bleedout.md).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import OpenSkyWorldState
import Testing

@MainActor
@Suite("Bleedout")
struct BleedoutTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x900)

    private let world = FakeRagdollSessionWorld()
    private let coordinator: RagdollCoordinator

    init() {
        world.ragdollResidents = [RagdollResident(key: Self.actor, position: .zero)]
        coordinator = RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private func setHealth(_ current: Float, maximum: Float = 300) {
        world.bleedoutHealths[Self.actor] = BleedoutHealth(
            current: current, permanentMaximum: maximum, thresholdShare: 0.1
        )
    }

    private var health: Float {
        world.bleedoutHealths[Self.actor]?.current ?? 0
    }

    private func step(_ delta: Float = 0) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: delta)
    }

    private func strike() {
        coordinator.noteHit(
            CombatHitRecord(damage: 1, kind: .melee, attacker: .player, origin: nil),
            on: Self.actor
        )
    }

    @Test func anEssentialActorFightsOnAtTwentyAndGoesDownAtZero() {
        world.essentials = [Self.actor]
        setHealth(20)
        strike()
        #expect(step().isEmpty)
        setHealth(-50)
        #expect(step() == [.enterBleedout(Self.actor, isPlain: false)])
        #expect(health == -30, "never below -30 while down")
        #expect(coordinator.isDownedEssential(Self.actor))
        #expect(coordinator.isBleedingOut(Self.actor))
        #expect(step(60).isEmpty, "no timer without a fight with the player")
        #expect(coordinator.deathState(of: Self.actor) == nil)
    }

    @Test func anEssentialActorStandsAtOneWithTheHealthItHas() {
        world.essentials = [Self.actor]
        world.refillPerSecond = 2
        setHealth(-9)
        _ = step()
        #expect(step(4.5).isEmpty)
        #expect(step(0.5) == [.leaveBleedout(Self.actor, fillsHealth: false)])
        #expect(health == 1)
        #expect(!coordinator.isBleedingOut(Self.actor))
    }

    @Test func aFoeOfThePlayerStandsWhenItsTimerEnds() {
        world.essentials = [Self.actor]
        world.playersFoes = [Self.actor]
        setHealth(0)
        _ = step()
        #expect(step(19).isEmpty)
        #expect(step(1) == [.leaveBleedout(Self.actor, fillsHealth: true)])
    }

    @Test func aHeldActorGetsNoHealthAndStaysDown() {
        world.essentials = [Self.actor]
        world.playersFoes = [Self.actor]
        world.heldInBleedout = [Self.actor]
        world.refillPerSecond = 2
        setHealth(-9)
        _ = step()
        #expect(step(60).isEmpty)
        #expect(health == -9)
        world.heldInBleedout = []
        #expect(
            step(5) == [.leaveBleedout(Self.actor, fillsHealth: true)],
            "healed before its timer, which did not run while held"
        )
    }

    @Test func aHelplessEssentialActorIsSpared() {
        world.essentials = [Self.actor]
        world.helpless = [Self.actor]
        setHealth(0)
        #expect(step() == [.spareHealth(Self.actor)])
        #expect(!coordinator.isBleedingOut(Self.actor))
    }

    @Test func aHitThatLeavesFiveOfAHundredStartsAPlainBleedout() {
        setHealth(5, maximum: 100)
        #expect(step().isEmpty, "only a hit starts it")
        strike()
        #expect(step() == [.enterBleedout(Self.actor, isPlain: true)])
        #expect(coordinator.isBleedingOut(Self.actor))
        #expect(!coordinator.isDownedEssential(Self.actor))
        #expect(step(7).isEmpty)
        #expect(step(0.5) == [.leaveBleedout(Self.actor, fillsHealth: false)])
    }

    @Test func aPlainBleedoutNeedsTwoThirdsOfTheThreshold() {
        setHealth(7, maximum: 100)
        strike()
        #expect(step().isEmpty)
        world.onFurniture = [Self.actor]
        setHealth(5, maximum: 100)
        strike()
        #expect(step().isEmpty, "never on furniture")
    }

    @Test func healingToTheThresholdEndsAPlainBleedout() {
        setHealth(5, maximum: 100)
        strike()
        _ = step()
        setHealth(10, maximum: 100)
        #expect(step(0.1) == [.leaveBleedout(Self.actor, fillsHealth: false)])
    }

    @Test func aHitToZeroKillsAnActorInPlainBleedout() {
        setHealth(5, maximum: 100)
        strike()
        _ = step()
        setHealth(0, maximum: 100)
        #expect(step(0.1).contains(.actorDied(Self.actor)))
        #expect(!coordinator.isBleedingOut(Self.actor))
    }

    @Test func aProtectedActorGoesDownOutOfAPlainBleedout() {
        setHealth(5, maximum: 100)
        strike()
        _ = step()
        world.essentials = [Self.actor]
        setHealth(0, maximum: 100)
        #expect(step(0.1) == [.goDown(Self.actor)], "no second clip or script event")
        #expect(coordinator.isDownedEssential(Self.actor))
    }

    @Test func anUnloadedActorStandsUp() {
        world.essentials = [Self.actor]
        setHealth(0)
        _ = step()
        world.ragdollResidents = []
        #expect(step(0.1) == [.leaveBleedout(Self.actor, fillsHealth: true)])
    }

    @Test func anUnloadedActorInPlainBleedoutKeepsItsHealth() {
        setHealth(5, maximum: 100)
        strike()
        _ = step()
        world.ragdollResidents = []
        #expect(step(0.1) == [.leaveBleedout(Self.actor, fillsHealth: false)])
    }

    /// A script's hold stops the time of a plain bleedout too, and healing does not end it.
    @Test func aHeldPlainBleedoutEndsOnlyWhenTheScriptLetsGo() {
        setHealth(5, maximum: 100)
        strike()
        _ = step()
        world.heldInBleedout = [Self.actor]
        #expect(step(60).isEmpty)
        setHealth(50, maximum: 100)
        #expect(step(1).isEmpty)
        world.heldInBleedout = []
        #expect(step(0.1) == [.leaveBleedout(Self.actor, fillsHealth: false)])
    }
}
