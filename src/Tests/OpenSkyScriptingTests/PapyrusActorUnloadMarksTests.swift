// The marks an actor keeps when its cell unloads
// (docs/skyrim/scripting/condition-functions-unloaded.md#what-the-actor-is).

import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusActorUnloadMarksTests {
    private let menus = FakeMenuBridge()

    private func marks(
        flags: ActorBase.Flags, enabled: Bool = true
    ) throws -> ScriptedReferenceState {
        let entry = try PapyrusWorldFixture.actorEntry(objectID: 1, base: 0x50, scripts: [])
        let session = PapyrusWorldFixture.session(objects: [], entries: [entry])
        menus.flags = flags
        session.bridge.ports.menus = menus
        session.world.isEnabled = { _ in enabled }
        session.bridge.detachScripts(from: PapyrusWorldFixture.cell)
        return session.bridge.scriptedState(of: entry.key)
    }

    @Test func anUnloadStoresThatTheBodyWasThereAndTheMarks() throws {
        let essential = try marks(flags: .essential)
        #expect(essential.flag(ScriptedStateName.hadBody) == true)
        #expect(essential.flag(ScriptedStateName.essentialMark) == true)
        #expect(essential.flag(ScriptedStateName.protectedMark) == nil)
        let protected = try marks(flags: .protected)
        #expect(protected.flag(ScriptedStateName.essentialMark) == nil)
        #expect(protected.flag(ScriptedStateName.protectedMark) == true)
    }

    @Test func aDisabledActorHasNoBodyToLose() throws {
        #expect(try marks(flags: .essential, enabled: false).isEmpty)
    }
}
