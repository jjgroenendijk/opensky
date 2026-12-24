// The NPC a "stores text" alias stores for a rolled actor: the one that owns the name
// (docs/skyrim/ui/journal.md#display-names).

import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct StoredNPCTests {
    private static let useBaseData: UInt16 = 0x80
    private static let placed = FormID(0x10)

    /// The placed base rolls to 0x20, which takes its base data from `template` when it
    /// owns no name.
    private static func resolver(
        template: UInt32?,
        ownsName: Bool = false
    ) throws -> ActorTemplateResolver {
        let actors = try [
            FactionFixture.actorBase(
                formID: placed.rawValue, editorID: "Placed", templateFlags: useBaseData,
                template: 0x90
            ),
            FactionFixture.actorBase(
                formID: 0x20, editorID: "Rolled",
                templateFlags: ownsName ? 0 : useBaseData, template: template
            ),
            FactionFixture.actorBase(formID: 0x30, editorID: "Named"),
            FactionFixture.actorBase(
                formID: 0x40, editorID: "Longer", templateFlags: 0x81, template: placed.rawValue
            )
        ]
        let entry = ESMFixture.field("LVLO", ESMFixture.words([1, 0x20, 1]))
        let list = try LeveledList(record: ESMFixture.parseRecord(ESMFixture.record(
            "LVLN", formID: 0x90, data: ESMFixture.field("EDID", ESMFixture.zstring("List"))
                + ESMFixture.field("LVLF", ESMFixture.u8(0)) + entry
        )))
        return ActorTemplateResolver(
            actors: Dictionary(uniqueKeysWithValues: actors.map { ($0.formID.rawValue, $0) }),
            leveledActors: [0x90: list]
        )
    }

    @Test func theNamedTemplateOfTheRollIsStored() throws {
        #expect(try Self.resolver(template: 0x30).storedNPC(of: Self.placed) == FormID(0x30))
        #expect(try Self.resolver(template: 0x30, ownsName: true).storedNPC(of: Self.placed)
            == FormID(0x20))
    }

    /// 0x40 takes its template from the placed base, so the flags of both count.
    @Test func onlyTheFlagsOfTheWholeChainCountForAList() throws {
        let resolver = try Self.resolver(template: 0x30)
        #expect(resolver.leveledTemplateFlags(of: Self.placed) == .useBaseData)
        #expect(resolver.leveledTemplateFlags(of: FormID(0x40)) == .useBaseData)
        #expect(resolver.leveledTemplateFlags(of: FormID(0x20)) == nil)
        #expect(resolver.leveledTemplateFlags(of: FormID(0x99)) == nil)
    }

    @Test func anUnrolledBaseIsStoredItself() throws {
        #expect(try Self.resolver(template: 0x30).storedNPC(of: FormID(0x30)) == FormID(0x30))
    }

    @Test func aChainThatEndsAtNoNPCStoresNothing() throws {
        #expect(try Self.resolver(template: nil).storedNPC(of: Self.placed) == nil)
    }
}
