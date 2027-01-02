// Ranks that actors share through their base record
// (docs/skyrim/scripting/papyrus-faction-natives.md).

@testable import OpenSkyFactions
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct FactionBaseKeysTests {
    private typealias Fixture = HostilityFixture

    private static let firstGuard = ReferenceKey.generated(1)
    private static let secondGuard = ReferenceKey.generated(2)
    private static let named = ReferenceKey.generated(3)
    private static let guardBase: UInt32 = Fixture.Actors.bandit
    private static let uniqueBase: UInt32 = Fixture.Actors.cityGuard

    private let store = WorldStateStore()

    private static func base(_ id: UInt32, isUnique: Bool) throws -> ActorBase {
        try ActorBase(
            record: FactionFixture.decode(FactionFixture.actor(
                formID: id, editorID: "Base\(id)",
                flags: isUnique ? ActorBase.Flags.unique.rawValue : 0
            )),
            localized: false
        )
    }

    private static func baseKeys() throws -> (FactionBaseKeys, RelationshipStore) {
        let relationships = try RelationshipStore(
            plugins: [(Fixture.pluginName, Fixture.file(relations: []))]
        )
        let keys = try FactionBaseKeys(
            baselines: ActorFactionBaselineResolver(templates: ActorTemplateResolver(
                actors: [
                    guardBase: base(guardBase, isUnique: false),
                    uniqueBase: base(uniqueBase, isUnique: true)
                ],
                leveledActors: [:]
            )),
            pluginName: Fixture.pluginName, relationships: relationships,
            placedBase: { key in
                switch key {
                case firstGuard, secondGuard: FormID(guardBase)
                case named: FormID(uniqueBase)
                default: nil
                }
            }
        )
        return (keys, relationships)
    }

    @Test func onlyAUniqueBaseHoldsTheFactionRanks() throws {
        let (keys, _) = try Self.baseKeys()
        #expect(keys.relationshipKey(of: Self.firstGuard) == Fixture.key(Self.guardBase))
        #expect(keys.factionKey(of: Self.firstGuard) == Self.firstGuard)
        #expect(keys.factionKey(of: Self.named) == Fixture.key(Self.uniqueBase))
        #expect(keys.relationshipKey(of: .player) == .player)
        #expect(keys.factionKey(of: .generated(9)) == .generated(9), "no known base")
    }

    @Test func twoActorsOfOneBaseShareARelationship() throws {
        let (keys, relationships) = try Self.baseKeys()
        let runtime = RelationshipRuntime(
            store: store, relationships: relationships, baseKeys: keys
        )
        runtime.setRank(3, of: Self.firstGuard, toward: .player)
        #expect(runtime.storedRank(of: Self.secondGuard, toward: .player) == 3)
        #expect(runtime.storedRank(of: .player, toward: Self.secondGuard) == 3)
        #expect(runtime.storedRank(of: Self.named, toward: .player) == nil)
    }

    /// The ranks that an older save holds on the reference move to the base at the next write.
    @Test func theRanksOfAUniqueActorMoveToItsBase() throws {
        let (keys, relationships) = try Self.baseKeys()
        let file = try Fixture.file(relations: [])
        let factions = FactionStore(plugins: [(Fixture.pluginName, file)])
        let runtime = FactionRuntime(
            store: store, factions: factions,
            derivation: HostilityDerivation(
                relations: FactionRelationIndex(store: factions), relationships: relationships
            ),
            baseKeys: keys
        )
        let guards = Fixture.key(Fixture.Factions.guards)
        let bandits = Fixture.key(Fixture.Factions.bandit)
        store.set(
            ActorFactionState(memberships: [ActorFactionMembership(faction: guards, rank: 1)]),
            for: Self.named
        )
        #expect(runtime.joinedFactions(of: Self.named) == [guards])
        runtime.join(Self.named, to: bandits)
        #expect(store.component(ActorFactionState.self, for: Self.named) == nil)
        let base = Fixture.key(Self.uniqueBase)
        #expect(store.component(ActorFactionState.self, for: base)?.count == 2)
    }
}
