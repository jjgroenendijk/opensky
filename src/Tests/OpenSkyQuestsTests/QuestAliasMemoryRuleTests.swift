// The alias rules that depend on what is in memory: the Unique flag, the respawn exceptions,
// the ref type list changes, and the stand-in objects (docs/skyrim/quests/alias-search.md).

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Quest alias memory rules")
struct QuestAliasMemoryRuleTests {
    private let quest = FormID(0x0100)
    private let isActor = DialogueFixture.condition(
        functionIndex: 72, comparisonValue: 1, parameter1: 0x700
    )

    /// Where the stand-in of a candidate is, along X.
    private let standInPlace = ConditionFunction(
        index: 1, name: "GetDistance", parameter1: .formID
    ) { call in
        call.subjectStandIn.map { .success($0.position.x) }
            ?? .failure(.unresolvedParameter(1))
    }

    private func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "test.esm", objectID: objectID)
    }

    private func location(_ objectID: UInt32) -> ResolvedFormID {
        ResolvedFormID(plugin: "Test.esm", objectID: objectID)
    }

    private func actor(_ formID: UInt32) -> RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: key(formID), formID: FormID(formID), isPersistent: false,
            record: .actor(PlacedActor(
                spawnedBase: FormID(0x700),
                placement: PlacedReference.Placement(position: .zero, rotation: .zero),
                scale: 1, formID: FormID(formID)
            ))
        )
    }

    private func search(_ entries: [RuntimeReferenceEntry] = []) -> QuestReferenceSearch {
        let references = RuntimeReferenceIndex(entries: entries)
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.installCore(into: &registry)
        registry.register(standInPlace)
        var context = ConditionContext()
        context.references = references
        return QuestReferenceSearch(
            references: references, origin: .zero, context: context.using(registry)
        )
    }

    /// A town that lists the actor 0x1000 as unique, and 0x1000 and 0x1001 under type 0x600.
    private func town() throws -> LocationStore {
        let places = ESMFixture.record(
            "LCTN", formID: 0x500, data: ESMFixture.field("EDID", ESMFixture.zstring("Town"))
                + ESMFixture.field("LCUN", ESMFixture.words([0x700, 0x1000, 0x500]))
                + ESMFixture.field("LCSR", ESMFixture.words([0x600, 0x1001, 0x3C, 0]))
        ) + ESMFixture.record(
            "LCTN", formID: 0x501, data: ESMFixture.field("EDID", ESMFixture.zstring("Camp"))
        )
        return try LocationStore(plugins: [("Test.esm", ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("LCTN", contents: places)
        ))])
    }

    private func start(
        _ aliases: Data, in world: QuestReferenceSearch, store: WorldStateStore = WorldStateStore()
    ) throws -> QuestAliasState {
        var quests = try QuestRuntime(
            store: store,
            quests: QuestFixture.store(QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("Rules") + aliases
            )),
            locations: town()
        )
        quests.referenceSearch = { world }
        try quests.startQuest(quest)
        return try quests.aliasState(of: quest)
    }

    private let unique = QuestFixture.alias(
        id: 0, name: "Seller", fill: QuestFixture.word("ALUA", 0x700)
    )

    /// An actor in memory without a Unique base is passed over for the list entry.
    @Test func anActorWithoutAUniqueBaseIsNotTheUniqueActorInMemory() throws {
        var world = search([actor(0x2000)])
        #expect(try start(unique, in: world).reference(forAlias: 0) == key(0x2000))
        world.isUnique = { _ in false }
        #expect(try start(unique, in: world).reference(forAlias: 0) == key(0x1000))
    }

    @Test func aDeadCandidateThatIsDueToRespawnFillsAnAlias() throws {
        let alias = QuestFixture.alias(id: 0, name: "Bandit", extras: isActor)
        var world = search([actor(0x2000)])
        world.dead = [key(0x2000)]
        // A miss fails the start only when the rest of the world was searched too.
        world.persistent = RuntimeReferenceIndex(entries: [])
        #expect(throws: QuestError.self) { try start(alias, in: world) }
        world.isDueToRespawn = { _ in true }
        #expect(try start(alias, in: world).reference(forAlias: 0) == key(0x2000))
    }

    /// A deleted specific reference needs "Allow Reserved" (bit 9) or a due respawn.
    @Test func aDeletedSpecificReferenceFillsByTwoExceptions() throws {
        let store = WorldStateStore()
        store.set(ReferenceDeletionState(isDeleted: true), for: key(0x2000))
        let alias = { (flags: UInt32) in
            QuestFixture.alias(
                id: 0, name: "Bandit", flags: flags, fill: QuestFixture.word("ALFR", 0x2000)
            )
        }
        var world = search([actor(0x2000)])
        #expect(throws: QuestError.self) { try start(alias(0), in: world, store: store) }
        let allowed = try start(alias(0x200), in: world, store: store)
        #expect(allowed.reference(forAlias: 0) == key(0x2000))
        world.isDueToRespawn = { _ in true }
        let due = try start(alias(0), in: world, store: store)
        #expect(due.reference(forAlias: 0) == key(0x2000))
    }

    // MARK: - Location alias reference

    private func member(of place: UInt32) -> Data {
        QuestFixture.alias(
            id: 3, name: "Town", location: true, fill: QuestFixture.word("ALFL", place)
        ) + QuestFixture.alias(
            id: 4, name: "Keeper",
            fill: QuestFixture.word("ALFA", 3) + QuestFixture.word("ALRT", 0x600)
        )
    }

    /// The saved dead mark refuses an entry that is not in memory, until it is due.
    @Test func aListEntryOutsideMemoryIsDeadByItsSavedState() throws {
        var world = search()
        #expect(try start(member(of: 0x500), in: world).reference(forAlias: 4) == key(0x1001))
        world.savedDead = [key(0x1001)]
        #expect(throws: QuestError.self) { try start(member(of: 0x500), in: world) }
        world.isListEntryDueToRespawn = { _ in true }
        #expect(try start(member(of: 0x500), in: world).reference(forAlias: 4) == key(0x1001))
    }

    /// A change counts once its reference is in memory. The old entry stays in its location.
    @Test func aPluginMovesAReferenceIntoTheListItNames() throws {
        var world = search()
        let change = { (place: UInt32, types: Set<ReferenceKey>, isPersistent: Bool) in
            SpecialReferenceChange(
                reference: key(0x1001), location: location(place), types: types,
                replacesEntry: true, isPersistent: isPersistent
            )
        }
        let moved = change(0x501, [key(0x600)], false)
        world.specialReferenceChanges = { [moved] in [moved] }
        #expect(throws: QuestError.self) { try start(member(of: 0x501), in: world) }
        let loaded = search([actor(0x1001)])
        world.references = loaded.references
        #expect(try start(member(of: 0x501), in: world).reference(forAlias: 4) == key(0x1001))
        #expect(try start(member(of: 0x500), in: world).reference(forAlias: 4) == key(0x1001))

        let untyped = change(0x500, [], true)
        world.specialReferenceChanges = { [untyped] in [untyped] }
        #expect(throws: QuestError.self) { try start(member(of: 0x500), in: world) }
    }

    // MARK: - Stand-ins

    @Test func aListedActorStandsAtTheOrigin() throws {
        let near = DialogueFixture.condition(
            functionIndex: 1, comparisonValue: 0, parameter1: 0x14
        )
        var world = search()
        world.listedActors = RuntimeReferenceIndex(entries: [actor(0x1000)])
        let alias = QuestFixture.alias(id: 0, name: "Seller", extras: near)
        #expect(try start(alias, in: world).reference(forAlias: 0) == key(0x1000))
    }

    /// The camp has no marker, so it is tested at the marker of the town before it.
    @Test func aLocationWithoutAMarkerIsTestedAtTheLastMarker() throws {
        let atMarker = DialogueFixture.condition(
            functionIndex: 1, comparisonValue: 50, parameter1: 0x14
        )
        let alias = QuestFixture.alias(id: 0, name: "Place", location: true, extras: atMarker)
        var world = search()
        let town = location(0x500)
        world.markerPosition = { $0 == town ? SIMD3(50, 0, 0) : nil }
        let found = try (0 ..< 20).compactMap { _ in
            try start(alias, in: world).location(forAlias: 0)
        }
        #expect(Set(found).isSubset(of: [town, location(0x501)]))
        world.isLocationCleared = { $0 == town }
        #expect(throws: QuestError.self, "a refused candidate does not move the stand-in") {
            try start(alias, in: world)
        }
    }
}
