// The relationship-record and hostility condition functions over a synthetic load
// order: association types, family, parent, shared crime faction, and attack.

import Foundation
@testable import OpenSkyConditions
import OpenSkyFactionsFixtures
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct ConditionRelationshipRecordTests {
    private typealias Fixture = HostilityFixture

    private static let subject = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.subjectFormID)
    private static let target = ConditionEvaluatorFixture
        .key(ConditionEvaluatorFixture.targetFormID)
    /// An actor that no loaded cell holds, so the reference index lacks it.
    private static let farTarget: UInt32 = 0x0999
    private static let parent = Fixture.Actors.cityGuard
    private static let child = Fixture.Actors.townsfolk

    private static func evaluate(
        _ function: UInt16, equals value: Float,
        parameter1: UInt32 = ConditionEvaluatorFixture.targetFormID, parameter2: UInt32 = 0,
        pairs: [Fixture.Pair] = [], subjectBase: UInt32 = parent, targetBase: UInt32 = child,
        crimeFactions: (ReferenceKey?, ReferenceKey?) = (nil, nil),
        playerMemberships: [(faction: UInt32, rank: Int8)] = [],
        prepare: (inout ActorSocialProfile, inout ActorSocialProfile) -> Void = { _, _ in },
        helpers: FoeHelperResolution = .empty
    ) throws -> ConditionOutcome {
        var context = try ConditionEvaluatorFixture.populatedContext()
        var subjectProfile = Fixture.profile(actor: subjectBase, key: subject)
        subjectProfile.crimeFaction = crimeFactions.0
        var targetProfile = Fixture.profile(actor: targetBase, key: target)
        targetProfile.crimeFaction = crimeFactions.1
        prepare(&subjectProfile, &targetProfile)
        context[resolution: FoeHelperResolution.self] = helpers
        let far = ConditionEvaluatorFixture.key(farTarget)
        if parameter1 == farTarget {
            let resolver = FormIDResolver(pluginName: "Skyrim.esm", masters: [])
            context.formIDTranslation = FormIDTranslation(source: resolver, target: resolver)
        }
        context.factions = try FactionConditionResolution(
            factions: Fixture.factionStore(),
            sourcePlugin: Fixture.pluginName,
            derivation: Fixture.derivation(pairs: pairs),
            profiles: [
                subject: subjectProfile, target: targetProfile,
                far: Fixture.profile(actor: targetBase, key: far),
                .player: Fixture.player(memberships: playerMemberships)
            ]
        )
        var registry = ConditionFunctionRegistry()
        ConditionFunctionsFaction.installFaction(&registry)
        var evaluator = ConditionEvaluator(context: context.using(registry))
        return try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: value.bitPattern, functionIndex: function,
            parameter1: parameter1, parameter2: parameter2
        ))
    }

    private static let family = [Fixture.Pair(
        parent, child, .friend, association: Fixture.Associations.parentChild
    )]

    @Test func associationTypeMatchesTheRecord() throws {
        let wanted = Fixture.Associations.parentChild
        #expect(try Self.evaluate(258, equals: 1, parameter2: wanted, pairs: Self.family) == .true)
        #expect(try Self.evaluate(
            258, equals: 0, parameter2: Fixture.Associations.courier, pairs: Self.family
        ) == .true)
    }

    @Test func aFamilyMemberThatIsNotLoadedStillCounts() throws {
        #expect(try Self.evaluate(
            259, equals: 1, parameter1: Self.farTarget, pairs: Self.family
        ) == .true)
    }

    @Test func familyFollowsTheAssociationTypeAndParentTheSide() throws {
        #expect(try Self.evaluate(259, equals: 1, pairs: Self.family) == .true)
        #expect(try Self.evaluate(261, equals: 1, pairs: Self.family) == .true)
        // The child is not the parent of the parent.
        #expect(try Self.evaluate(
            261, equals: 0, pairs: Self.family, subjectBase: Self.child, targetBase: Self.parent
        ) == .true)
        let courier = [Fixture.Pair(
            Self.parent, Self.child, .friend, association: Fixture.Associations.courier
        )]
        #expect(try Self.evaluate(259, equals: 0, pairs: courier) == .true)
        // The parent side of any record counts, whatever its association type.
        #expect(try Self.evaluate(261, equals: 1, pairs: courier) == .true)
    }

    @Test func lowestRankIsTheWorstRecord() throws {
        let pairs = [
            Fixture.Pair(Self.parent, Self.child, .friend),
            Fixture.Pair(Self.parent, Fixture.Actors.bandit, .enemy)
        ]
        #expect(try Self.evaluate(616, equals: -3, pairs: pairs) == .true)
        #expect(try Self.evaluate(616, equals: 0) == .true)
    }

    @Test func sharedCrimeFactionNeedsTheSameFaction() throws {
        let hold = Fixture.key(Fixture.Factions.town)
        #expect(try Self.evaluate(652, equals: 1, crimeFactions: (hold, hold)) == .true)
        #expect(try Self.evaluate(652, equals: 0, crimeFactions: (hold, nil)) == .true)
    }

    @Test func pcInFactionReadsThePlayer() throws {
        #expect(try Self.evaluate(
            132, equals: 1, parameter1: Fixture.Factions.town,
            playerMemberships: [(Fixture.Factions.town, 0)]
        ) == .true)
        #expect(try Self.evaluate(132, equals: 0, parameter1: Fixture.Factions.town) == .true)
    }

    @Test func friendStateNeedsAFriendlyRankToThePlayer() throws {
        #expect(try Self.evaluate(638, equals: 0) == .true)
    }

    /// A bribe or a threat makes a friend for a while, and so does a rank of 1 on a Unique base.
    @Test func aDealMakesAFriend() throws {
        #expect(try Self.evaluate(638, equals: 1, prepare: { actor, _ in
            actor.hasDealWithPlayer = true
        }) == .true)
    }

    @Test func aCommandedActorSharesNoCrimeFaction() throws {
        let hold = Fixture.key(Fixture.Factions.town)
        #expect(try Self.evaluate(652, equals: 0, crimeFactions: (hold, hold), prepare: {
            $0.followerBond = .commanded
            _ = $1
        }) == .true)
    }

    @Test func shouldAttackIsZeroForAHelperOfAFoe() throws {
        let frenzied: (inout ActorSocialProfile, inout ActorSocialProfile) -> Void = { actor, _ in
            actor = Fixture.profile(
                actor: Self.parent, aggression: .frenzied, key: Self.subject
            )
        }
        #expect(try Self.evaluate(66, equals: 100, prepare: frenzied) == .true)
        #expect(try Self.evaluate(
            66, equals: 0, prepare: frenzied,
            helpers: FoeHelperResolution(helpers: [Self.target: [Self.subject]])
        ) == .true)
    }

    /// `IsHostileToActor` counts a running fight and an aggro radius against a stranger.
    @Test func hostileToActorCountsFightsAndAggroRadii() throws {
        #expect(try Self.evaluate(719, equals: 0) == .true)
        #expect(try Self.evaluate(719, equals: 1, prepare: { actor, _ in
            actor.combatTargets = [Self.target]
        }) == .true)
        #expect(try Self.evaluate(719, equals: 1, prepare: { actor, _ in
            actor.warnsStrangers = true
        }) == .true)
        let friends = [Fixture.Pair(Self.parent, Self.child, .ally)]
        #expect(try Self.evaluate(719, equals: 0, pairs: friends, prepare: { actor, _ in
            actor.warnsStrangers = true
        }) == .true)
    }
}

extension ConditionRelationshipRecordTests {
    /// Two factions share crimes when the list of the subject's faction holds the other.
    @Test(arguments: [(UInt32(0x11), Float(1)), (0x12, 0)])
    func aCrimeListSharesCrimes(other: UInt32, expected: Float) throws {
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("FACT", formID: 0x10, data: FactionFixture.link("CRGR", 0x204)),
            ESMFixture.record("FACT", formID: 0x11, data: Data()),
            ESMFixture.record("FACT", formID: 0x12, data: Data()),
            ESMFixture.record("FLST", formID: 0x204, data: FactionFixture.link("LNAM", 0x11))
        ])
        let plugins = [(name: Fixture.pluginName, file: file)]
        var mine = Fixture.profile(actor: Self.parent, key: Self.subject)
        mine.crimeFaction = Fixture.key(0x10)
        var theirs = Fixture.profile(actor: Self.child, key: Self.target)
        theirs.crimeFaction = Fixture.key(other)
        var context = try ConditionEvaluatorFixture.populatedContext()
        context.data = ConditionDataResolution(formLists: FormListStore(plugins: plugins))
        context.factions = try FactionConditionResolution(
            factions: FactionStore(plugins: plugins), sourcePlugin: Fixture.pluginName,
            derivation: Fixture.derivation(pairs: []),
            profiles: [Self.subject: mine, Self.target: theirs]
        )
        var registry = ConditionFunctionRegistry()
        ConditionFunctionsFaction.installFaction(&registry)
        var evaluator = ConditionEvaluator(context: context.using(registry))
        #expect(try evaluator.evaluate(ConditionEvaluatorFixture.condition(
            comparisonValue: expected.bitPattern, functionIndex: 652,
            parameter1: ConditionEvaluatorFixture.targetFormID
        )) == .true)
    }
}
