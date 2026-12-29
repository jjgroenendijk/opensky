// The faction shell over a fake world: hostility falls back to the stored
// override without game data, membership writes seed first, and the
// condition seam covers the player and every resident actor. The derivation
// is tested in `HostilityDerivationTests`.

@testable import OpenSkyActorsInterface
@testable import OpenSkyFactions
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct FactionCoordinatorTests {
    private typealias Fixture = HostilityFixture

    private static let bandit = Fixture.key(Fixture.Actors.bandit)

    private static func wired(_ world: FakeFactionWorld) throws -> FactionCoordinator {
        let file = try Fixture.file()
        return FactionCoordinator(
            store: WorldStateStore(),
            world: world,
            data: FactionSessionData(
                factions: FactionStore(plugins: [(Fixture.pluginName, file)]),
                relationships: RelationshipStore(plugins: [(Fixture.pluginName, file)]),
                baselines: nil,
                pluginName: Fixture.pluginName
            )
        )
    }

    @Test func withoutGameDataHostilityIsTheStoredOverride() {
        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let coordinator = FactionCoordinator(store: WorldStateStore(), world: world, data: nil)

        #expect(coordinator.hostility(of: Self.bandit) == .neutral)
        #expect(coordinator.setHostility(.hostile, on: Self.bandit))
        #expect(coordinator.hostility(of: Self.bandit) == .hostile)
        #expect(coordinator.derivedHostilityDecision(of: Self.bandit) == nil)
        #expect(!coordinator.conditionResolution().isAvailable)
    }

    @Test func theDerivationAnswersOnceWired() throws {
        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let coordinator = try Self.wired(world)
        coordinator.setHostility(.hostile, on: Self.bandit)

        let decision = try #require(coordinator.derivedHostilityDecision(of: Self.bandit))
        #expect(decision.hostility == .hostile)
        #expect(decision.source == .runtimeOverride)
        #expect(coordinator.derivedHostilityDecision(of: .player) == nil)
    }

    @Test func strangersHaveNoAssociationWord() throws {
        let world = FakeFactionWorld()
        let actor = FormID(Fixture.Actors.bandit)
        let wired = try Self.wired(world)
        #expect(wired.associationWord(of: actor, to: FormID(7), female: false) == nil)
        let empty = FactionCoordinator(store: WorldStateStore(), world: world, data: nil)
        #expect(empty.associationWord(of: actor, to: FormID(7), female: false) == nil)
    }

    @Test func joinAndLeaveNeedAResidentActor() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.wired(world)
        let faction = Fixture.key(Fixture.Factions.bandit)
        #expect(!coordinator.join(faction, actor: Self.bandit, rank: 2))

        world.residents = [Self.bandit]
        #expect(coordinator.join(faction, actor: Self.bandit, rank: 2))
        #expect(coordinator.memberships(of: Self.bandit)?.rank(in: faction) == 2)
        #expect(coordinator.leave(faction, actor: Self.bandit))
        #expect(coordinator.memberships(of: Self.bandit)?.isMember(of: faction) == false)
    }

    @Test func theConditionSeamProfilesThePlayerAndEveryResident() throws {
        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let resolution = try Self.wired(world).conditionResolution()
        #expect(resolution.profile(of: .player) != nil)
        #expect(resolution.profile(of: Self.bandit)?.key == Self.bandit)
    }

    @Test func aSocialDecisionNeedsBothActorsResident() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.wired(world)
        #expect(coordinator.socialDecision(of: Self.bandit, toward: .player) == nil)

        world.residents = [Self.bandit]
        let decision = try #require(coordinator.socialDecision(of: Self.bandit, toward: .player))
        #expect(!decision.isHostile)
        #expect(decision.factionReaction == .neutral)
        #expect(!coordinator.isHostile(Self.bandit, toward: .player))
    }

    /// A crime source that cannot compare itself, so each one clears the kept pairs.
    private final class LoudCrime: CrimeHostilitySource {
        let answer: ActorReaction

        init(_ answer: ActorReaction) {
            self.answer = answer
        }

        func crimeReaction(
            of _: ActorSocialProfile,
            toward _: ActorSocialProfile
        ) -> ActorReaction? {
            answer
        }
    }

    private struct FixedCrime: CrimeHostilitySource, Equatable {
        let answer: ActorReaction

        func crimeReaction(
            of _: ActorSocialProfile,
            toward _: ActorSocialProfile
        ) -> ActorReaction? {
            answer
        }
    }

    private static func follower(
        _ bond: FollowerBond, _ aggression: ActorAggression, _ decision: HostilityDecision
    ) -> HostilityDecision {
        decision.ofFollower(bond, aggression: aggression, isPlayersTarget: false)
    }

    /// Whom the player leads is hostile to it only when it is angry, or for a teammate when
    /// a crime makes it attack.
    @Test func aFollowerOfThePlayerIsHostileOnlyWhenItIsAngry() throws {
        let crime = HostilityDecision(hostility: .hostile, reaction: .enemy, source: .crime)
        #expect(Self.follower(.teammate, .aggressive, crime).isHostile)
        #expect(!Self.follower(.teammate, .unaggressive, crime).isHostile)
        #expect(!Self.follower(.commanded, .aggressive, crime).isHostile)
        let faction = HostilityDecision(hostility: .hostile, reaction: .enemy, source: .faction)
        #expect(!Self.follower(.teammate, .frenzied, faction).isHostile)
        #expect(Self.follower(.teammate, .frenzied, faction).reaction == .enemy)
        #expect(faction.ofFollower(
            .commanded, aggression: .unaggressive, isPlayersTarget: true
        ).isHostile)

        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let coordinator = try Self.wired(world)
        coordinator.setCrimeHostility(FixedCrime(answer: .enemy))
        #expect(coordinator.hostility(of: Self.bandit) == .hostile)
        world.commanders = [Self.bandit: .player]
        #expect(coordinator.hostility(of: Self.bandit) == .neutral)
        #expect(coordinator.conditionResolution().isHostile(Self.bandit, toward: .player) == false)
        coordinator.setHostility(.hostile, on: Self.bandit)
        #expect(coordinator.hostility(of: Self.bandit) == .hostile)
    }

    @Test func aPairKeepsItsReactionUntilTheRulesChange() throws {
        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let coordinator = try Self.wired(world)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)

        coordinator.setCrimeHostility(FixedCrime(answer: .enemy))
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .enemy)
        coordinator.setCrimeHostility(FixedCrime(answer: .enemy))
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .enemy)

        coordinator.setCrimeHostility(LoudCrime(.friend))
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .friend)
        coordinator.setCrimeHostility(NoCrimeHostility())
        coordinator.setScriptedReactions([], reset: .nothing)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)
    }

    private static let guardActor = Fixture.key(Fixture.Actors.cityGuard)
    private static let hostileFactions = [FactionReactionOverride(
        from: Fixture.key(Fixture.Factions.bandit),
        toward: Fixture.key(Fixture.Factions.guards),
        reaction: .enemy
    )]

    /// The bandit and the guard are each in their own faction, so the
    /// scripted reaction between the two decides the pair.
    private static func pairOfFactions(_ world: FakeFactionWorld) throws -> FactionCoordinator {
        world.residents = [bandit, guardActor]
        let coordinator = try wired(world)
        coordinator.join(Fixture.key(Fixture.Factions.bandit), actor: bandit)
        coordinator.join(Fixture.key(Fixture.Factions.guards), actor: guardActor)
        return coordinator
    }

    /// An unaggressive actor attacks an enemy only while that enemy carries the mark.
    @Test func theAttackOnSightMarkCountsAtOnce() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .everyActor)
        for isMarked in [false, true, false] {
            var state = ScriptedReferenceState()
            state.setFlag(ScriptedStateName.attackedOnSight, isMarked)
            coordinator.store.set(state, for: Self.guardActor, in: nil)
            #expect(coordinator.isHostile(Self.bandit, toward: Self.guardActor) == isMarked)
            #expect(coordinator.conditionResolution()
                .isHostile(Self.bandit, toward: Self.guardActor) == isMarked)
            #expect(!coordinator.isHostile(Self.guardActor, toward: Self.bandit))
        }
    }

    /// `SetReaction` clears no kept reaction, and `SetEnemy` clears them all.
    @Test func aKeptReactionStaysOldUntilAResetReachesIt() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        let before = coordinator.reaction(of: Self.bandit, toward: Self.guardActor)

        coordinator.setScriptedReactions(Self.hostileFactions, reset: .nothing)
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == before)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .player)
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == before)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .everyActor)
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == .enemy)
    }

    /// A rank clears only the first actor's record about the second.
    @Test func aRelationshipRankClearsOneDirection() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        let back = coordinator.reaction(of: Self.guardActor, toward: Self.bandit)
        _ = coordinator.reaction(of: Self.bandit, toward: Self.guardActor)

        world.detections = []
        let relationships = try #require(coordinator.relationships)
        relationships.setRank(
            4, of: Self.bandit, toward: Self.guardActor, cells: (nil, nil)
        )
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == .ally)
        #expect(coordinator.reaction(of: Self.guardActor, toward: Self.bandit) == back)
        #expect(back != .ally)
        #expect(world.detections == [Self.bandit])
    }

    /// A Disguise is a full reset of the player: its records go, the others stay.
    @Test func aFullResetClearsTheRecordsAboutTheActor() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        let old = coordinator.reaction(of: Self.bandit, toward: Self.guardActor)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) != nil)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .nothing)
        world.detections = []

        coordinator.disguisePlayer(as: .player)
        #expect(Set(world.detections) == [.player, Self.bandit])
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == old)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)
    }

    /// Others judge a disguised player as the stored actor, and that actor is an ally.
    @Test func aDisguisedPlayerIsJudgedAsTheStoredActor() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .everyActor)
        coordinator.setHostility(.hostile, on: Self.guardActor)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)

        coordinator.disguisePlayer(as: Self.guardActor)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .enemy)
        #expect(coordinator.reaction(of: Self.guardActor, toward: .player) == .ally)
        #expect(coordinator.hostility(of: Self.guardActor) == .neutral, "its anger is skipped")
        let conditions = coordinator.conditionResolution()
        #expect(conditions.isHostile(Self.guardActor, toward: .player) == false)
        #expect(conditions.isHostile(Self.bandit, toward: .player)
            == coordinator.isHostile(Self.bandit, toward: .player))

        coordinator.disguisePlayer(as: nil)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)
        #expect(coordinator.hostility(of: Self.guardActor) == .hostile)
    }

    @Test func aDisguiseAsAnActorThatIsGoneChangesNothing() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .everyActor)
        world.residents = [Self.bandit]
        coordinator.disguisePlayer(as: Self.guardActor)
        #expect(coordinator.reaction(of: Self.bandit, toward: .player) == .neutral)
    }

    /// The observer that leaves works its reactions out again; the one that stays keeps them.
    @Test func anObserverThatLeavesLosesItsReactions() throws {
        let world = FakeFactionWorld()
        let coordinator = try Self.pairOfFactions(world)
        let old = coordinator.reaction(of: Self.bandit, toward: Self.guardActor)
        coordinator.setScriptedReactions(Self.hostileFactions, reset: .nothing)
        world.residents = [Self.bandit]
        coordinator.dropAbsentObservers()
        world.residents = [Self.bandit, Self.guardActor]
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == old)
        world.residents = [Self.guardActor]
        coordinator.dropAbsentObservers()
        world.residents = [Self.bandit, Self.guardActor]
        #expect(coordinator.reaction(of: Self.bandit, toward: Self.guardActor) == .enemy)
    }

    @Test func aForgottenAngerLeavesTheActorNeutral() {
        let world = FakeFactionWorld()
        world.residents = [Self.bandit]
        let coordinator = FactionCoordinator(store: WorldStateStore(), world: world, data: nil)
        #expect(coordinator.setHostility(.hostile, on: Self.bandit))
        coordinator.forgetAnger(of: Self.bandit)
        #expect(coordinator.hostility(of: Self.bandit) == .neutral)
        coordinator.forgetAnger(of: Self.bandit)
        #expect(coordinator.hostility(of: Self.bandit) == .neutral)
    }
}

@MainActor
struct HostilityPairCacheTests {
    private static let keys = (0 ..< 3).map {
        ReferenceKey.plugin(name: "test.esp", objectID: UInt32($0) + 1)
    }

    private static let answer = HostilityPairAnswer(
        derived: HostilityDecision(
            hostility: .neutral, reaction: .neutral, source: .defaultNeutral
        ),
        factionReaction: .neutral
    )

    /// Every ordered pair of the three actors that still has a record.
    private static func kept(_ cache: HostilityPairCache) -> [String] {
        keys.indices.flatMap { mine in
            keys.indices.compactMap { theirs in
                cache[HostilityPair(observer: keys[mine], target: keys[theirs])] == nil
                    ? nil : "\(mine)\(theirs)"
            }
        }
    }

    private static func full() -> HostilityPairCache {
        let cache = HostilityPairCache()
        cache.expire(restoreRevision: 1)
        for mine in keys {
            for theirs in keys where theirs != mine {
                cache[HostilityPair(observer: mine, target: theirs)] = answer
            }
        }
        return cache
    }

    /// Only an actor that had a record about the reset one looks again.
    @Test func aResetAsksTheActorAndThoseThatKnewIt() {
        var asked: [ReferenceKey] = []
        let cache = HostilityPairCache(detectAgain: { asked.append($0) })
        cache[HostilityPair(observer: Self.keys[1], target: Self.keys[0])] = Self.answer
        cache[HostilityPair(observer: Self.keys[2], target: Self.keys[1])] = Self.answer
        cache.reset(actor: Self.keys[0])
        #expect(asked == [Self.keys[0], Self.keys[1]])
        #expect(Self.kept(cache) == ["21"])
    }

    /// An actor that is not at the High level resets nobody, and holds no records itself.
    @Test func anActorBelowTheHighLevelIsNotReset() {
        var asked: [ReferenceKey] = []
        let cache = HostilityPairCache(
            isHigh: { $0 != Self.keys[0] }, detectAgain: { asked.append($0) }
        )
        for (mine, theirs) in [(0, 1), (1, 0)] {
            cache[HostilityPair(observer: Self.keys[mine], target: Self.keys[theirs])]
                = Self.answer
        }
        cache.reset(actor: Self.keys[0])
        #expect(asked.isEmpty)
        #expect(Self.kept(cache) == ["10"])
    }

    @Test func eachResetClearsItsOwnRecords() {
        let one = Self.full()
        one.reset(actor: Self.keys[0])
        #expect(Self.kept(one) == ["12", "21"])

        let pair = Self.full()
        pair.reset(of: Self.keys[0], toward: Self.keys[1])
        #expect(Self.kept(pair) == ["02", "10", "12", "20", "21"])

        let loaded = Self.full()
        loaded.expire(restoreRevision: 1)
        #expect(Self.kept(loaded).count == 6)
        loaded.expire(restoreRevision: 2)
        #expect(Self.kept(loaded).isEmpty)
    }
}
