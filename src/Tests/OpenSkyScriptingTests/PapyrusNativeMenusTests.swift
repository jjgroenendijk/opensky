// The Game menu natives reach the menu bridge, and fail without one.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
final class FakeMenuBridge: PapyrusMenuBridge {
    var calls: [String] = []
    var names: [UInt32: String] = [:]
    var races: [ReferenceKey: FormID] = [:]
    var voiceTypes: [FormID: FormID] = [:]
    var giftFilters: [FormID: FormID] = [:]
    var flags: ActorBase.Flags?
    var leveledBases: [ReferenceKey: LeveledActorBase] = [:]
    var wordSlots: [ReferenceKey: [ReferenceKey?]] = [:]
    var shouts: [ReferenceKey] = []

    func recordShouts(ofBase _: FormID) -> [ReferenceKey] {
        shouts
    }

    func shoutWordSlots() -> [ReferenceKey: [ReferenceKey?]] {
        wordSlots
    }

    func showRaceMenu(limited: Bool) {
        calls.append("race(\(limited))")
    }

    func setRaceMenuPrecached(_ isOn: Bool) {
        calls.append("precache(\(isOn))")
    }

    func fastTravel(to marker: ReferenceKey) -> Bool {
        true
    }

    func setFastTravelEnabled(_ enabled: Bool) {
        calls.append("travel(\(enabled))")
    }

    func setHUDCartMode(_ enabled: Bool) {
        calls.append("cart(\(enabled))")
    }

    var isFastTravelEnabled = true
    var travelMarkers: Set<ReferenceKey> = []

    func canFastTravel(to marker: ReferenceKey) -> Bool {
        travelMarkers.contains(marker)
    }

    func addToMap(_ marker: ReferenceKey, allowFastTravel: Bool) {}

    func isMapMarkerVisible(_ marker: ReferenceKey) -> Bool {
        false
    }

    func race(of actor: ReferenceKey) -> FormID? {
        races[actor]
    }

    @discardableResult
    func setRace(of actor: ReferenceKey, to race: FormID?) -> Bool {
        races[actor] = race
        return true
    }

    func sex(ofBase base: FormID) -> Int? {
        nil
    }

    func race(ofBase base: FormID) -> FormID? {
        nil
    }

    func recordFlags(ofBase base: FormID) -> ActorBase.Flags? {
        flags
    }

    func voiceType(ofBase base: FormID) -> FormID? {
        voiceTypes[base]
    }

    func giftFilter(ofBase base: FormID) -> FormID? {
        giftFilters[base]
    }

    func name(of form: FormID) -> String? {
        names[form.rawValue]
    }

    func leveledActorBase(of actor: ReferenceKey, base _: FormID) -> LeveledActorBase? {
        leveledBases[actor]
    }

    func storedNPC(of _: ReferenceKey, base: FormID) -> FormID? {
        base
    }

    func movePlayer(to target: ReferenceKey, offset: SIMD3<Float>, matchesRotation: Bool) {
        moves.append(Move(target: target, offset: offset, matchesRotation: matchesRotation))
    }

    struct Move {
        let target: ReferenceKey
        let offset: SIMD3<Float>
        let matchesRotation: Bool
    }

    var moves: [Move] = []

    func openInventory(of actor: ReferenceKey) {
        calls.append("inventory(\(actor))")
    }

    func showTrainingMenu(trainer: ReferenceKey) {
        calls.append("training(\(trainer))")
    }

    var giftToken: UInt64?

    func showGiftMenu(
        actor: ReferenceKey, giving: Bool, filter: [ReferenceKey?]?, showsStolenItems: Bool
    ) -> UInt64? {
        calls.append("gift(\(actor), \(giving), \(filter == nil), \(showsStolenItems))")
        return giftToken
    }
}

@MainActor
struct PapyrusNativeMenusTests {
    private static func game(
        _ name: String, _ arguments: [PapyrusValue] = []
    ) -> PapyrusNativeCall {
        PapyrusNativeCall(
            kind: .staticFunction, scriptName: "Game", functionName: name, receiver: nil,
            arguments: arguments, returnType: .none
        )
    }

    @Test func gameNativesReachTheBridge() {
        let menus = FakeMenuBridge()
        let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
        bridge.ports.menus = menus
        var registry = PapyrusNativeRegistry(context: PapyrusNativeContext(world: bridge))
        PapyrusNativeFunctions.MenusNatives.installMenus(into: &registry)
        #expect(registry.invoke(Self.game("ShowRaceMenu")) == .returned(.none))
        #expect(registry.invoke(Self.game("ShowLimitedRaceMenu")) == .returned(.none))
        let enable = Self.game("EnableFastTravel", [.boolean(false)])
        #expect(registry.invoke(enable) == .returned(.none))
        #expect(registry.invoke(Self.game("SetHudCartMode")) == .returned(.none))
        #expect(registry.invoke(Self.game("SetHudCartMode", [.boolean(false)])) == .returned(.none))
        #expect(registry.invoke(Self.game("PrecacheCharGen")) == .returned(.none))
        #expect(registry.invoke(Self.game("PrecacheCharGenClear")) == .returned(.none))
        #expect(menus.calls == [
            "race(false)", "race(true)", "travel(false)", "cart(true)", "cart(false)",
            "precache(true)", "precache(false)"
        ])
    }

    @Test func fastTravelReadsAnswerFromTheMenus() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        let read = Self.game("IsFastTravelControlsEnabled")
        #expect(fixture.registry.invoke(read) == .returned(.boolean(true)))
        menus.isFastTravelEnabled = false
        #expect(fixture.registry.invoke(read) == .returned(.boolean(false)))

        #expect(fixture
            .call("CanFastTravelToMarker", returnType: .boolean) == .returned(.boolean(false)))
        menus.travelMarkers = [fixture.key]
        #expect(fixture
            .call("CanFastTravelToMarker", returnType: .boolean) == .returned(.boolean(true)))
    }

    @Test func openInventoryNeedsATeammateOrForce() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        let open = { (force: Bool) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "OpenInventory", receiver: fixture.receiver,
                arguments: [.boolean(force)], returnType: .none
            ))
        }
        #expect(open(false) == .returned(.none))
        #expect(menus.calls.isEmpty)
        #expect(open(true) == .returned(.none))
        fixture.session.bridge.updateScriptedState(of: fixture.key) {
            $0.setFlag(ScriptedStateName.playerTeammate, true)
        }
        #expect(open(false) == .returned(.none))
        let opened = "inventory(\(fixture.key))"
        #expect(menus.calls == [opened, opened])
    }

    @Test func trainingAndGiftMenusOpenOnTheActor() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        let trainer = fixture.registry.invoke(Self.game(
            "ShowTrainingMenu",
            [.object(fixture.receiver)]
        ))
        let gift = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "ShowGiftMenu", receiver: fixture.receiver,
            arguments: [.boolean(false)], returnType: .integer
        ))
        menus.giftToken = 9
        let waiting = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "ShowGiftMenu", receiver: fixture.receiver, returnType: .integer
        ))
        #expect(waiting == .suspended(.external(9)))
        #expect(trainer == .returned(.none))
        #expect(gift == .returned(.integer(0)))
        #expect(menus.calls == [
            "training(\(fixture.key))", "gift(\(fixture.key), false, true, false)",
            "gift(\(fixture.key), true, true, false)"
        ])
    }

    @Test func withoutTheBridgeANativeDoesNothing() {
        var registry = PapyrusNativeRegistry(context: PapyrusNativeContext())
        PapyrusNativeFunctions.MenusNatives.installMenus(into: &registry)
        #expect(registry.invoke(Self.game("ShowRaceMenu")) != .returned(.none))
    }

    @Test func actorBaseAndRaceAnswerForAnyReference() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        menus.races[fixture.key] = FormID(0x100)
        fixture.session.bridge.ports.menus = menus
        let actor = { (name: String) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", name, receiver: fixture.receiver, returnType: .object("Form")
            ))
        }
        let base = fixture.call("GetBaseObject", returnType: .object("Form"))
        #expect(actor("GetActorBase") == base)
        #expect(actor("GetLeveledActorBase") == base)
        #expect(actor("GetRace") == base)
        menus.races = [:]
        #expect(actor("GetRace") == .returned(.none))
    }

    @Test func setRaceWithNoneChangesNothing() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        menus.races[fixture.key] = FormID(0x100)
        fixture.session.bridge.ports.menus = menus
        let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "SetRace", receiver: fixture.receiver, arguments: [.none]
        ))
        #expect(result == .returned(.none))
        #expect(menus.races[fixture.key] == FormID(0x100))
    }

    @Test func voiceTypeAndGiftFilterReadTheBase() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        let door = FormID(PapyrusNativeReferenceFixture.doorID)
        menus.voiceTypes[FormID(0x100)] = door
        menus.giftFilters[FormID(0x100)] = door
        fixture.session.bridge.ports.menus = menus
        let doorHandle = PapyrusNativeResult.returned(
            .object(fixture.handle(PapyrusNativeReferenceFixture.doorID))
        )
        #expect(fixture.call("GetVoiceType", returnType: .object("VoiceType")) == doorHandle)
        #expect(fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "ActorBase", "GetGiftFilter", receiver: fixture.handle(0x100),
            returnType: .object("FormList")
        )) == doorHandle)
        menus.voiceTypes = [:]
        #expect(fixture.call("GetVoiceType", returnType: .object("VoiceType")) == .returned(.none))
    }

    /// A placed actor is an `ACHR`, not a `REFR`, and still names its NPC base.
    @Test func actorBaseAnswersForAPlacedActor() throws {
        let entry = try PapyrusWorldFixture.actorEntry(
            objectID: 0x900, base: 0x50, scripts: [.init("Horse", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("Horse", events: [])], entries: [entry]
        )
        let menus = FakeMenuBridge()
        session.bridge.ports.menus = menus
        let registry = PapyrusWorldFixture.registry(for: session)
        let result = registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "GetActorBase", receiver: session.world.objectHandle(for: entry.key),
            returnType: .object("ActorBase")
        ))
        let base = ReferenceKey.plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x50)
        #expect(result == .returned(.object(session.world.objectHandle(for: base))))
    }

    @Test func moveToPlacesAResidentReferenceAtItsTarget() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        let move = { (target: PapyrusObjectHandle, offset: PapyrusValue) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", "MoveTo", receiver: fixture.receiver,
                arguments: [.object(target), offset, .float(0), .float(5)]
            ))
        }
        #expect(move(fixture.receiver, .integer(10)) == .returned(.none))
        let written = try #require(fixture.session.worldState.component(
            ReferenceTransformOverride.self, for: fixture.key
        ))
        #expect(written.position == SIMD3<Float>(11, 2, 8))
        #expect(menus.calls.isEmpty)
        #expect(PapyrusWorldFixture.isInvalidArguments(move(fixture.receiver, .float(.infinity))))
        let absent = fixture.handle(PapyrusNativeReferenceFixture.doorID)
        #expect(PapyrusWorldFixture.isInvalidArguments(move(absent, .float(0))))
    }

    @Test func moveToHandsTheOffsetAndTheRotationOfThePlayerOn() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        var dismounted: [ReferenceKey] = []
        fixture.session.bridge.natives.player.dismount = {
            dismounted.append($0)
            return true
        }
        let player = fixture.session.world.objectHandle(for: .player)
        let move = { (arguments: [PapyrusValue]) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", "MoveTo", receiver: player,
                arguments: [.object(fixture.receiver)] + arguments
            ))
        }
        #expect(move([]) == .returned(.none))
        #expect(move([.float(1), .float(2), .float(3), .boolean(false)]) == .returned(.none))
        #expect(menus.moves.map(\.target) == [fixture.key, fixture.key])
        #expect(menus.moves.map(\.offset) == [.zero, SIMD3(1, 2, 3)])
        #expect(menus.moves.map(\.matchesRotation) == [true, false])
        #expect(dismounted.isEmpty, "MoveTo moves a rider alone")

        // A dead player is not moved.
        fixture.session.worldState.set(ActorDeathState(isDead: true), for: .player)
        #expect(PapyrusWorldFixture.isInvalidArguments(move([])))
        #expect(menus.moves.count == 2)
    }

    @Test func moveToSendsAnUnloadedReferenceIntoTheTargetCell() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let menus = FakeMenuBridge()
        fixture.session.bridge.ports.menus = menus
        fixture.session.references.residentWorldspace = "RiftenWorld"
        let prisoner = PapyrusNativeReferenceFixture.key(PapyrusNativeReferenceFixture.doorID)
        let record = try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusNativeReferenceFixture.doorID, scripts: [], placement: SIMD3(9, 9, 9)
        )
        fixture.session.references.pluginPlacements[prisoner] = PluginPlacement(
            entry: record, home: .interior(FormID(0x999))
        )
        let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "MoveTo",
            receiver: fixture.handle(PapyrusNativeReferenceFixture.doorID),
            arguments: [.object(fixture.receiver), .float(0), .float(0), .float(0)]
        ))
        #expect(result == .returned(.none))
        let store = fixture.session.worldState
        #expect(store.component(ReferenceTransformOverride.self, for: prisoner)?.position == SIMD3(
            1,
            2,
            3
        ))
        #expect(
            store.component(ReferenceRelocation.self, for: prisoner)
                == ReferenceRelocation(
                    location: PapyrusWorldFixture.cell,
                    worldspace: "RiftenWorld"
                )
        )
        #expect(menus.calls.isEmpty)
    }
}
