// The rules of a combat group as values: its book, whom an actor accepts, what the group
// drops, and which target a member takes. See docs/skyrim/combat/groups.md.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPerceptionInterface
import Testing

@MainActor
struct CombatGroupRulesTests {
    private static let wolf = ReferenceKey.generated(1)
    private static let bear = ReferenceKey.generated(2)
    private static let ally = ReferenceKey.generated(3)

    // MARK: - The book

    @Test func aGroupSharesOneListAndEndsWithItsLastMember() {
        var book = CombatGroupBook()
        let id = book.start(Self.wolf, against: .player)
        book.join(Self.bear, to: id)
        #expect(book.targets(of: Self.bear) == [.player])
        let isNew = book.list(Self.ally, in: id)
        let isNewAgain = book.list(Self.ally, in: id)
        let listsMember = book.list(Self.wolf, in: id)
        #expect(isNew)
        #expect(!isNewAgain)
        #expect(!listsMember)
        book.leave(Self.wolf)
        #expect(book.targets(of: Self.bear) == [.player, Self.ally])
        book.leave(Self.bear)
        #expect(book.isEmpty)
    }

    @Test func aMergeMovesMembersAndTargets() {
        var book = CombatGroupBook()
        let one = book.start(Self.wolf, against: .player)
        let two = book.start(Self.bear, against: Self.ally)
        book.merge(two, into: one)
        #expect(book[one]?.members == [Self.wolf, Self.bear])
        #expect(book[one]?.targets == [.player, Self.ally])
        #expect(book[two] == nil)
    }

    @Test func aTraitorLeavesAndTheOthersListIt() {
        var book = CombatGroupBook()
        let id = book.start(.player, against: Self.wolf)
        book.join(Self.bear, to: id)
        book.join(Self.ally, to: id)
        book.split(Self.bear, loyal: [Self.ally])
        #expect(book.targets(of: Self.bear) == [.player])
        #expect(book.targets(of: .player) == [Self.wolf, Self.bear])
        #expect(book.id(of: Self.ally) == book.id(of: .player))
    }

    // MARK: - Accepting

    @Test func aFriendIsRefusedUnlessItIsFrenzied() {
        var facts = CombatAcceptFacts()
        #expect(CombatAcceptRule.accepts(facts))
        facts.reaction = .friend
        #expect(!CombatAcceptRule.accepts(facts))
        facts.targetIsFrenzied = true
        #expect(CombatAcceptRule.accepts(facts))
        facts.aggression = -1
        #expect(!CombatAcceptRule.accepts(facts))
        facts.sharesSpecialCombat = true
        #expect(CombatAcceptRule.accepts(facts))
    }

    @Test func aTeammateFightsThePlayerOnlyInAnger() {
        var facts = CombatAcceptFacts()
        facts.actorIsTeammate = true
        #expect(CombatAcceptRule.accepts(facts), "anybody else is accepted")
        facts.targetIsPlayer = true
        #expect(!CombatAcceptRule.accepts(facts))
        facts.attacksForCrimes = true
        #expect(CombatAcceptRule.accepts(facts))
        facts.aggression = 0
        #expect(!CombatAcceptRule.accepts(facts))
        facts.isAngry = true
        #expect(CombatAcceptRule.accepts(facts))
    }

    // MARK: - Dropping

    @Test func aLostTargetGoesAfterItsTime() {
        var facts = CombatDropFacts()
        #expect(!drops(facts))
        facts.record.phase = .lost
        facts.record.lostSeconds = 31
        #expect(drops(facts))
        facts.hasEngagedMember = true
        #expect(!drops(facts))
        facts.everyoneFlees = true
        #expect(drops(facts))
        facts.everyoneFlees = false
        facts.record.lostSeconds = 61
        #expect(drops(facts))
        facts.nearestMember = 4000
        #expect(!drops(facts))
        facts.isGone = true
        #expect(drops(facts))
    }

    private func drops(_ facts: CombatDropFacts) -> Bool {
        CombatDropRule.drops(facts, maximumPoints: CombatTargetRecord.maximumPoints)
    }

    // MARK: - Choosing

    @Test func aDetectedTargetBeatsAnUnseenOneAndTheNearerWins() {
        var near = CombatTargetOption(key: Self.wolf)
        near.distance = 200
        var far = CombatTargetOption(key: Self.bear)
        far.distance = 1500
        far.isDetected = true
        #expect(CombatTargetChoice.pick(among: [near, far]) == Self.bear)
        near.isDetected = true
        #expect(CombatTargetChoice.pick(among: [far, near]) == Self.wolf)
        far.isSeen = true
        #expect(CombatTargetChoice.pick(among: [far, near]) == Self.bear)
        far.isAllowed = false
        #expect(CombatTargetChoice.pick(among: [far, near]) == Self.wolf)
        #expect(CombatTargetChoice.pick(among: []) == nil)
    }

    @Test func withNobodyDetectedTheFreshestPlaceWins() {
        var old = CombatTargetOption(key: Self.wolf)
        old.lastKnownAge = 20
        var fresh = CombatTargetOption(key: Self.bear)
        fresh.lastKnownAge = 5
        let never = CombatTargetOption(key: Self.ally)
        #expect(CombatTargetChoice.pick(among: [never, old, fresh]) == Self.bear)
    }

    // MARK: - Search points

    @Test func nearPointsAreOneAndTheLongerLivedStays() {
        var points = CombatSearchPoints()
        points.add(.lastKnown(wasSeen: false), at: .zero)
        points.add(.hit, at: SIMD3(100, 0, 200))
        #expect(points.points.map(\.place) == [SIMD3(100, 0, 200)])
        #expect(points.points.map(\.secondsLeft) == [50])
        points.add(.heard, at: SIMD3(400, 0, 0))
        #expect(points.byUrgency.map(\.secondsLeft) == [50, 40])
        points.advance(by: 45)
        #expect(points.points.count == 1)
        points.check(SIMD3(100, 200, 200))
        #expect(points.isEmpty)
    }
}
