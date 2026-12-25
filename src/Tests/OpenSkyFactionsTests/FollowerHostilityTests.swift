// Teammates and commanded actors: whom they attack, and who attacks them.

import OpenSkyActorsInterface
@testable import OpenSkyFactions
import OpenSkyFactionsFixtures
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct FollowerHostilityTests {
    private typealias Fixture = HostilityFixture

    /// Makes everybody an enemy, so an actor that no follower rule holds back attacks.
    private struct EverybodyIsAnEnemy: CrimeHostilitySource, Equatable {
        func crimeReaction(
            of _: ActorSocialProfile, toward _: ActorSocialProfile
        ) -> ActorReaction? {
            .enemy
        }
    }

    private static let follower = Fixture.key(Fixture.Actors.townsfolk)
    private static let bandit = Fixture.key(Fixture.Actors.bandit)
    private static let bystander = Fixture.key(Fixture.Actors.cityGuard)

    private static func judge(
        _ observer: ReferenceKey, toward target: ReferenceKey,
        leaders: [ReferenceKey: ReferenceKey], fights: [ReferenceKey: Set<ReferenceKey>] = [:]
    ) -> FollowerHostility {
        FollowerHostility.judge(
            observer, toward: target, leader: { leaders[$0] }, fights: { fights[$0] ?? [] }
        )
    }

    private static func coordinator(_ world: FakeFactionWorld) throws -> FactionCoordinator {
        world.residents = [follower, bandit, bystander]
        let file = try Fixture.file()
        return FactionCoordinator(
            store: WorldStateStore(), world: world,
            data: FactionSessionData(
                factions: FactionStore(plugins: [(Fixture.pluginName, file)]),
                relationships: RelationshipStore(plugins: [(Fixture.pluginName, file)]),
                baselines: nil, pluginName: Fixture.pluginName
            )
        )
    }

    private static func recruit(_ key: ReferenceKey, in coordinator: FactionCoordinator) {
        coordinator.store.set(
            ScriptedReferenceState(flags: [ScriptedStateName.playerTeammate: true]), for: key
        )
    }

    @Test func aFollowerAttacksWhoFightsItOrItsLeader() {
        let leaders = [Self.follower: Self.bystander]
        for (foe, isHostile) in [
            (Self.bystander, true), (Self.follower, true), (ReferenceKey.player, false)
        ] {
            let judged = Self.judge(
                Self.follower, toward: Self.bandit, leaders: leaders,
                fights: [Self.bandit: [foe, Fixture.key(0x7FF)]]
            )
            #expect(judged == .settled(isHostile: isHostile), "it fights \(foe)")
        }
        #expect(Self.judge(Self.follower, toward: Self.bandit, leaders: leaders)
            == .settled(isHostile: false))
        #expect(Self.judge(Self.follower, toward: .player, leaders: leaders)
            == .answerAbout(.player))
    }

    @Test func aFollowerIsJudgedAsItsLeader() {
        #expect(Self.judge(Self.bandit, toward: Self.follower, leaders: [:])
            == .answerAbout(Self.follower))
        #expect(Self.judge(Self.bandit, toward: Self.follower, leaders: [Self.follower: .player])
            == .answerAbout(.player))
        // The leader's own leader counts.
        #expect(Self.judge(
            Self.bandit, toward: Self.follower,
            leaders: [Self.follower: Self.bystander, Self.bystander: .player]
        ) == .answerAbout(.player))
        #expect(
            Self.judge(.player, toward: Self.follower, leaders: [Self.follower: .player])
                == .settled(isHostile: false),
            "the leader itself"
        )
        #expect(
            Self.judge(Self.bandit, toward: Self.bandit, leaders: [:])
                == .settled(isHostile: false),
            "its own target"
        )
    }

    @Test func twoActorsThatCommandEachOtherEndTheWalk() {
        let judged = Self.judge(
            Self.bandit, toward: Self.follower,
            leaders: [Self.follower: Self.bystander, Self.bystander: Self.follower]
        )
        #expect(judged == .answerAbout(Self.follower))
    }

    @Test func aTeammateLeavesABystanderAlone() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.setCrimeHostility(EverybodyIsAnEnemy())
        #expect(coordinator.isHostile(Self.follower, toward: Self.bystander))

        Self.recruit(Self.follower, in: coordinator)
        #expect(!coordinator.isHostile(Self.follower, toward: Self.bystander))
        world.combatTargets = [Self.bystander: [Self.bandit, .player]]
        #expect(coordinator.isHostile(Self.follower, toward: Self.bystander))
        let conditions = coordinator.conditionResolution()
        #expect(conditions.isHostile(Self.follower, toward: Self.bystander) == true)

        world.children = [Self.bystander]
        #expect(!coordinator.isHostile(Self.follower, toward: Self.bystander))
    }

    @Test func whoIsHostileToThePlayerIsHostileToTheTeammate() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.coordinator(world)
        Self.recruit(Self.follower, in: coordinator)
        #expect(!coordinator.isHostile(Self.bandit, toward: Self.follower))
        coordinator.setHostility(.hostile, on: Self.bandit)
        #expect(coordinator.isHostile(Self.bandit, toward: Self.follower))
        #expect(coordinator.conditionResolution().isHostile(Self.bandit, toward: Self.follower)
            == true)
    }

    @Test func aCommandedActorIsJudgedAsItsCommander() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.setCrimeHostility(EverybodyIsAnEnemy())
        world.commanders = [Self.follower: Self.bystander]
        #expect(coordinator.isHostile(Self.bandit, toward: Self.follower))
        #expect(!coordinator.isHostile(Self.bystander, toward: Self.follower))
        #expect(!coordinator.isHostile(Self.follower, toward: Self.bandit))
        // Its commander is gone, so the usual rules hold for it.
        world.residents = [Self.follower, Self.bandit]
        #expect(coordinator.isHostile(Self.bandit, toward: Self.follower))
        #expect(coordinator.isHostile(Self.follower, toward: Self.bandit))
    }

    /// The mage is hostile to the player, but its summon only when the player fights one of them.
    @Test func aSummonOfAnEnemyIsHostileOnceThePlayerFightsItsSide() throws {
        for target in [Self.bandit, Self.follower] {
            let world = FakeFactionWorld()
            let coordinator = try Self.coordinator(world)
            coordinator.setHostility(.hostile, on: Self.bandit)
            coordinator.setHostility(.neutral, on: Self.follower)
            world.commanders = [Self.follower: Self.bandit]
            world.combatTargets = [Self.bandit: [.player]]
            #expect(coordinator.hostility(of: Self.follower) == .neutral)
            #expect(coordinator.conditionResolution().isHostile(Self.follower, toward: .player)
                == false)

            world.combatTargets[.player] = [target]
            #expect(coordinator.hostility(of: Self.follower) == .hostile)
            #expect(coordinator.conditionResolution().isHostile(Self.follower, toward: .player)
                == true)
        }
    }

    /// Frenzied attacks everybody, but a follower's own Aggression does not count.
    @Test func aFrenziedTeammateIsNotHostileToABystander() throws {
        var teammate = Fixture.profile(
            actor: Fixture.Actors.townsfolk, aggression: .frenzied
        )
        let others = [
            Self.bystander: Fixture.profile(actor: Fixture.Actors.cityGuard),
            .player: Fixture.player()
        ]
        func isHostile() throws -> Bool? {
            try FactionConditionResolution(
                factions: Fixture.factionStore(), sourcePlugin: Fixture.pluginName,
                derivation: Fixture.derivation(),
                profiles: others.merging([Self.follower: teammate]) { _, new in new }
            ).isHostile(Self.follower, toward: Self.bystander)
        }
        #expect(try isHostile() == true)
        teammate.leader = .player
        #expect(try isHostile() == false)
    }
}
