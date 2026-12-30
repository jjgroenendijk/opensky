// When a deleted reference that was made in play is erased:
// docs/skyrim/scripting/papyrus-activation.md#delete.

import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusDeletedReferenceTests {
    private static let chest = ReferenceKey.generated(40)
    private static let bandit = ReferenceKey.generated(41)
    private static let lever = PapyrusWorldFixture.key(objectID: 0xAAA, script: "Lever")
    private static let chestScript = PapyrusInstanceKey(reference: chest, scriptName: "Chest")

    private let session: PapyrusWorldFixture.Session
    private var world: PapyrusWorldRuntime {
        session.world
    }

    private var bridge: PapyrusWorldStateBridge {
        session.bridge
    }

    /// A lever of the plugin with an empty `target` variable, and a chest and an actor
    /// that were made in play.
    init() throws {
        let target = PexVariable(
            name: "target", typeName: "ObjectReference", userFlags: 0, initialValue: .null
        )
        let entries = try [
            PapyrusWorldFixture.referenceEntry(
                objectID: 0xAAA, scripts: [.init("Lever", properties: [])]
            ),
            Self.made(Self.chest, PapyrusWorldFixture.referenceEntry(
                objectID: 0xBBB, scripts: [.init("Chest", properties: [])]
            )),
            Self.made(Self.bandit, PapyrusWorldFixture.actorEntry(
                objectID: 0xCCC, base: 0x50, scripts: []
            ))
        ]
        session = PapyrusWorldFixture.session(
            objects: ["Lever", "Chest"].map {
                PapyrusWorldFixture.eventScript($0, events: [], variables: [target])
            },
            entries: entries
        )
        PapyrusWorldFixture.drain(session.world)
    }

    private static func made(
        _ key: ReferenceKey, _ entry: RuntimeReferenceEntry
    ) -> RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: key, formID: entry.formID, isPersistent: false, record: entry.record
        )
    }

    private func delete(_ key: ReferenceKey) {
        bridge.write(ReferenceDeletionState.deleted.erased, for: key)
    }

    private func isKept(_ key: ReferenceKey, frames: Int = 1) -> Bool {
        for _ in 0 ..< frames {
            bridge.advanceFrame(by: 0.1)
        }
        return session.worldState.component(ReferenceDeletionState.self, for: key) != nil
    }

    private func setTarget(_ value: PapyrusValue, of key: PapyrusInstanceKey) throws {
        let handle = try #require(world.instancesByKey[key])
        let instance = try #require(world.runtime.instance(for: handle))
        #expect(instance.setValue(value, named: "target", declaredBy: key.scriptName))
    }

    @Test func aReferenceThatNothingHoldsGoesWithItsScripts() throws {
        try setTarget(.object(world.objectHandle(for: Self.chest)), of: Self.chestScript)
        delete(Self.chest)
        #expect(!isKept(Self.chest))
        #expect(world.instancesByKey[Self.chestScript] == nil)
        #expect(!world.attachedByCell.values.contains { $0.contains(Self.chestScript) })
        #expect(bridge.runState.deletedReferences.isEmpty)
    }

    @Test func aReferenceOfAPluginStays() {
        delete(Self.lever.reference)
        #expect(isKept(Self.lever.reference, frames: 3))
    }

    @Test func anActorGoesOneStepLater() {
        delete(Self.bandit)
        #expect(isKept(Self.bandit))
        #expect(!isKept(Self.bandit))
    }

    @Test func aVariableOrAnArrayElementHoldsIt() throws {
        let chest = PapyrusValue.object(world.objectHandle(for: Self.chest))
        try setTarget(chest, of: Self.lever)
        delete(Self.chest)
        #expect(isKept(Self.chest, frames: 3))
        let array = PapyrusArray(elementType: .object("ObjectReference"), elements: [.none, chest])
        try setTarget(.array(array), of: Self.lever)
        #expect(isKept(Self.chest))
        try setTarget(.none, of: Self.lever)
        #expect(!isKept(Self.chest))
    }

    @Test func aQuestAliasHoldsIt() {
        let quest = ReferenceKey.plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x900)
        session.worldState.set(
            QuestAliasState(fills: [QuestAliasFill(aliasID: 1, reference: Self.chest)]),
            for: quest
        )
        delete(Self.chest)
        #expect(isKept(Self.chest, frames: 2))
        session.worldState.reset(quest)
        #expect(!isKept(Self.chest))
    }

    @Test func aFormListKeepsItsLengthButNotTheReference() {
        let list = ReferenceKey.plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x901)
        bridge.updateScriptedState(of: list) { $0.setAddedForms([Self.chest, Self.bandit]) }
        delete(Self.chest)
        #expect(!isKept(Self.chest))
        #expect(bridge.formListEntries(of: list) == [nil, Self.bandit])
    }

    @Test func theHorseThatThePlayerLastRodeStays() {
        bridge.natives.player.playersLastMount = { Self.bandit }
        delete(Self.bandit)
        #expect(isKept(Self.bandit, frames: 3))
        bridge.natives.player.playersLastMount = { Self.lever.reference }
        #expect(isKept(Self.bandit))
        #expect(!isKept(Self.bandit))
    }

    @Test func aFollowerOfThePlayerGoes() {
        bridge.updateScriptedState(of: Self.bandit) {
            $0.setFlag(ScriptedStateName.playerTeammate, true)
        }
        delete(Self.bandit)
        #expect(!isKept(Self.bandit, frames: 2))
    }

    @Test func anEventHoldsItUntilItRan() {
        world.enqueue(PapyrusScriptEvent(
            target: Self.lever, functionName: "OnActivate",
            arguments: [.object(world.objectHandle(for: Self.chest))]
        ))
        delete(Self.chest)
        #expect(isKept(Self.chest))
        PapyrusWorldFixture.drain(world)
        #expect(!isKept(Self.chest))
    }

    @Test func aRegistrationHoldsIt() throws {
        let handle = try #require(world.instancesByKey[Self.chestScript])
        world.registerUpdateTimer(
            handle: handle, slot: .realRepeating, interval: 1
        )
        delete(Self.chest)
        #expect(isKept(Self.chest))
        world.unregisterUpdateTimers(handle: handle, family: .real)
        world.sleepListeners = [Self.chestScript]
        #expect(isKept(Self.chest))
        world.sleepListeners = []
        world.lineOfSight.register(
            Self.lever, .init(viewer: .player, target: Self.chest), mode: .both
        )
        #expect(isKept(Self.chest))
        world.lineOfSight = LineOfSightWatch()
        world.animationEventListeners = [Self.chest: ["hit": [Self.lever]]]
        #expect(isKept(Self.chest))
        world.animationEventListeners = [:]
        #expect(!isKept(Self.chest))
    }

    @Test func aSummonStays() {
        bridge.natives.magic.isCommandedActor = { $0 == Self.bandit }
        delete(Self.bandit)
        #expect(isKept(Self.bandit, frames: 3))
        bridge.natives.magic.isCommandedActor = nil
        #expect(isKept(Self.bandit))
        #expect(!isKept(Self.bandit))
    }

    @Test func aLoadFindsTheDeletedReferences() {
        delete(Self.chest)
        bridge.runState.deletedReferences = [:]
        #expect(isKept(Self.chest))
        bridge.resumeWaitingResets()
        #expect(bridge.runState.deletedReferences.keys.contains(Self.chest))
        #expect(!isKept(Self.chest))
    }

    @Test func aReferenceThatIsNoLongerDeletedStays() {
        delete(Self.chest)
        session.worldState.reset(.deletion, for: Self.chest)
        _ = isKept(Self.chest)
        #expect(world.instancesByKey[Self.chestScript] != nil)
        #expect(bridge.runState.deletedReferences.isEmpty)
    }
}
