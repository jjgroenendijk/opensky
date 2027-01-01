// The marks that scripts and orders leave on actors and factions, as the conditions read them.

@testable import OpenSkyFactions
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct FactionMarksTests {
    private typealias Fixture = HostilityFixture
    private static let bandit = Fixture.key(Fixture.Actors.bandit)

    private let world = FakeFactionWorld()
    private let store = WorldStateStore()
    private let coordinator: FactionCoordinator

    init() throws {
        world.residents = [Self.bandit]
        let file = try Fixture.file()
        coordinator = FactionCoordinator(store: store, world: world, data: FactionSessionData(
            factions: FactionStore(plugins: [(Fixture.pluginName, file)]),
            relationships: RelationshipStore(plugins: [(Fixture.pluginName, file)]),
            baselines: nil, pluginName: Fixture.pluginName
        ))
    }

    private func set(_ state: ScriptedReferenceState, on key: ReferenceKey) {
        store.set(state, for: key, in: nil)
    }

    @Test func aBribeLastsThroughTheNextDay() {
        world.gameClock = GameClock(year: 201, month: 8, day: 17, hour: 13)
        var state = ScriptedReferenceState()
        state.setDeal(.bribed, on: world.gameClock)
        set(state, on: Self.bandit)
        #expect(coordinator.hasDealWithPlayer(Self.bandit))
        world.gameClock = GameClock(year: 201, month: 8, day: 18, hour: 23)
        #expect(coordinator.hasDealWithPlayer(Self.bandit))
        #expect(coordinator.conditionResolution().profile(of: Self.bandit)?.hasDealWithPlayer
            == true)
        world.gameClock = GameClock(year: 201, month: 8, day: 19, hour: 0)
        #expect(!coordinator.hasDealWithPlayer(Self.bandit))
    }

    @Test func aFactionThatExpelledThePlayerIsListed() {
        let faction = Fixture.key(Fixture.Factions.guards)
        coordinator.join(faction, actor: .player, rank: 1)
        #expect(coordinator.conditionResolution().playerExpelledFrom.isEmpty)
        set(ScriptedReferenceState(flags: [ScriptedStateName.playerExpelled: true]), on: faction)
        #expect(coordinator.conditionResolution().playerExpelledFrom == [faction])
    }

    /// An order from the player and the package switch a warning off.
    @Test func anOrderAndThePackageSwitchTheAggroRadiusOff() {
        #expect(coordinator.aggroRadiusIsOn(of: Self.bandit))
        #expect(!coordinator.warnsStrangers(Self.bandit), "the record has no aggro radius")
        world.quietPackages = [Self.bandit]
        #expect(!coordinator.aggroRadiusIsOn(of: Self.bandit))
        world.quietPackages = []
        set(ScriptedReferenceState(flags: [ScriptedStateName.doingFavor: true]), on: Self.bandit)
        #expect(!coordinator.aggroRadiusIsOn(of: Self.bandit))
    }
}
