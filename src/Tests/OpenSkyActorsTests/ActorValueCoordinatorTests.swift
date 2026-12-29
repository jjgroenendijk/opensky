// The actor-value shell over a fake world: casting and combat slow regeneration, and the
// control controls act on the selected target and report what they did.

@testable import OpenSkyActors
import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
final class FakeActorValueWorld: ActorValueWorld {
    var residents: [ActorValueHolder] = []
    var nearest: ActorValueHolder?
    var casting: Set<ReferenceKey> = []
    var fighting: Set<ReferenceKey> = []
    var sprintLoad: Float?
    var unkillable: Set<ReferenceKey> = []
    var kneeling: Set<ReferenceKey> = []
    private(set) var sprintAllowed = true
    var horse: ActorValueHolder?
    var horseSprinting = false
    private(set) var horseSprintAllowed = true

    func regeneratingHolders() -> [ActorValueHolder] {
        [.player] + residents
    }

    func nearestActorValueHolder() -> ActorValueHolder? {
        nearest
    }

    func isCasting(_ key: ReferenceKey) -> Bool {
        casting.contains(key)
    }

    func isInCombat(_ key: ReferenceKey) -> Bool {
        fighting.contains(key)
    }

    func isUnkillable(_ key: ReferenceKey) -> Bool {
        unkillable.contains(key)
    }

    func isBleedingOut(_ key: ReferenceKey) -> Bool {
        kneeling.contains(key)
    }

    func playerSprintLoad() -> Float? {
        sprintLoad
    }

    func setPlayerSprintAllowed(_ allowed: Bool) {
        sprintAllowed = allowed
    }

    func riddenHorse() -> ActorValueHolder? {
        horse
    }

    func isRiddenHorseSprinting() -> Bool {
        horseSprinting
    }

    func setRiddenHorseSprintAllowed(_ allowed: Bool) {
        horseSprintAllowed = allowed
    }
}

@MainActor
struct ActorValueCoordinatorTests {
    private static let health: Int32 = 24
    private let actor = ActorValueHolder(
        key: .plugin(name: "skyrim.esm", objectID: 0x0001_3BAC),
        subject: .actor(base: FormID(0x0001_3BAC))
    )

    private func coordinator(world: FakeActorValueWorld) -> ActorValueCoordinator {
        ActorValueCoordinator(
            store: WorldStateStore(),
            world: world,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(health: 100, magicka: 80, stamina: 60),
                    regenPercentPerSecond: ActorValues(health: 50, magicka: 50, stamina: 0)
                )
            )
        )
    }

    @Test func withoutGameDataThePanelIsUnavailable() {
        let coordinator = ActorValueCoordinator(
            store: WorldStateStore(), world: nil, baselines: nil
        )

        #expect(coordinator.snapshot == .unavailable)
        #expect(coordinator
            .damageSelected(by: 10).text == "Actor values unavailable: no game data loaded.")
    }

    @Test func aCasterRegeneratesHealthButNotMagicka() throws {
        let world = FakeActorValueWorld()
        world.residents = [actor]
        world.casting = [actor.key]
        let coordinator = coordinator(world: world)
        let runtime = try #require(coordinator.runtime)
        runtime.damage(.health, by: 50, on: actor)
        runtime.damage(.magicka, by: 50, on: actor)

        for _ in 0 ..< 10 {
            coordinator.advance(delta: 0.1)
        }

        #expect(runtime.current(of: actor).health > 50)
        #expect(runtime.current(of: actor).magicka == 30)
    }

    @Test func combatSlowsTheFighterOnly() throws {
        let world = FakeActorValueWorld()
        world.residents = [actor]
        world.fighting = [actor.key]
        let coordinator = coordinator(world: world)
        let runtime = try #require(coordinator.runtime)
        runtime.damage(.magicka, by: 50, on: actor)
        runtime.damage(.magicka, by: 50, on: .player)

        for _ in 0 ..< 10 {
            coordinator.advance(delta: 0.1)
        }

        #expect(runtime.current(of: actor).magicka < runtime.current(of: .player).magicka)
    }

    /// Leaving combat clears the player's health pause and gives an NPC one of 0.5 s.
    @Test func theEndOfAFightMovesTheHealthPauses() throws {
        let world = FakeActorValueWorld()
        world.residents = [actor]
        world.fighting = [actor.key, .player]
        let coordinator = coordinator(world: world)
        let runtime = try #require(coordinator.runtime)
        coordinator.advance(delta: 0.02)
        runtime.damage(.health, by: 10, on: .player)
        world.fighting = []
        coordinator.advance(delta: 0.001)
        #expect(runtime.regenerationPause(.health, of: .player) == 0)
        #expect(runtime.regenerationPause(.health, of: actor) == 0.5)
    }

    /// 0.1 of 100 health, and 5 points a second for an essential NPC.
    @Test func aKneelingEssentialRefills() {
        let world = FakeActorValueWorld()
        world.unkillable = [actor.key]
        #expect(coordinator(world: world).bleedoutRefill(share: 0.1, seconds: 2, on: actor) == 20)
        #expect(ActorValueCoordinator(store: WorldStateStore(), world: nil, baselines: nil)
            .bleedoutRefill(share: 0.1, seconds: 2, on: actor) == 0)
    }

    /// 7 a second at 10 worn weight is 8.4 a second, so 60 stamina lasts about 7 s.
    @Test func sprintingDrainsStaminaUntilTheSprintStops() throws {
        let world = FakeActorValueWorld()
        world.sprintLoad = 10
        let coordinator = coordinator(world: world)
        let runtime = try #require(coordinator.runtime)

        coordinator.advance(delta: 1)
        #expect(abs(runtime.current(of: .player).stamina - 51.6) < 1e-3)
        #expect(world.sprintAllowed)
        for _ in 0 ..< 7 {
            coordinator.advance(delta: 1)
        }
        #expect(runtime.current(of: .player).stamina == 0)
        #expect(!world.sprintAllowed)
    }

    /// The horse pays 7 a second from its own stamina, more than it regenerates, so
    /// the sprint ends. The player's stamina stays full.
    @Test func aRiddenHorseSprintsOnItsOwnStaminaAndRestsToSprintAgain() throws {
        let world = FakeActorValueWorld()
        world.horse = actor
        world.residents = [actor]
        world.horseSprinting = true
        let coordinator = ActorValueCoordinator(
            store: WorldStateStore(),
            world: world,
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(health: 100, magicka: 80, stamina: 60),
                    regenPercentPerSecond: ActorValues(health: 0, magicka: 0, stamina: 5)
                )
            )
        )
        let runtime = try #require(coordinator.runtime)

        coordinator.advance(delta: 0.25)
        #expect(runtime.current(of: actor).stamina < 60)
        #expect(runtime.current(of: .player).stamina == 60)
        var seconds: Float = 0.25
        while world.horseSprintAllowed, seconds < 60 {
            coordinator.advance(delta: 0.25)
            seconds += 0.25
        }
        #expect(!world.horseSprintAllowed)
        #expect(seconds > 8 && seconds < 60)

        world.horseSprinting = false
        for _ in 0 ..< 8 {
            coordinator.advance(delta: 0.25)
        }
        #expect(runtime.current(of: actor).stamina > 0)
        #expect(world.horseSprintAllowed)
    }

    @Test func damageReportsTheSelectedValueAfterwards() {
        let coordinator = coordinator(world: FakeActorValueWorld())
        coordinator.selection = Self.health

        let text = coordinator.damageSelected(by: 30).text

        #expect(text == "Damaged Player Health: now 70.0.")
        #expect(coordinator.lastAction.text == text)
        #expect(coordinator.snapshot.runtimeActorCount == 1)
    }

    @Test func anIndexThatIsNoActorValueIsNamed() {
        let coordinator = coordinator(world: FakeActorValueWorld())
        coordinator.selection = 9999

        #expect(coordinator.setSelectedValue(to: 5).text.hasSuffix("is not an actor value."))
    }

    @Test func theNearestTargetNeedsAResidentActor() {
        let world = FakeActorValueWorld()
        let coordinator = coordinator(world: world)
        coordinator.target = .nearestActor

        #expect(coordinator.restoreSelectedFully().text == "No resident actor to act on.")

        world.nearest = actor
        #expect(coordinator.snapshot.nearestActor?.name == actor.readoutName)
        #expect(coordinator.restoreSelectedFully().text
            .hasPrefix("Refilled \(actor.key.description)"))
    }

    @Test func resetDropsTheStoredValuesOnce() {
        let coordinator = coordinator(world: FakeActorValueWorld())
        coordinator.damageSelected(by: 10)

        #expect(coordinator.resetSelected().text == "Reset Player to derived values.")
        #expect(coordinator.resetSelected().text == "Player already reads from records.")
    }

    /// Stamina does not regenerate here, so an attack that takes more than is left pauses it
    /// for the longest time.
    @Test func aHitFrameIsPaidFromStamina() throws {
        let coordinator = coordinator(world: FakeActorValueWorld())
        let runtime = try #require(coordinator.runtime)
        coordinator.payAttackStamina(20, on: actor)
        #expect(runtime.current(of: actor).stamina == 40)
        coordinator.payAttackStamina(50, on: actor)
        #expect(runtime.current(of: actor).stamina == 0)
        #expect(runtime.regenerationPause(.stamina, of: actor) == RegenerationDelays.longest)
    }

    /// 50% of 80 magicka a second.
    @Test func theGainOfAValueIsReadPerSecond() {
        let world = FakeActorValueWorld()
        #expect(coordinator(world: world).gainPerSecond(.magicka, of: actor) == 40)
        #expect(ActorValueCoordinator(store: WorldStateStore(), world: nil, baselines: nil)
            .gainPerSecond(.magicka, of: actor) == 0)
    }
}
