// The rules of each alias fill type that the search tests do not cover: conditions, near
// aliases, unique actors outside memory, and the location fills
// (docs/skyrim/quests/alias-fills.md).

import Foundation
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyQuests
@testable import OpenSkyQuestsInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
@Suite("Quest alias fill rules")
struct QuestAliasFillRuleTests {
    private let quest = FormID(0x0100)
    /// Function 72 is GetIsID and 562 is LocationHasKeyword.
    private let never = DialogueFixture.condition(
        functionIndex: 72, comparisonValue: 1, parameter1: 0x0FFF
    )

    private func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "test.esm", objectID: objectID)
    }

    private func actor(
        _ formID: UInt32,
        base: UInt32,
        link: UInt32? = nil
    ) -> RuntimeReferenceEntry {
        var fields = ESMFixture.field("NAME", ESMFixture.words([base]))
            + ESMFixture.field("DATA", Data(count: 24))
        if let link {
            fields += ESMFixture.field("XLKR", ESMFixture.words([link]))
        }
        let bytes = ESMFixture.record("ACHR", formID: formID, data: fields)
        guard
            let record = attempt({ try PlacedActor(record: ESMFixture.parseRecord(bytes)) })
        else { preconditionFailure("the fixture actor does not parse") }
        return RuntimeReferenceEntry(
            key: key(formID), formID: FormID(formID), isPersistent: false, record: .actor(record)
        )
    }

    private func search(_ entries: [RuntimeReferenceEntry] = []) -> QuestReferenceSearch {
        let references = RuntimeReferenceIndex(entries: entries)
        var registry = ConditionFunctionRegistry()
        ConditionFunctions.installCore(into: &registry)
        ConditionFunctions.ConditionFunctionsData.ConditionFunctionsDataLocations
            .installLocationData(&registry)
        var context = ConditionContext()
        context.references = references
        return QuestReferenceSearch(
            references: references, origin: .zero,
            context: context.using(registry)
        )
    }

    private func place(
        _ formID: UInt32, parent: UInt32? = nil, keyword: UInt32? = nil, extra: Data = Data()
    ) -> Data {
        var data = ESMFixture.field("EDID", ESMFixture.zstring("Place\(formID)"))
        if let keyword {
            data += ESMFixture.field("KSIZ", ESMFixture.words([1]))
                + ESMFixture.field("KWDA", ESMFixture.words([keyword]))
        }
        if let parent {
            data += ESMFixture.field("PNAM", ESMFixture.words([parent]))
        }
        return ESMFixture.record("LCTN", formID: formID, data: data + extra)
    }

    private func locations(_ places: Data) throws -> LocationStore {
        let keyword = ESMFixture.record(
            "KYWD", formID: 0x600, data: ESMFixture.field("EDID", ESMFixture.zstring("LocTypeInn"))
        )
        return try LocationStore(plugins: [("Test.esm", ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("KYWD", contents: keyword)
                + ESMFixture.topGroup("LCTN", contents: places)
        ))])
    }

    private func location(_ objectID: UInt32) -> ResolvedFormID {
        ResolvedFormID(plugin: "Test.esm", objectID: objectID)
    }

    private func start(
        _ aliases: Data, in world: QuestReferenceSearch, locations: LocationStore? = nil
    ) throws -> QuestAliasState {
        var world = world
        if let locations {
            world.context.data = ConditionDataResolution(
                keywords: locations.keywords, locations: locations, sourcePlugin: "Test.esm",
                currentLocations: [key(0x1000): location(0x501)]
            )
        }
        var quests = try QuestRuntime(
            store: WorldStateStore(),
            quests: QuestFixture.store(QuestFixture.record(
                formID: 0x0100, fields: QuestFixture.editorID("Rules") + aliases
            )),
            locations: locations
        )
        quests.referenceSearch = { world }
        try quests.startQuest(quest)
        return try quests.aliasState(of: quest)
    }

    private func forced(_ id: UInt32, _ reference: UInt32) -> Data {
        QuestFixture.alias(id: id, name: "Forced", fill: QuestFixture.word("ALFR", reference))
    }

    // MARK: - References

    @Test func theConditionsRunOnASpecificReference() {
        let world = search([actor(0x1000, base: 0x700)])
        let alias = QuestFixture.alias(
            id: 0, name: "Bandit", fill: QuestFixture.word("ALFR", 0x1000), extras: never
        )
        #expect(throws: QuestError.self) { try start(alias, in: world) }
    }

    /// The subject of a unique actor's conditions is the player, so a test for the actor's
    /// own base fails.
    @Test func theConditionsOfAUniqueActorRunOnThePlayer() throws {
        let world = search([actor(0x1000, base: 0x700)])
        let isActor = DialogueFixture.condition(
            functionIndex: 72, comparisonValue: 1, parameter1: 0x700
        )
        let unique = { (extras: Data) in
            QuestFixture.alias(
                id: 0, name: "Seller", fill: QuestFixture.word("ALUA", 0x700), extras: extras
            )
        }
        let places = try locations(place(0x500))
        let table = try start(unique(Data()), in: world, locations: places)
        #expect(table.reference(forAlias: 0) == key(0x1000))
        #expect(throws: QuestError.self) {
            try start(unique(isActor), in: world, locations: places)
        }
    }

    /// The dead count of the base decides for an actor that no loaded cell holds.
    @Test func aListedUniqueActorIsRefusedOnceItsBaseHasDied() throws {
        let places = try locations(
            place(0x500, extra: ESMFixture.field("LCUN", ESMFixture.words([0x700, 0x1000, 0x500])))
        )
        let alias = QuestFixture.alias(
            id: 0, name: "Seller", fill: QuestFixture.word("ALUA", 0x700)
        )
        var world = search()
        world.listedActors = RuntimeReferenceIndex(entries: [actor(0x1000, base: 0x700)])
        world.listedActorBases = [key(0x1000): key(0x700)]
        let table = try start(alias, in: world, locations: places)
        #expect(table.reference(forAlias: 0) == key(0x1000))

        world.deadBases = [key(0x700)]
        #expect(throws: QuestError.self) { try start(alias, in: world, locations: places) }
    }

    /// The third search step finds a listed actor, but "Closest" cannot measure it.
    @Test func aSearchFindsAListedActorUnlessItAsksForTheClosest() throws {
        let isActor = DialogueFixture.condition(
            functionIndex: 72, comparisonValue: 1, parameter1: 0x700
        )
        var world = search()
        world.persistent = RuntimeReferenceIndex(entries: [])
        world.listedActors = RuntimeReferenceIndex(entries: [actor(0x1000, base: 0x700)])
        let any = QuestFixture.alias(id: 0, name: "Seller", extras: isActor)
        #expect(try start(any, in: world).reference(forAlias: 0) == key(0x1000))
        let closest = QuestFixture.alias(id: 0, name: "Seller", flags: 0x2000, extras: isActor)
        #expect(throws: QuestError.self) { try start(closest, in: world) }
    }

    /// Only near type 0 finds anything, and an empty near alias fails too.
    @Test(arguments: [(UInt32(0), Int32(0), true), (1, 0, false), (0, 5, false)])
    func aNearAliasNeedsTypeZeroAndAFilledAlias(type: UInt32, near: Int32, fills: Bool) throws {
        let world = search([actor(0x1000, base: 0x700), actor(0x1001, base: 0x701, link: 0x1000)])
        let aliases = forced(0, 0x1000) + QuestFixture.alias(
            id: 1, name: "Child",
            fill: QuestFixture.signedWord("ALNA", near) + QuestFixture.word("ALNT", type)
        )
        guard fills else {
            #expect(throws: QuestError.self) { try start(aliases, in: world) }
            return
        }
        #expect(try start(aliases, in: world).reference(forAlias: 1) == key(0x1001))
    }

    // MARK: - Locations

    private let isInn = DialogueFixture.condition(
        functionIndex: 562, comparisonValue: 1, parameter1: 0x600
    )

    private func innTown() throws -> LocationStore {
        try locations(
            place(0x500, keyword: 0x600) + place(0x501, parent: 0x500) + place(0x502)
        )
    }

    /// `KNAM` walks from the reference's location up to the first parent with the keyword.
    @Test func aReferenceAliasGivesItsLocationOrAParentWithTheKeyword() throws {
        let world = search([actor(0x1000, base: 0x700)])
        let from = { (keyword: Data) in
            forced(0, 0x1000) + QuestFixture.alias(
                id: 1, name: "Home", location: true,
                fill: QuestFixture.word("ALFA", 0) + keyword
            )
        }
        let plain = try start(from(Data()), in: world, locations: innTown())
        #expect(plain.location(forAlias: 1) == location(0x501))
        let keyed = try start(
            from(QuestFixture.word("KNAM", 0x600)), in: world, locations: innTown()
        )
        #expect(keyed.location(forAlias: 1) == location(0x500))
    }

    /// The conditions run on a stand-in object inside each location in turn. A cleared match
    /// counts only when no other exists, also with "Allow Cleared" (bit 16).
    @Test func aLocationSearchPicksAMatchThatIsNotCleared() throws {
        let alias = QuestFixture.alias(
            id: 0, name: "Inn", location: true, flags: 0x10000, extras: isInn
        )
        let places = try locations(
            place(0x500, keyword: 0x600) + place(0x501, keyword: 0x600) + place(0x502)
        )
        var world = search()
        let cleared = location(0x500)
        world.isLocationCleared = { $0 == cleared }
        let table = try start(alias, in: world, locations: places)
        #expect(table.location(forAlias: 0) == location(0x501))
    }

    @Test func aLocationSearchWithNoMatchRefusesTheStart() throws {
        let alias = QuestFixture.alias(id: 0, name: "Inn", location: true, extras: isInn)
        let places = try locations(place(0x502))
        #expect(throws: QuestError.self) { try start(alias, in: search(), locations: places) }
    }
}
