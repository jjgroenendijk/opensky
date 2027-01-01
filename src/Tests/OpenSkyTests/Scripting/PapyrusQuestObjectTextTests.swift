// The script log's text of an alias, a dialogue line, and a running effect
// (docs/skyrim/scripting/papyrus-log.md#the-text-of-an-object).

@testable import OpenSkyFormatsESM
@testable import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusQuestObjectTextTests {
    private static let handle = PapyrusObjectHandle(0x7777_0000)
    private static let line = ReferenceKey.plugin(
        name: PapyrusWorldFixture.pluginName, objectID: 0x900
    )

    /// No cell has attached, as when the quests of a new session start.
    private func world() throws -> PapyrusWorldRuntime {
        let session = try PapyrusQuestFixture.session(
            quest: PapyrusQuestFixture.quest(aliases: PapyrusQuestFixture.forcedAlias())
        )
        session.bridge.formIDResolver = PapyrusWorldFixture.resolver
        session.world.aliasResolution = try #require(session.bridge.questRuntime)
            .aliasResolution()
        return session.world
    }

    private func text(in world: PapyrusWorldRuntime) -> String {
        PapyrusWorldRuntime.ObjectText(world: world).text(of: Self.handle)
    }

    @Test func anAliasNamesItselfAndItsQuest() throws {
        let world = try world()
        let quest = PapyrusQuestFixture.questKey
        world.aliasSlotsByHandle[Self.handle] = PapyrusAliasSlot(quest: quest, aliasID: 0)
        #expect(text(in: world) == "alias ProbeTarget on quest OpenSkyProbeQuest (00000700)")
        world.aliasSlotsByHandle[Self.handle] = PapyrusAliasSlot(quest: quest, aliasID: 9)
        #expect(text(in: world) == "<nullptr alias> (9) on <nullptr quest> (00000700)")
    }

    @Test func aLineNamesItsQuest() throws {
        let world = try world()
        let instance = PapyrusInstanceKey(reference: Self.line, scriptName: "TIF")
        world.keysByHandle[Self.handle] = instance
        world.dialogueInstanceKeys = [instance]
        #expect(text(in: world) == "topic info 00000900 on <nullptr quest>")
        world.fragmentQuests[Self.line] = PapyrusQuestFixture.questKey
        #expect(text(in: world)
            == "topic info 00000900 on quest OpenSkyProbeQuest (00000700)")
    }

    @Test func anEffectNamesItsNumberAndItsActor() throws {
        let world = try world()
        world.keysByHandle[Self.handle] = PapyrusInstanceKey(
            reference: .player, scriptName: "Effect", effectRun: 3
        )
        #expect(text(in: world) == "Active effect 3 on  (00000014)")
    }
}
