import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct ActorTemplateScriptTests {
    private static let useScript: UInt16 = 0x0200

    @Test("a base with the script flag adds its template's scripts to its own")
    func theScriptFlagAddsTemplateScripts() throws {
        let resolver = try resolver(
            npc(
                0x10,
                scripts: ["OwnScript", "SharedScript"],
                flags: Self.useScript,
                template: 0x20
            ),
            npc(0x20, scripts: ["TemplateScript", "sharedscript"])
        )
        let scripts = try resolver.resolveScripts(base: FormID(0x10))
        #expect(scripts.value.map(\.name) == ["OwnScript", "TemplateScript", "sharedscript"])
        #expect(scripts.source == FormID(0x20))
    }

    @Test("only the last flagged template adds scripts, and a leveled list ends the walk")
    func theWalkStopsAtTheLastNPC() throws {
        let resolver = try resolver(
            npc(0x10, scripts: ["OwnScript"], flags: Self.useScript, template: 0x20),
            npc(0x20, scripts: ["MiddleScript"], flags: Self.useScript, template: 0x30),
            npc(0x30, scripts: ["LastScript"]),
            npc(0x40, scripts: ["LeveledOwn"], flags: Self.useScript, template: 0x99)
        )
        #expect(try resolver.resolveScripts(base: FormID(0x10)).value.map(\.name)
            == ["OwnScript", "LastScript"])
        #expect(try resolver.resolveScripts(base: FormID(0x40)).value.map(\.name) == ["LeveledOwn"])
    }

    @Test("a base without the script flag keeps its own scripts")
    func aClearFlagKeepsOwnScripts() throws {
        let resolver = try resolver(
            npc(0x10, scripts: ["OwnScript"], template: 0x20),
            npc(0x20, scripts: ["TemplateScript"])
        )
        #expect(try resolver.resolveScripts(base: FormID(0x10)).value.map(\.name) == ["OwnScript"])
    }

    private func npc(
        _ formID: UInt32, scripts: [String], flags: UInt16 = 0, template: UInt32? = nil
    ) throws -> ActorBase {
        let vmad = ESMFixture.field(
            "VMAD", VMADFixture.payload(scripts: scripts.map { .init($0, properties: []) })
        )
        let bytes = FactionFixture.actor(
            formID: formID, editorID: "Actor\(formID)", templateFlags: flags,
            template: template, aiData: vmad
        )
        return try ActorBase(record: ESMFixture.parseRecord(bytes), localized: false)
    }

    private func resolver(_ npcs: ActorBase...) -> ActorTemplateResolver {
        ActorTemplateResolver(
            actors: Dictionary(uniqueKeysWithValues: npcs.map { ($0.formID.rawValue, $0) }),
            leveledActors: [:]
        )
    }
}
