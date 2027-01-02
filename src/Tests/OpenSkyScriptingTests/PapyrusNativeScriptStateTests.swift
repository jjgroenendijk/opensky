// The script-state natives over a synthetic lever: flags, values, form links,
// ownership, player controls, added forms, keyword data, and the reference writes.

import Foundation
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeScriptStateTests {
    private typealias Fixture = PapyrusNativeReferenceFixture

    private func call(
        _ fixture: Fixture, _ script: String, _ name: String,
        _ arguments: [PapyrusValue] = [], returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            script, name, receiver: fixture.receiver, arguments: arguments,
            returnType: returnType
        ))
    }

    private func state(_ fixture: Fixture) -> ScriptedReferenceState? {
        fixture.session.worldState.component(ScriptedReferenceState.self, for: fixture.key)
    }

    /// A script clear sets both flags and counts for nothing; a clearable location its
    /// bosses clear counts once.
    @Test func onlyAClearableBossClearCountsAsADungeonCleared() throws {
        let fixture = try Fixture.make()
        #expect(call(fixture, "Location", "SetCleared") == .returned(.none))
        #expect(state(fixture)?.flag(ScriptedStateName.everCleared) == true)
        fixture.session.bridge.recordReads.setLocationCleared(fixture.key, true, isClearable: true)
        #expect(fixture.session.worldState.miscStats.value("Dungeons Cleared") == 0)
        #expect(call(fixture, "Location", "SetCleared", [.boolean(false)])
            == .returned(.none))
        #expect(state(fixture)?.flag(ScriptedStateName.cleared) != true)
        #expect(state(fixture)?.flag(ScriptedStateName.everCleared) == true)
        let quiet = try Fixture.make()
        quiet.session.bridge.recordReads.setLocationCleared(quiet.key, true, isClearable: false)
        #expect(state(quiet)?.flag(ScriptedStateName.everCleared) == true)
        #expect(quiet.session.worldState.miscStats.value("Dungeons Cleared") == 0)
        let other = try Fixture.make()
        other.session.bridge.recordReads.setLocationCleared(other.key, true, isClearable: true)
        other.session.bridge.recordReads.setLocationCleared(other.key, true, isClearable: true)
        #expect(other.session.worldState.miscStats.value("Dungeons Cleared") == 1)
    }

    /// Ghost is also a record flag, so clearing it stores false: that hides the record's flag.
    @Test func aRecordFlagIsSetReadAndClearedToFalse() throws {
        let fixture = try Fixture.make()
        #expect(call(fixture, "Actor", "IsGhost", returnType: .boolean) ==
            .returned(.boolean(false)))
        #expect(call(fixture, "Actor", "SetGhost") == .returned(.none))
        #expect(call(fixture, "Actor", "IsGhost", returnType: .boolean) ==
            .returned(.boolean(true)))
        #expect(call(fixture, "Actor", "SetGhost", [.boolean(false)]) == .returned(.none))
        #expect(call(fixture, "Actor", "IsGhost", returnType: .boolean) ==
            .returned(.boolean(false)))
        #expect(state(fixture)?.flag(ScriptedStateName.ghost) == false)
    }

    /// `SetAlpha` keeps the alpha and whether this call asked for a fade.
    @Test func setAlphaKeepsTheAlphaAndTheFade() throws {
        let fixture = try Fixture.make()
        #expect(call(fixture, "Actor", "SetAlpha", [.float(0.25), .boolean(true)])
            == .returned(.none))
        #expect(state(fixture)?.value(ScriptedStateName.alpha) == 0.25)
        #expect(state(fixture)?.flag(ScriptedStateName.alphaFades) == true)
        #expect(call(fixture, "Actor", "SetAlpha", [.float(1)]) == .returned(.none))
        #expect(state(fixture)?.value(ScriptedStateName.alpha) == 1)
        #expect(state(fixture)?.flag(ScriptedStateName.alphaFades) == nil)
    }

    @Test func valuesAndFormLinksReadBack() throws {
        let fixture = try Fixture.make()
        let door = fixture.handle(Fixture.doorID)
        #expect(call(fixture, "Actor", "SetVoiceRecoveryTime", [.float(2.5)]) == .returned(.none))
        #expect(call(fixture, "Actor", "GetVoiceRecoveryTime", returnType: .float)
            == .returned(.float(2.5)))
        #expect(call(fixture, "Location", "SetKeywordData", [.object(door), .float(3)])
            == .returned(.none))
        #expect(call(fixture, "Location", "GetKeywordData", [.object(door)], returnType: .float)
            == .returned(.float(3)))
    }

    /// One owner at a time; a None owner is a cleared owner, not "no script set one".
    @Test func ownershipHasOneOwnerAndCanBeCleared() throws {
        let fixture = try Fixture.make()
        let door = fixture.handle(Fixture.doorID)
        let doorKey = Fixture.key(Fixture.doorID)
        #expect(fixture.session.bridge.stateLinks.scriptedOwner(of: fixture.key) == nil)

        _ = call(fixture, "ObjectReference", "SetActorOwner", [.object(door)])
        #expect(call(fixture, "ObjectReference", "GetActorOwner", returnType: .object("ActorBase"))
            == .returned(.object(door)))
        _ = call(fixture, "ObjectReference", "SetFactionOwner", [.object(door)])
        #expect(fixture.session.bridge.stateLinks.scriptedOwner(of: fixture.key)
            == .some(.faction(doorKey, requiredRank: 0)))
        #expect(call(fixture, "ObjectReference", "GetActorOwner", returnType: .object("ActorBase"))
            == .returned(.none))

        _ = call(fixture, "ObjectReference", "SetActorOwner", [.none])
        #expect(fixture.session.bridge.stateLinks.scriptedOwner(of: fixture.key) == .some(nil))
    }

    @Test func aPublicCellOrOneItsOwnerOpenedIsOpen() throws {
        let fixture = try Fixture.make()
        let links = fixture.session.bridge.stateLinks
        #expect(!links.isCellOpened(fixture.key))
        _ = call(fixture, "Cell", "SetPublic", [.boolean(true)])
        #expect(links.isCellOpened(fixture.key))
        _ = call(fixture, "Cell", "SetPublic", [.boolean(false)])
        #expect(!links.isCellOpened(fixture.key))
        fixture.session.bridge.updateScriptedState(of: fixture.key) {
            $0.setFlag(ScriptedStateName.openedByOwner, true)
        }
        #expect(links.isCellOpened(fixture.key))
    }

    @Test func playerControlsUseEachNativesDefaults() throws {
        let fixture = try Fixture.make()
        func isEnabled(_ control: String) -> PapyrusNativeResult {
            call(fixture, "Game", "Is\(control)ControlsEnabled", returnType: .boolean)
        }
        #expect(call(fixture, "Game", "DisablePlayerControls") == .returned(.none))
        #expect(isEnabled("Movement") == .returned(.boolean(false)))
        #expect(!fixture.session.bridge.stateLinks.isPlayerMovementEnabled)
        #expect(isEnabled("Looking") == .returned(.boolean(true)))
        #expect(call(fixture, "Game", "EnablePlayerControls") == .returned(.none))
        #expect(isEnabled("Movement") == .returned(.boolean(true)))
        #expect(fixture.session.bridge.stateLinks.isPlayerMovementEnabled)
        #expect(fixture.session.worldState.component(ScriptedReferenceState.self, for: .player)
            == nil)
        fixture.session.bridge.natives.player.isViewLocked = { true }
        #expect(isEnabled("CamSwitch") == .returned(.boolean(false)))
        #expect(isEnabled("Movement") == .returned(.boolean(true)))
    }

    @Test func addedFormsJoinTheListOnce() throws {
        let fixture = try Fixture.make()
        let door = fixture.handle(Fixture.doorID)
        _ = call(fixture, "FormList", "AddForm", [.object(door)])
        _ = call(fixture, "FormList", "AddForm", [.object(door)])
        #expect(call(fixture, "FormList", "GetSize", returnType: .integer)
            == .returned(.integer(1)))
        #expect(call(fixture, "FormList", "HasForm", [.object(door)], returnType: .boolean)
            == .returned(.boolean(true)))
        _ = call(fixture, "FormList", "RemoveAddedForm", [.object(door)])
        #expect(state(fixture) == nil)
    }

    /// References and made forms first, then the record, then added plugin forms.
    @Test func addedFormsStandOnBothSidesOfTheRecordsForms() throws {
        let fixture = try Fixture.make()
        let bridge = fixture.session.bridge
        let list = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        let file = try KeywordFixture.plugin(formLists: [FormListFixture.recordBytes(
            formID: 0x20, editorID: "List", entries: [1, 2]
        )])
        bridge.stores.formListStore = FormListStore(plugins: [("base.esm", file)])
        let ring = Fixture.key(0x77)
        bridge.updateScriptedState(of: list) {
            $0.setAddedForms([ring, fixture.key, .generated(4), .player])
        }
        let record = [1, 2].map { ReferenceKey.plugin(name: "base.esm", objectID: $0) }
        #expect(bridge.formListEntries(of: list)
            == [fixture.key, .generated(4), .player] + record + [ring])
        #expect(bridge.formListEntries(of: ring) == nil)
    }

    @Test func teammatesAndFlaggedActorsAreOffTheStealthMeter() throws {
        let fixture = try Fixture.make()
        let bridge = fixture.session.bridge
        #expect(!bridge.isOffStealthMeter(fixture.key))
        #expect(call(fixture, "Actor", "SetNotShowOnStealthMeter") == .returned(.none))
        #expect(bridge.isOffStealthMeter(fixture.key))
        #expect(call(fixture, "Actor", "SetNotShowOnStealthMeter", [.boolean(false)])
            == .returned(.none))
        #expect(!bridge.isOffStealthMeter(fixture.key))
        #expect(call(fixture, "Actor", "SetPlayerTeammate") == .returned(.none))
        #expect(bridge.isOffStealthMeter(fixture.key))
    }

    @Test func openStateScaleAngleAndTheEditorPlacement() throws {
        let fixture = try Fixture.make()
        #expect(fixture.call("GetOpenState", returnType: .integer) == .returned(.integer(3)))
        #expect(fixture.call("SetOpen") == .returned(.none))
        #expect(fixture.call("GetOpenState", returnType: .integer) == .returned(.integer(1)))

        #expect(fixture.call("SetScale", arguments: [.float(2)]) == .returned(.none))
        #expect(fixture.call("GetScale", returnType: .float) == .returned(.float(2)))
        #expect(fixture.call("SetAngle", arguments: [.float(0), .float(0), .float(90)])
            == .returned(.none))
        guard case let .returned(.float(angle)) = fixture.call("GetAngleZ", returnType: .float)
        else {
            Issue.record("GetAngleZ should answer a float")
            return
        }
        #expect(abs(angle - 90) < 0.001)
        #expect(PapyrusWorldFixture.isInvalidArguments(
            fixture.call("SetScale", arguments: [.float(-1)])
        ))

        #expect(fixture.call("MoveToMyEditorLocation") == .returned(.none))
        #expect(fixture.call("GetScale", returnType: .float) == .returned(.float(1)))
    }

    /// Opening a locked reference unlocks it; closing leaves the lock alone.
    @Test func setOpenUnlocks() throws {
        let fixture = try Fixture.make()
        #expect(fixture.call("Lock") == .returned(.none))
        #expect(fixture.call("SetOpen", arguments: [.boolean(false)]) == .returned(.none))
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(true)))
        #expect(fixture.call("SetOpen") == .returned(.none))
        #expect(fixture.call("IsLocked", returnType: .boolean) == .returned(.boolean(false)))
    }

    /// A door whose sequences are moving answers opening or closing.
    @Test func getOpenStateReadsAMovingDoor() throws {
        let fixture = try Fixture.make()
        let doors = MovingDoors()
        fixture.session.bridge.ports.objectAnimation = doors
        #expect(fixture.call("GetOpenState", returnType: .integer) == .returned(.integer(2)))
        doors.code = nil
        #expect(fixture.call("GetOpenState", returnType: .integer) == .returned(.integer(3)))
    }

    /// A blocked reference still records the activation, but it does not open.
    @Test func blockedActivationDoesNotOpen() throws {
        let fixture = try Fixture.make()
        #expect(fixture.call("BlockActivation") == .returned(.none))
        #expect(fixture.call("IsActivationBlocked", returnType: .boolean)
            == .returned(.boolean(true)))
        fixture.session.bridge.activate(fixture.key, by: .player, togglesOpen: true)
        let activation = fixture.session.bridge.referenceState(for: fixture.key)?.activation
        #expect(activation?.activationCount == 1)
        #expect(activation?.isOpen == false)
    }

    @Test func aiAndTheStatesOpenSkyDoesNotSimulate() throws {
        let fixture = try Fixture.make()
        #expect(call(fixture, "Actor", "EnableAI", [.boolean(false)]) == .returned(.none))
        #expect(call(fixture, "Actor", "IsAIEnabled", returnType: .boolean)
            == .returned(.boolean(false)))
        #expect(call(fixture, "Actor", "IsBleedingOut", returnType: .boolean)
            == .returned(.boolean(false)))
        #expect(PapyrusWorldFixture.isInvalidArguments(
            call(fixture, "Actor", "GetCombatState", returnType: .integer)
        ))
    }
}

@MainActor
final class MovingDoors: PapyrusObjectAnimationBridge {
    var code: Int32? = 2

    func playAnimation(_: String, on _: ReferenceKey) -> Bool {
        false
    }

    func awaitAnimationEvent(_: String, on _: ReferenceKey) -> UInt64? {
        nil
    }

    func animationVariable(_: String, on _: ReferenceKey) -> PapyrusValue? {
        nil
    }

    func setAnimationVariable(_: String, to _: PapyrusValue, on _: ReferenceKey) -> Bool {
        false
    }

    func playSubGraphAnimation(_: String, on _: ReferenceKey) -> Bool {
        false
    }

    func setSubGraphFloatVariable(_: String, to _: Float, on _: ReferenceKey) -> Bool {
        false
    }

    func openStateCode(of _: ReferenceKey) -> Int32? {
        code
    }

    func playGamebryoAnimation(
        _: String, on _: ReferenceKey, startOver _: Bool, easeIn _: Float
    ) -> GamebryoSequencePlay {
        .noController
    }
}
