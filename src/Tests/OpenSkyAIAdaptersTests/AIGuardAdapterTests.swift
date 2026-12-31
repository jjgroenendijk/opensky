// Whom a guard takes for an intruder
// (docs/skyrim/ai/guard-procedure.md#who-is-an-intruder).

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIGuardAdapterTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let loop = FakeCombatLoopRuntimePort()
    private static let guardKey = PackageRuntimeFixture.key(0x500)
    private static let bandit = PackageRuntimeFixture.key(0x501)
    private static let faction: UInt32 = 0x40
    private static let list: UInt32 = 0x41
    private static let outerList: UInt32 = 0x42

    init() throws {
        host.fakeStreamer.referenceEntryKeyResult = try PackageRuntimeFixture
            .residentActor(0x501, base: 0x601)
        host.gameSession = FakeGameSessionPort()
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(position: .zero)
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.guardKey, feet: .zero),
            CombatActorObservation(key: Self.bandit, feet: .zero)
        ]
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        loop.wouldAttackResult = true
        host.fakeCombat.loop = loop
        let records = FakeAIRecords()
        let plugins = try [("Skyrim.esm", Self.plugin())]
        records.locationKeywords = KeywordStore(index: RecordIndex(
            plugins: plugins, recordTypes: RecordIndex.referenceRecordTypes
        ))
        records.formListStore = FormListStore(plugins: plugins)
        host.aiRecords = records
        adapter = AIWorldAdapter(game: host, stage: nil)
    }

    private static func plugin() throws -> ESMFile {
        try ESMFixture.plugin(records: [
            ESMFixture.record("FACT", formID: faction, data: Data()),
            ESMFixture.record("NPC_", formID: 0x601, data: Data()),
            FormListFixture.recordBytes(formID: list, entries: [0x601]),
            FormListFixture.recordBytes(formID: outerList, entries: [list])
        ])
    }

    private func suspects(
        _ kind: Int32?, _ value: UInt32 = 0, center: ReferenceKey? = nil
    ) -> [ReferenceKey] {
        adapter.worlds.packageGuardSuspects(of: Self.guardKey, matching: GuardSuspectQuery(
            suspiciousOf: kind
                .map { Package.Target(rawKind: $0, value: value, countOrDistance: 0) },
            center: center, aliasQuest: nil
        ), among: adapter.worlds.packageGuardCandidates()).map(\.key)
    }

    @Test func anInputWithoutAFormIsAnyActorButTheGuard() {
        let everyone = [ReferenceKey.player, Self.bandit]
        #expect(suspects(nil) == everyone)
        #expect(suspects(1) == everyone)
        #expect(suspects(2) == everyone)
        #expect(suspects(3) == everyone)
        #expect(suspects(2, 5).isEmpty)
        #expect(suspects(4, 1).isEmpty)
        #expect(suspects(6).isEmpty)
        #expect(suspects(nil, center: Self.bandit) == [.player])
    }

    @Test func aGuardTurnsThroughTheCombatLoop() {
        loop.turnToWarnResult = false
        #expect(!adapter.worlds.packageActorTurnsToWarn(Self.guardKey, intruder: Self.bandit))
        #expect(loop.turnToWarnCalls.map(\.starts) == [false])
        _ = adapter.worlds.packageAction(.threaten(Self.bandit), actor: Self.guardKey)
        #expect(loop.turnToWarnCalls.map(\.starts) == [false, true])
        host.fakeCombat.loop = nil
        #expect(adapter.worlds.packageActorTurnsToWarn(Self.guardKey, intruder: Self.bandit))
    }

    @Test func aBaseIsMatchedAlsoThroughNestedLists() {
        #expect(suspects(1, 0x601) == [Self.bandit])
        #expect(suspects(1, Self.list) == [Self.bandit])
        #expect(suspects(1, Self.outerList) == [Self.bandit])
    }

    /// Rank 0 is enough, and a rank of -1 is no member.
    @Test func aFactionMatchesItsMembers() {
        let faction = ReferenceKey.plugin(name: "skyrim.esm", objectID: Self.faction)
        host.fakeFactions.membershipsResult = ActorFactionState().joining(faction, rank: 0)
        #expect(suspects(1, Self.faction) == [.player, Self.bandit])
        host.fakeFactions.membershipsResult = ActorFactionState().joining(faction, rank: -1)
        #expect(suspects(1, Self.faction).isEmpty)
    }

    @Test func aFriendOrAnActorThatMayUseTheReferenceIsLeftOut() {
        let center = PackageRuntimeFixture.key(0x700)
        #expect(suspects(nil, center: center).count == 2)
        let owner = PackageRuntimeFixture.key(0x601)
        host.fakeCrime.crimeOwnerResult = .actor(owner)
        host.fakeCrime.crimeActorResult = CrimeActor(
            base: owner, memberships: ActorFactionState()
        )
        #expect(suspects(nil, center: center).isEmpty)
        loop.wouldAttackResult = false
        #expect(suspects(nil).isEmpty)
    }

    /// The guard knows an actor it detects, or lost less than five seconds ago.
    @Test func aSuspectIsKnownForFiveSeconds() {
        func isKnown(_ pair: DetectionPairState) -> Bool? {
            let runtime = FakePerceptionRuntimePort()
            runtime.stateResult = pair
            host.fakePerception.runtime = runtime
            return adapter.worlds.packageGuardSuspects(of: Self.guardKey, matching: .init(
                suspiciousOf: nil, center: nil, aliasQuest: nil
            ), among: adapter.worlds.packageGuardCandidates()).first?.isKnown
        }
        var pair = DetectionPairState()
        #expect(isKnown(pair) == false)
        #expect(isKnown(DetectionPairState(value: 1)) == true)
        pair.secondsSinceDetected = 4.9
        #expect(isKnown(pair) == true)
        pair.secondsSinceDetected = 5
        #expect(isKnown(pair) == false)
    }

    /// A KeepAnEyeOn follows only whom the actor detected before.
    @Test func whatAnActorSeesComesFromItsDetection() {
        func sight() -> PackageSight {
            adapter.worlds.packageSight(of: Self.guardKey, toward: Self.bandit)
        }
        #expect(sight() == PackageSight())
        let runtime = FakePerceptionRuntimePort()
        var pair = DetectionPairState()
        pair.hasLineOfSight = true
        runtime.stateResult = pair
        host.fakePerception.runtime = runtime
        #expect(sight() == PackageSight(hasLineOfSight: true))
        pair.isInViewCone = true
        pair.secondsSinceDetected = 900
        runtime.stateResult = pair
        #expect(sight() == PackageSight(
            wasDetected: true, hasLineOfSight: true, isInViewCone: true
        ))
    }

    /// Half the longer flat side of the record's box, scaled, and 16 at the least.
    @Test func theRadiusOfAnActorComesFromItsRecord() throws {
        #expect(adapter.worlds.packageActorRadius(Self.bandit) == 16)
        var box = Data()
        for side: Int16 in [-20, -30, 0, 20, 30, 128] {
            box.appendUInt16(UInt16(bitPattern: side))
        }
        let actor = try PackageRuntimeFixture.actorBase(
            id: 0x601, packages: [], extraFields: ESMFixture.field("OBND", box)
        )
        let records = FakeAIRecords()
        records.actorValueBaselines = ActorValueBaselineResolver(resolver: ActorValueResolver(
            templates: ActorTemplateResolver(actors: [0x601: actor], leveledActors: [:]),
            races: [:], pluginName: "Skyrim.esm"
        ))
        host.aiRecords = records
        #expect(adapter.worlds.packageActorRadius(Self.bandit) == 30)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.bandit, feet: .zero, scale: 2
        )
        #expect(adapter.worlds.packageActorRadius(Self.bandit) == 60)
    }

    @Test func anActorThatIsDownIsNoIntruder() {
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.worlds.packageActorIsDown(Self.bandit))
        #expect(suspects(nil).isEmpty)
    }
}
